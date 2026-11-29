import SwiftUI

/// Pregunta de examen del anexo A: lo RESALTADO es la pregunta y lo SUBRAYADO cerca es su concepto.
struct QuestionPair: Identifiable {
    let question: StudyMark?
    let concept: StudyMark?
    var id: String { (question?.id ?? "-") + "|" + (concept?.id ?? "-") }
    var anchor: StudyMark { (question ?? concept)! }

    /// Frente y reverso (para Anki y para leerla en voz alta).
    var front: String {
        if let q = question { return q.text.trimmingCharacters(in: .whitespacesAndNewlines) }
        return "¿Qué es «\(concept?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")»?"
    }

    var back: String {
        if let c = concept, question != nil { return c.text.trimmingCharacters(in: .whitespacesAndNewlines) }
        let m = anchor
        return m.context.isEmpty ? m.text : m.context
    }
}

/// Hoja de anexo: se llena sola con las marcas del libro (o con las figuras recortadas).
struct AnnexView: View {
    let kind: AnnexKind
    @ObservedObject var store: NotebookStore
    let presets: [MarkPreset]
    let onGo: (Int) -> Void
    let onInsert: (NotebookFigure) -> Void
    var onReveal: ((StudyMark) -> Void)? = nil
    /// Página del libro abierta (para las investigaciones).
    var currentPage: Int? = nil
    var source: String = ""

    @State private var ankiFile: ExportFiles?

    private static func tagActions(_ m: StudyMark) -> Set<ReviewAction> {
        Set(m.tags.compactMap(ReviewAction.fromTag))
    }

    /// Marcas de cada anexo.
    /// - A · Preguntas: todos los colores, excepto «No entendí».
    /// - B · Memorizar: solo lo que lleva la etiqueta «Memorizar» (lo más importante de lo importante).
    /// - D · No entendí y E · Buscar más: por su color o su etiqueta.
    static func entries(_ kind: AnnexKind, in marks: [StudyMark]) -> [StudyMark] {
        let base = marks.filter { !$0.group.hasPrefix("Sello") && $0.group != "Comentarios" }
        let list: [StudyMark]
        switch kind {
        case .questions:
            list = base.filter { m in
                !m.text.trimmingCharacters(in: .whitespaces).isEmpty && m.action != nil
                    && m.action != .doubt && !tagActions(m).contains(.doubt)
            }
        case .memorize:
            list = base.filter { tagActions($0).contains(.memorize) }
        case .doubts:
            list = base.filter { $0.action == .doubt || tagActions($0).contains(.doubt) }
        case .searchMore:
            list = base.filter { $0.action == .research || tagActions($0).contains(.research) }
        case .figures, .investigations:
            list = []
        }
        return list.sorted { ($0.source, $0.pageIndex, -$0.y) < ($1.source, $1.pageIndex, -$1.y) }
    }

    /// Empareja cada resaltado (pregunta) con el subrayado más cercano de su página (concepto).
    static func pairs(_ marks: [StudyMark]) -> [QuestionPair] {
        let byPage = Dictionary(grouping: entries(.questions, in: marks)) { "\($0.source)#\($0.pageIndex)" }
        var out: [QuestionPair] = []
        for (_, list) in byPage {
            let questions = list.filter { !$0.isUnderline }.sorted { $0.y > $1.y }
            var concepts = list.filter { $0.isUnderline }
            for q in questions {
                if let i = concepts.indices.min(by: { abs(concepts[$0].y - q.y) < abs(concepts[$1].y - q.y) }),
                   abs(concepts[i].y - q.y) < 160 {
                    out.append(QuestionPair(question: q, concept: concepts.remove(at: i)))
                } else {
                    out.append(QuestionPair(question: q, concept: nil))
                }
            }
            out += concepts.map { QuestionPair(question: nil, concept: $0) }
        }
        return out.sorted { a, b in
            (a.anchor.source, a.anchor.pageIndex, -a.anchor.y) < (b.anchor.source, b.anchor.pageIndex, -b.anchor.y)
        }
    }

    /// Cuántos elementos tiene cada anexo (para el número del botón).
    static func count(_ kind: AnnexKind, store: NotebookStore) -> Int {
        switch kind {
        case .figures: return store.figures.count
        case .questions: return pairs(store.marks).count
        case .investigations: return store.research.count
        default: return entries(kind, in: store.marks).count
        }
    }

    private var entries: [StudyMark] { Self.entries(kind, in: store.marks) }

