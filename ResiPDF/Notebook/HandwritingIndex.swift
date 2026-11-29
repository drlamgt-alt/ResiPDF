import UIKit
import PencilKit

/// Lo que escribiste a mano en las hojas del cuaderno, reconocido en el iPad (Vision, sin internet),
/// para encontrarlo desde el buscador de «Cuadernos». Se guarda en la caché de este dispositivo.
enum HandwritingIndex {
    struct Entry: Codable {
        var size: Int
        var text: String
    }

    private static var folder: URL {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Escritura a mano", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func file(_ book: String) -> URL {
        folder.appendingPathComponent(NotebookStore.safeName(book) + ".json")
    }

    static func load(_ book: String) -> [String: Entry] {
        guard let data = try? Data(contentsOf: file(book)) else { return [:] }
        return (try? JSONDecoder().decode([String: Entry].self, from: data)) ?? [:]
    }

    /// Texto reconocido de una hoja (vacío si aún no se indexó).
    static func text(book: String, pageID: UUID) -> String {
        load(book)[pageID.uuidString]?.text ?? ""
    }

    /// Reconoce las hojas que cambiaron desde la última vez (en segundo plano).
    static func update(book: String, pages: [NotebookPage]) {
        let snapshot = pages.filter { !$0.drawing.isEmpty }.map { ($0.id.uuidString, $0.drawing) }
        guard !snapshot.isEmpty else { return }
        Task.detached(priority: .background) {
            var index = load(book)
            var changed = false
            for (id, data) in snapshot where index[id]?.size != data.count {
                guard let drawing = try? PKDrawing(data: data), !drawing.strokes.isEmpty else { continue }
                let bounds = drawing.bounds.insetBy(dx: -10, dy: -10)
                guard bounds.width > 4, bounds.height > 4 else { continue }
                // En modo oscuro PencilKit invierte la tinta: se dibuja siempre en modo claro.
                var image = UIImage()
                UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                    image = drawing.image(from: bounds, scale: 2)
                }
                // Trazo oscuro sobre blanco: así lo reconoce mejor.
                let flat = UIGraphicsImageRenderer(size: image.size).image { ctx in
                    UIColor.white.setFill()
                    ctx.fill(CGRect(origin: .zero, size: image.size))
                    image.draw(at: .zero)
                }
                let text = await ImageOCR.text(from: flat)
                index[id] = Entry(size: data.count, text: text)
                changed = true
            }
            if changed, let data = try? JSONEncoder().encode(index) {
                try? data.write(to: file(book), options: .atomic)
            }
        }
    }
}
