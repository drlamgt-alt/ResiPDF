import SwiftUI
import PDFKit

/// Tarjetas de imagen (oclusión) a partir de las tapas del libro.
/// Por cada página con tapas se guarda una imagen de la zona (sin tapas ni marcas) y la posición
/// de cada tapa; en el repaso se cubre una y se ven las demás.
enum OcclusionMaker {
    /// Recorre el PDF y actualiza las figuras con tapas del cuaderno. Rápido si nada cambió.
    static func update(store: NotebookStore, pdf: PDFDocument, source: String) {
        guard store.exists else { return }
        let existing = Dictionary(store.occlusions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var list: [OcclusionImage] = []
        var images: [String: UIImage] = [:]
        for i in 0..<pdf.pageCount {
            guard let page = pdf.page(at: i) else { continue }
            let masks = page.annotations.filter(MaskStyle.isMask)
            guard !masks.isEmpty else { continue }
            let pageBox = page.bounds(for: .mediaBox)
            var region = masks.reduce(masks[0].bounds) { $0.union($1.bounds) }.insetBy(dx: -60, dy: -60)
            region = region.intersection(pageBox)
            guard region.width > 10, region.height > 10 else { continue }
            let rects: [[Double]] = masks.map { m in
                let b = m.bounds
                return [Double((b.minX - region.minX) / region.width),
                        Double((region.maxY - b.maxY) / region.height),
                        Double(b.width / region.width),
                        Double(b.height / region.height)]
            }
            let ids = masks.map { ($0.value(forAnnotationKey: .name) as? String) ?? UUID().uuidString }
            let id = "occ-\(i)-" + (source.isEmpty ? "libro" : source)
            let topic = store.marks.first { $0.pageIndex == i && $0.source == source && !$0.topic.isEmpty }?.topic
                ?? "Figuras con tapas"
            if let old = existing[id], old.maskIDs == ids, rounded(old.rects) == rounded(rects) {
                var same = old
                same.topic = topic
                list.append(same)
                continue
            }
            let file = "tapas-\(UUID().uuidString).jpg"
            images[file] = render(page: page, region: region)
            list.append(OcclusionImage(id: id, file: file, pageIndex: i, rects: rects, maskIDs: ids,
                                       topic: topic, source: source))
        }
        store.setOcclusions(list, images: images, source: source)
    }

    private static func rounded(_ r: [[Double]]) -> [[Int]] { r.map { $0.map { Int(($0 * 1000).rounded()) } } }

    /// Dibuja la zona de la página sin anotaciones (las tapas y los resaltados no salen).
    static func render(page: PDFPage, region: CGRect, maxSide: CGFloat = 1400) -> UIImage {
        let scale = min(3, maxSide / max(region.width, region.height))
        let size = CGSize(width: region.width * scale, height: region.height * scale)
        let shown = page.displaysAnnotations
        page.displaysAnnotations = false
        defer { page.displaysAnnotations = shown }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let cg = ctx.cgContext
            cg.translateBy(x: 0, y: size.height)
            cg.scaleBy(x: scale, y: -scale)
            // draw(with:to:) dibuja la página con el origen de su caja en (0, 0).
            let box = page.bounds(for: .mediaBox)
            cg.translateBy(x: -(region.minX - box.minX), y: -(region.minY - box.minY))
            page.draw(with: .mediaBox, to: cg)
        }
    }
}

/// Figura de una tarjeta de imagen: la tapa a adivinar va en naranja; al voltear, se destapa.
struct OcclusionCardImage: View {
    let image: UIImage?
    let rects: [[Double]]
    let target: Int?
    let revealed: Bool

    var body: some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .overlay {
                    GeometryReader { geo in
                        ForEach(rects.indices, id: \.self) { i in
                            let r = rects[i]
                            if r.count == 4 {
                                let frame = CGRect(x: r[0] * geo.size.width, y: r[1] * geo.size.height,
                                                   width: r[2] * geo.size.width, height: r[3] * geo.size.height)
                                let isTarget = i == target
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(isTarget ? (revealed ? Color.clear : Color.orange) : Color.clear)
                                    .overlay(RoundedRectangle(cornerRadius: 3)
                                        .strokeBorder(isTarget ? Color.orange : Color.secondary.opacity(0.4),
                                                      lineWidth: isTarget ? 3 : 1))
                                    .frame(width: frame.width, height: frame.height)
                                    .position(x: frame.midX, y: frame.midY)
                            }
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .frame(maxHeight: 460)
                .animation(.easeOut(duration: 0.2), value: revealed)
        } else {
            Label("La imagen aún no se descarga de iCloud", systemImage: "icloud.and.arrow.down")
                .foregroundStyle(.secondary)
        }
    }
}