    private var hint: String {
        switch kind {
        case .figures:
            return "Recorta figuras del libro con la herramienta ✂︎ (menú ⋯ del dock): enmarca la imagen con el Pencil."
        case .questions:
            return "Se llena con todo lo que marcas, de cualquier color excepto «No entendí». Lo RESALTADO es la pregunta y lo SUBRAYADO cerca es su concepto (la respuesta)."
        case .memorize:
            return "Solo lo que lleva la etiqueta «Memorizar»: lo más importante de lo importante. Ponla con el botón 🏷 después de marcar."
        case .doubts:
            return "Lo que marcas con el color «No entendí» (o la etiqueta). Pregúntalo al adjunto o investígalo."
        case .searchMore:
            return "Lo que marcas con el color «Buscar más» (o la etiqueta). Toca ChatGPT, Gemini o Google: la respuesta queda en el anexo F."
        case .investigations:
            return "Lo que preguntaste a ChatGPT, Gemini o Google, con su respuesta y la página del libro."
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("ANEXO \(kind.letter)")
                        .font(.caption.weight(.bold))
                        .kerning(1)
                        .foregroundStyle(.secondary)
                    Label(kind.title, systemImage: kind.symbol)
                        .font(.title2.weight(.bold))
                    Text(hint)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Divider()
                switch kind {
                case .figures: figures
                case .questions: questions
                case .investigations:
                    ResearchAnnex(store: store, currentPage: currentPage, source: source, onGo: onGo)
                default: list
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
            .padding(12)
            .environment(\.colorScheme, .light)
        }
        .sheet(item: $ankiFile) { ShareSheet(items: $0.urls) }
    }

    private func locate(_ m: StudyMark) -> some View {
        LocateButton(mark: m) { if let onReveal { onReveal(m) } else { onGo(m.pageIndex) } }
    }

    // MARK: - A · Preguntas

    @ViewBuilder
    private var questions: some View {
        let list = Self.pairs(store.marks)
        if list.isEmpty {
            Text("Todavía no hay nada aquí.")
                .foregroundStyle(.secondary)
                .padding(.vertical, 24)
        } else {
            Button {
                let rows = list.map { p in
                    (p.front, p.back + "<br><small>p. \(p.anchor.pageIndex + 1)</small>",
                     p.anchor.chapterName.replacingOccurrences(of: " ", with: "_"))
                }
                if let url = AnkiExport.file(name: "Preguntas · " + store.bookName, rows: rows) {
                    ankiFile = ExportFiles(urls: [url])
                }
            } label: {
                Label("Exportar las \(list.count) preguntas a Anki", systemImage: "square.and.arrow.up")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            ForEach(Array(list.enumerated()), id: \.element.id) { n, pair in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(n + 1).")
                        .font(.body.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Color(pair.anchor.color.withAlphaComponent(1)))
                        .frame(minWidth: 28, alignment: .trailing)
                    VStack(alignment: .leading, spacing: 8) {
                        if let q = pair.question {
                            labeled("PREGUNTA", q, bold: true)
                        }
                        if let c = pair.concept {
                            labeled("CONCEPTO", c, bold: pair.question == nil)
                        }
                    }
                }
                .padding(.vertical, 4)
                Divider().opacity(0.5)
            }
        }
    }

    private func labeled(_ title: String, _ m: StudyMark, bold: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.caption2.weight(.heavy))
                    .kerning(0.6)
                    .foregroundStyle(Color(m.color.darker()))
                locate(m)
            }
            Text(m.displayText)
                .font(bold ? .body.weight(.semibold) : .body)
                .underline(m.isUnderline, color: Color(m.color))
                .textSelection(.enabled)
        }
    }

    // MARK: - Listas (B, D, E)

    @ViewBuilder
    private var list: some View {
        if entries.isEmpty {
            Text("Todavía no hay nada aquí.")
                .foregroundStyle(.secondary)
                .padding(.vertical, 24)
        } else {
            ForEach(Array(entries.enumerated()), id: \.element.id) { n, item in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(n + 1).")
                        .font(.body.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Color(item.color.withAlphaComponent(1)))
                        .frame(minWidth: 28, alignment: .trailing)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.displayText)
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                        HStack(spacing: 6) {
                            locate(item)
                            ForEach(item.tags, id: \.self) { tag in
                                Text(tag)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color(.tertiarySystemFill)))
                            }
                        }
                        if kind == .searchMore || kind == .doubts {
                            HStack(spacing: 8) {
                                ForEach(ResearchEngine.allCases) { engine in
                                    Button {
                                        store.addResearch(term: item.text, answer: "", engine: engine.rawValue,
                                                          pageIndex: item.pageIndex, source: item.source)
                                        engine.open(term: item.text, context: item.context)
                                    } label: {
                                        Label(engine.rawValue, systemImage: engine.symbol)
                                    }
                                }
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
                .padding(.vertical, 4)
                Divider().opacity(0.5)
            }
        }
    }

    // MARK: - C · Figuras

    @ViewBuilder
    private var figures: some View {
        if store.figures.isEmpty {
            Text("Todavía no has recortado figuras.")
                .foregroundStyle(.secondary)
                .padding(.vertical, 24)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 16)], spacing: 16) {
                ForEach(store.figures) { figure in
                    VStack(alignment: .leading, spacing: 6) {
                        Group {
                            if let img = store.image(named: figure.file) {
                                Image(uiImage: img).resizable().scaledToFit()
                            } else {
                                Color(.tertiarySystemFill)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: 170)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color(.separator), lineWidth: 0.5))
                        Text(figure.caption)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .contentShape(Rectangle())
                    .contextMenu {
                        Button { onInsert(figure) } label: {
                            Label("Insertar en la hoja actual", systemImage: "square.and.arrow.down.on.square")
                        }
                        Button { onGo(figure.sourcePage) } label: {
                            Label("Ir a la p. \(figure.sourcePage + 1) del libro", systemImage: "book")
                        }
                        Button(role: .destructive) { store.deleteFigure(figure.id) } label: {
                            Label("Eliminar figura", systemImage: "trash")
                        }
                    }
                    .onTapGesture { onInsert(figure) }
                }
            }
        }
    }
}
