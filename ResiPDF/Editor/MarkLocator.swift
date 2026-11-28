import PDFKit
import UIKit

/// Lleva el PDF a una marca (desde las dudas, ideas y preguntas del cuaderno) y la ilumina
/// con un recuadro que parpadea unos segundos, para encontrarla de un vistazo.
enum MarkLocator {
    static func reveal(_ request: RevealRequest, in view: PDFView) {
        guard let doc = view.document, let page = doc.page(at: request.pageIndex) else { return }
        let rect = locate(request, on: page) ?? fallbackRect(request, on: page)

        // Centra la marca en pantalla (con un poco de margen arriba).
        let target = rect.insetBy(dx: 0, dy: -120)
        view.go(to: target, on: page)

        let flash = PDFAnnotation(bounds: rect.insetBy(dx: -5, dy: -4), forType: .square, withProperties: nil)
        flash.color = UIColor.systemOrange
        flash.interiorColor = UIColor.systemOrange.withAlphaComponent(0.18)
        let border = PDFBorder()
        border.lineWidth = 3
        flash.border = border
        flash.setValue("resiflash:" + UUID().uuidString, forAnnotationKey: .name)
        page.addAnnotation(flash)
        UINotificationFeedbackGenerator().notificationOccurred(.success)

        // Parpadea 3 veces y desaparece. No se registra en deshacer ni se guarda.
        for i in 1...6 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35 * Double(i)) {
                flash.shouldDisplay = i % 2 == 0
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) {
            page.removeAnnotation(flash)
        }
    }

    /// Busca la marca por su texto; si no, la más cercana a su altura.
    private static func locate(_ request: RevealRequest, on page: PDFPage) -> CGRect? {
        var groups: [String: (rect: CGRect, text: String)] = [:]
        var loose: [(CGRect, String)] = []
        for a in page.annotations {
            guard !MaskStyle.isMask(a), !AnnotationController.isStamp(a) else { continue }
            let text = (a.contents ?? "")
            if let g = AnnotationController.groupID(of: a) {
                var entry = groups[g] ?? (rect: CGRect.null, text: "")
                entry.rect = entry.rect.union(a.bounds)
                if entry.text.isEmpty { entry.text = text }
                groups[g] = entry
            } else {
                loose.append((a.bounds, text))
            }
        }
        let all = groups.values.map { ($0.rect, $0.text) } + loose
        guard !all.isEmpty else { return nil }

        let wanted = normalize(request.text)
        if wanted.count >= 3 {
            let key = String(wanted.prefix(40))
            if let hit = all.first(where: { !$0.1.isEmpty && normalize($0.1).hasPrefix(key) })
                ?? all.first(where: { !$0.1.isEmpty && (normalize($0.1).contains(key) || wanted.contains(normalize($0.1))) }) {
                return hit.0
            }
            // Texto del libro (círculos y flechas no guardan el texto en la anotación).
            if let pageText = page.string {
                let r = (pageText as NSString).range(of: String(request.text.prefix(30)),
                                                     options: [.caseInsensitive, .diacriticInsensitive])
                if r.location != NSNotFound, let sel = page.selection(for: r) {
                    return sel.bounds(for: page)
                }
            }
        }
        if request.y > 0 {
            return all.min { abs($0.0.maxY - request.y) < abs($1.0.maxY - request.y) }?.0
        }
        return nil
    }

    /// Sin anotación: una franja a la altura guardada (o arriba de la página).
    private static func fallbackRect(_ request: RevealRequest, on page: PDFPage) -> CGRect {
        let b = page.bounds(for: .cropBox)
        let y = request.y > 0 ? CGFloat(request.y) : b.maxY - 60
        return CGRect(x: b.minX + 30, y: y - 18, width: b.width - 60, height: 22)
    }

    private static func normalize(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }
}
