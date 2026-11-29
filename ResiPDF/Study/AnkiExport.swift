import Foundation

/// Exportar e importar tarjetas con Anki usando su formato de texto (Archivo › Importar en Anki).
/// Columnas: frente, reverso, etiquetas. Las de Anki se traen como preguntas del banco.
enum AnkiExport {
    static func clean(_ s: String) -> String {
        s.replacingOccurrences(of: "\t", with: " ")
            .replacingOccurrences(of: "\r\n", with: "<br>")
            .replacingOccurrences(of: "\n", with: "<br>")
    }

    static func text(for store: NotebookStore) -> String {
        var lines = ["#separator:tab", "#html:true", "#tags column:3",
                     "#deck:Bisturi::\(clean(store.bookName))"]
        for c in store.flashcards {
            let front = clean(c.front.replacingOccurrences(of: StudyCards.blank, with: "_____"))
            var back = "<b>\(clean(c.answer))</b>"
            if c.back != c.answer { back += "<br><br>" + clean(c.back) }
            back += "<br><small>\(clean(store.bookName)) · p. \(c.pageIndex + 1)</small>"
            let tags = ([c.topic] + c.tags)
                .map { $0.replacingOccurrences(of: " ", with: "_") }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            lines.append([front, back, tags].joined(separator: "\t"))
        }
        return lines.joined(separator: "\n")
    }

    /// Archivo para Anki con filas propias (frente, reverso, etiquetas).
    static func file(name: String, rows: [(String, String, String)]) -> URL? {
        var lines = ["#separator:tab", "#html:true", "#tags column:3", "#deck:Bisturi::\(clean(name))"]
        for (front, back, tags) in rows { lines.append([clean(front), clean(back), clean(tags)].joined(separator: "\t")) }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(NotebookStore.safeName("Anki · " + name) + ".txt")
        do {
            try lines.joined(separator: "\n").data(using: .utf8)?.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    static func file(for store: NotebookStore) -> URL? {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(NotebookStore.safeName("Anki · " + store.bookName) + ".txt")
        do {
            try text(for: store).data(using: .utf8)?.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    /// Lee un .txt/.tsv exportado de Anki («Notas en texto plano»): frente y reverso por línea.
    static func questions(from text: String) -> [(String, String)] {
        text.components(separatedBy: .newlines).compactMap { line in
            guard !line.hasPrefix("#") else { return nil }
            let cols = line.components(separatedBy: "\t")
            guard cols.count >= 2 else { return nil }
            let strip: (String) -> String = {
                $0.replacingOccurrences(of: "<br>", with: "\n")
                    .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let q = strip(cols[0]), a = strip(cols[1])
            return q.isEmpty ? nil : (q, a)
        }
    }
}
