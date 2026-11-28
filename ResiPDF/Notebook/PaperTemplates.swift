import UIKit
import PDFKit
import UniformTypeIdentifiers

/// Hojas propias importadas desde Archivos / iCloud Drive (PDF o imagen), como en GoodNotes.
/// Se guardan en «<carpeta de sincronización> › Plantillas», así que se comparten entre tus iPads.
enum PaperTemplates {
    struct Template: Identifiable, Hashable {
        let file: String
        var id: String { file }
        /// Nombre visible (sin extensión).
        var name: String { (file as NSString).deletingPathExtension }
    }

    static var folder: URL { SyncFolder.shared.root.appendingPathComponent("Plantillas", isDirectory: true) }

    static let importTypes: [UTType] = [.pdf, .png, .jpeg, .heic, .image]

    /// Máximo de páginas que se importan de un PDF (cada página = una plantilla).
    static let maxPages = 40

    private static let cache = NSCache<NSString, UIImage>()

    static func list() -> [Template] {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                 options: [.skipsHiddenFiles])) ?? []
        return files
            .filter { ["png", "jpg", "jpeg"].contains($0.pathExtension.lowercased()) }
            .map { Template(file: $0.lastPathComponent) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func image(_ file: String) -> UIImage? {
        if let img = cache.object(forKey: file as NSString) { return img }
        let url = folder.appendingPathComponent(file)
        if !CoordinatedFile.isLocal(url) { try? FileManager.default.startDownloadingUbiquitousItem(at: url) }
        guard let data = CoordinatedFile.read(url), let img = UIImage(data: data) else { return nil }
        cache.setObject(img, forKey: file as NSString)
        return img
    }

    /// Importa un PDF (cada página) o una imagen. Devuelve las plantillas creadas.
    @discardableResult
    static func importFile(_ url: URL) throws -> [Template] {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = CoordinatedFile.read(url) else { throw CocoaError(.fileReadNoSuchFile) }
        let base = NotebookStore.safeName(url.deletingPathExtension().lastPathComponent)
        var images: [UIImage] = []
        if let pdf = PDFDocument(data: data), pdf.pageCount > 0 {
            for i in 0..<min(pdf.pageCount, maxPages) {
                if let page = pdf.page(at: i) { images.append(render(page)) }
            }
        } else if let img = UIImage(data: data) {
            images.append(normalize(img))
        } else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var created: [Template] = []
        for (i, img) in images.enumerated() {
            let name = images.count == 1 ? base : "\(base) · p\(i + 1)"
            let file = uniqueName(name) + ".png"
            guard let png = img.pngData() else { continue }
            try CoordinatedFile.write(png, to: folder.appendingPathComponent(file))
            cache.setObject(img, forKey: file as NSString)
            created.append(Template(file: file))
        }
        return created
    }

    static func delete(_ t: Template) {
        try? CoordinatedFile.delete(folder.appendingPathComponent(t.file))
        cache.removeObject(forKey: t.file as NSString)
    }

    private static func uniqueName(_ name: String) -> String {
        let existing = Set(list().map(\.name))
        guard existing.contains(name) else { return name }
        var n = 2
        while existing.contains("\(name) (\(n))") { n += 1 }
        return "\(name) (\(n))"
    }

    /// Página de PDF → imagen del tamaño de la hoja (x2 para que se vea nítida).
    private static func render(_ page: PDFPage) -> UIImage {
        let target = CGSize(width: Notebook.pageSize.width * 2, height: Notebook.pageSize.height * 2)
        let box = page.bounds(for: .cropBox)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: target))
            let scale = min(target.width / box.width, target.height / box.height)
            let drawn = CGSize(width: box.width * scale, height: box.height * scale)
            let cg = ctx.cgContext
            cg.translateBy(x: (target.width - drawn.width) / 2, y: (target.height + drawn.height) / 2)
            cg.scaleBy(x: scale, y: -scale)
            cg.translateBy(x: -box.minX, y: -box.minY)
            page.draw(with: .cropBox, to: cg)
        }
    }

    /// Imagen → tamaño de la hoja (rellena sin deformar).
    private static func normalize(_ img: UIImage) -> UIImage {
        let target = CGSize(width: Notebook.pageSize.width * 2, height: Notebook.pageSize.height * 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: target))
            let s = max(target.width / img.size.width, target.height / img.size.height)
            let size = CGSize(width: img.size.width * s, height: img.size.height * s)
            img.draw(in: CGRect(x: (target.width - size.width) / 2, y: (target.height - size.height) / 2,
                                width: size.width, height: size.height))
        }
    }
}
