import UIKit
import PDFKit

/// Organiza las marcas del libro en una guía de estudio por temas.
/// El tema sale del índice del PDF (capítulos y secciones). Si el PDF no tiene índice,
/// se agrupa por bloques de 10 páginas.
enum StudyGuide {
    struct Section: Identifiable {
        let topic: String
        let marks: [StudyMark]
        var id: String { topic }
        var firstPage: Int { marks.map(\.pageIndex).min() ?? 0 }
        var lastPage: Int { marks.map(\.pageIndex).max() ?? 0 }
        func count(_ action: ReviewAction) -> Int { marks.filter { $0.action == action }.count }
    }

    /// Orden de cada tipo de marca dentro de un tema: primero lo que se pregunta.
    static let actionOrder: [ReviewAction] = [.question, .memorize, .summary, .connect, .doubt]

    static func build(items: [AnnotationItem], pdf: PDFDocument) -> [StudyMark] {
        let outline = topics(of: pdf)
        var seen: [String: Int] = [:]
        return items.map { item in
            // Id estable (para recordar qué repasaste) y único aunque repitas el mismo texto.
            let base = "\(item.pageIndex)|\(item.group)|\(item.text.prefix(80))"
            let n = seen[base, default: 0]
            seen[base] = n + 1
            return StudyMark(
                id: n == 0 ? base : "\(base)#\(n)",
                pageIndex: item.pageIndex,
                action: item.action,
                group: item.group,
                kind: item.kind,
                text: item.text,
                hex: item.color.withAlphaComponent(1).hexString,
                tags: item.tags,
                topic: topic(for: item.pageIndex, y: item.bounds.maxY, in: outline),
                context: item.context,
                y: Double(item.bounds.maxY),
                author: item.author
            )
        }
    }

    /// Entrada del índice: página y altura del título en ella (coordenadas PDF, mayor = más arriba).
    struct Entry {
        let page: Int
        let y: CGFloat
        let title: String
    }

    /// Entradas del índice (dos niveles) en el orden del libro.
    static func topics(of pdf: PDFDocument) -> [Entry] {
        var result: [Entry] = []
        func walk(_ item: PDFOutline, depth: Int, parent: String?) {
            for i in 0..<item.numberOfChildren {
                guard let child = item.child(at: i) else { continue }
                let title = (child.label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !title.isEmpty, let dest = child.destination, let page = dest.page {
                    let full = depth == 0 || parent == nil ? title : "\(parent!) › \(title)"
                    result.append(Entry(page: pdf.index(for: page), y: headingY(dest, title: title, page: page),
                                        title: full))
                }
                if depth < 1 { walk(child, depth: depth + 1, parent: title.isEmpty ? parent : title) }
            }
        }
        if let root = pdf.outlineRoot { walk(root, depth: 0, parent: nil) }
        return result.sorted { $0.page == $1.page ? $0.y > $1.y : $0.page < $1.page }
    }

    /// Altura del título en su página. Si el índice no la dice, se busca el título en el texto;
    /// si tampoco aparece, se toma el borde superior de la página.
    private static func headingY(_ dest: PDFDestination, title: String, page: PDFPage) -> CGFloat {
        let top = page.bounds(for: .cropBox).maxY
        let y = dest.point.y
        // Valor «sin especificar» de PDFKit = un número enorme.
        if y.isFinite, y > -1, y < 100_000 { return min(y, top) }
        if let text = page.string {
            let r = (text as NSString).range(of: title, options: [.caseInsensitive, .diacriticInsensitive])
            if r.location != NSNotFound, let sel = page.selection(for: r) {
                return sel.bounds(for: page).maxY + 2
            }
        }
        return top
    }

    /// Tema al que pertenece una marca: el último título del índice que está antes de ella
    /// (en una página anterior, o más arriba en la misma página).
    static func topic(for page: Int, y: CGFloat, in outline: [Entry]) -> String {
        if let entry = outline.last(where: { $0.page < page || ($0.page == page && $0.y >= y - 4) }) {
            return entry.title
        }
        if let first = outline.first, page <= first.page { return "Introducción" }
        let start = (page / 10) * 10
        return "Páginas \(start + 1)–\(start + 10)"
    }

    /// Agrupa por tema, en el orden del libro; dentro de cada tema, preguntas primero.
    static func sections(_ marks: [StudyMark], key: (StudyMark) -> String = { $0.topic }) -> [Section] {
        var order: [String] = []
        var byTopic: [String: [StudyMark]] = [:]
        let inBookOrder = marks.sorted { ($0.source, $0.pageIndex, -$0.y) < ($1.source, $1.pageIndex, -$1.y) }
        for m in inBookOrder {
            let k = key(m)
            if byTopic[k] == nil { order.append(k) }
            byTopic[k, default: []].append(m)
        }
        return order.map { topic in
            let list = byTopic[topic] ?? []
            let sorted = list.sorted { a, b in
                let ia = a.action.flatMap { actionOrder.firstIndex(of: $0) } ?? 99
                let ib = b.action.flatMap { actionOrder.firstIndex(of: $0) } ?? 99
                if ia != ib { return ia < ib }
                return a.pageIndex == b.pageIndex ? a.y > b.y : a.pageIndex < b.pageIndex
            }
            return Section(topic: topic, marks: sorted)
        }
    }

    static func label(for action: ReviewAction?) -> String {
        switch action {
        case .question?: return "Pregunta"
        case .memorize?: return "Memorizar"
        case .summary?: return "Idea"
        case .connect?: return "Conectar"
        case .doubt?: return "Duda"
        case .research?: return "Buscar más"
        default: return "Marca"
        }
    }

    static func symbol(for action: ReviewAction?) -> String {
        switch action {
        case .question?: return "questionmark.circle.fill"
        case .memorize?: return "brain.head.profile"
        case .summary?: return "lightbulb.fill"
        case .connect?: return "link"
        case .doubt?: return "exclamationmark.bubble.fill"
        case .research?: return "questionmark.circle.fill"
        default: return "highlighter"
        }
    }
}
