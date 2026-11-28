import UIKit
import PDFKit
import PencilKit

/// Cuaderno de ejemplo para las capturas: hoja Cornell con «escritura» del Pencil y una figura recortada.
enum DemoNotebook {
    static func populate(_ store: NotebookStore, pdf: PDFDocument, settings: SettingsStore) {
        store.resetForDemo()
        store.create()
        guard let pageID = store.pages.first?.id else { return }
        store.renamePage(pageID, to: "Apendicitis — clase 1")

        // Figura recortada: la sección «Diagnóstico» del capítulo.
        if let sel = pdf.findString("Diagnóstico", withOptions: []).first,
           let page = sel.pages.first {
            let top = sel.bounds(for: page).maxY + 6
            let rect = CGRect(x: 52, y: top - 112, width: 508, height: 112)
            if let image = FigureCropper.image(of: page, rect: rect),
               let figure = store.addFigure(image, sourcePage: pdf.index(for: page)) {
                store.insert(figure, into: pageID)
            }
        }

        let layout = PaperLayout(size: Notebook.pageSize)
        var strokes: [PKStroke] = []
        let ink = PKInk(.pen, color: UIColor(red: 0.10, green: 0.18, blue: 0.45, alpha: 1))
        let red = PKInk(.pen, color: UIColor(red: 0.80, green: 0.15, blue: 0.20, alpha: 1))

        // Columna de preguntas (Cornell)
        var y = layout.header + 2 * layout.lineSpacing - 8
        for words in [[40, 55, 30], [60, 45], [35, 50, 40], [70, 30]] as [[CGFloat]] {
            strokes += scribble(x: 18, y: y, words: words, ink: red)
            y += layout.lineSpacing * 2
        }
        // Notas (debajo de la figura)
        y = layout.header + 24 + 150 + layout.lineSpacing
        for words in [[60, 80, 45, 90], [50, 70, 110], [90, 40, 75, 60], [45, 95, 70], [80, 55, 100, 40], [70, 60]] as [[CGFloat]] {
            strokes += scribble(x: layout.cueWidth + 20, y: y, words: words, ink: ink)
            y += layout.lineSpacing
        }
        // Resumen
        y = layout.summaryTop + layout.lineSpacing + 2
        for words in [[70, 90, 60, 110, 80, 50], [95, 60, 85, 70]] as [[CGFloat]] {
            strokes += scribble(x: 24, y: y, words: words, ink: ink)
            y += layout.lineSpacing
        }
        store.updateDrawing(pageID, PKDrawing(strokes: strokes).dataRepresentation())
        store.addPage(.clinicalCase, after: pageID)
        if let qa = store.addPage(.qa) { store.renamePage(qa, to: "Autoevaluación") }
        store.addPage(.grid)

        // Guía de estudio: copia de las marcas del capítulo, con dos ya repasadas.
        let items = AnnotationBrowser.collect(pdf: pdf, store: settings)
        store.updateMarks(StudyGuide.build(items: items, pdf: pdf))
        for mark in store.studyMarks.prefix(2) { store.toggleReviewed(mark.id) }
        // Dos tarjetas ya repasadas hoy (para la racha de la biblioteca).
        for card in store.flashcards.suffix(2) { store.grade(card.id, .good) }
        store.currentPageID = pageID
        store.saveNow()
    }

    /// Otros cuadernos de ejemplo para la pantalla «Mis cuadernos».
    static func populateLibrary() {
        let ink = PKInk(.pen, color: UIColor(red: 0.10, green: 0.18, blue: 0.45, alpha: 1))
        let examples: [(String, PaperStyle, Int, [String])] = [
            ("Hernias de la pared abdominal", .lined, 4, ["Hernia inguinal", "Técnica de Lichtenstein", "Hernia crural"]),
            ("ATLS — Trauma abdominal", .grid, 7, ["FAST y lavado peritoneal", "Choque hemorrágico", "Lesión esplénica"]),
            ("Colecistitis y colangitis", .dotted, 2, ["Criterios de Tokio", "Tríada de Charcot"]),
        ]
        let cal = Calendar.current
        for (n, (title, paper, extraPages, topics)) in examples.enumerated() {
            let store = NotebookStore(bookName: title)
            store.resetForDemo()
            store.create()
            guard let pageID = store.pages.first?.id else { continue }
            store.setPaper(pageID, paper)
            store.renamePage(pageID, to: "Resumen")
            var strokes: [PKStroke] = []
            var y: CGFloat = 150
            for words in [[80, 60, 110, 50], [70, 95, 60], [100, 45, 80, 65], [60, 120], [85, 70, 90]] as [[CGFloat]] {
                strokes += scribble(x: 60, y: y, words: words, ink: ink)
                y += 68
            }
            store.updateDrawing(pageID, PKDrawing(strokes: strokes).dataRepresentation())
            for _ in 0..<extraPages { store.addPage(paper) }
            // Marcas de ejemplo para que la portada muestre preguntas y progreso.
            let marks = (0..<(extraPages * 3 + 4)).map { i in
                StudyMark(id: "demo-\(i)", pageIndex: i * 3,
                          action: i % 3 == 0 ? .memorize : .question,
                          group: "Demo", kind: "Resaltado", text: "Marca \(i + 1)",
                          hex: "#9B7BEA", tags: [], topic: topics[i % topics.count])
            }
            store.updateMarks(marks)
            // Historial de repaso de la última semana (racha, gráfica y temas débiles).
            for (i, mark) in marks.enumerated() {
                let daysBack = (i + n) % 6
                let when = cal.date(byAdding: .day, value: -daysBack, to: Date()) ?? Date()
                let grade: StudyCards.Grade = (i % 4 == 0 && n != 2) ? .again : .good
                store.grade(mark.id, grade, now: when)
            }
            store.saveNow()
        }
    }

    /// Simula palabras manuscritas con ondas cortas sobre un renglón.
    private static func scribble(x: CGFloat, y: CGFloat, words: [CGFloat], ink: PKInk) -> [PKStroke] {
        var strokes: [PKStroke] = []
        var cursor = x
        var seed: CGFloat = x * 0.37 + y * 0.11
        for width in words {
            var points: [PKStrokePoint] = []
            var t: CGFloat = 0
            while t <= width {
                seed += 0.9
                let amp = 5 + 3 * sin(seed * 1.7)
                let py = y - 8 - amp * sin(t / 3.2) + 2 * sin(t / 11)
                points.append(PKStrokePoint(location: CGPoint(x: cursor + t, y: py),
                                            timeOffset: TimeInterval(t) / 300,
                                            size: CGSize(width: 2.4, height: 2.4),
                                            opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2))
                t += 1.5
            }
            let path = PKStrokePath(controlPoints: points, creationDate: Date())
            strokes.append(PKStroke(ink: ink, path: path))
            cursor += width + 14
        }
        return strokes
    }
}
