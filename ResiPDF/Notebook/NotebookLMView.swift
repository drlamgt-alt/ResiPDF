import SwiftUI

/// Sección «NotebookLM» del cuaderno.
///
/// NotebookLM no tiene API para cuentas personales, así que el enlace es de ida y vuelta:
/// 1. **Enlazar**: guardas el enlace de tu cuaderno de NotebookLM (se sincroniza con tus iPads y el iPhone).
/// 2. **Preparar fuentes**: comparte a NotebookLM (o a Drive) los PDF y un resumen de tus marcas,
///    dudas y preguntas, para que lo use como fuente.
/// 3. **Traer de NotebookLM**: pegas lo que te respondió (resumen, guía, preguntas) y se guarda aquí;
///    si son preguntas con respuesta, pasan al banco de preguntas y a tus tarjetas.
struct NotebookLMView: View {
    @ObservedObject var store: NotebookStore
    /// PDF de este cuaderno (en una carpeta de estudio son varios).
    var pdfURLs: [URL] = []

    @Environment(\.openURL) private var openURL
    @State private var link = ""
    @State private var pasted = ""
    @State private var noteTitle = ""
    @State private var share: ExportFiles?
    @State private var message: String?
    @State private var openedNote: LMNote?

    static let home = URL(string: "https://notebooklm.google.com")!

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles.rectangle.stack.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(Theme.accent.gradient)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("NotebookLM").font(.headline)
                        Text("Usa tus PDF y tus marcas como fuentes de NotebookLM y trae de vuelta sus resúmenes y preguntas.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section {
                TextField("https://notebooklm.google.com/notebook/…", text: $link)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit { store.setNotebookLMURL(link) }
                HStack {
                    Button {
                        store.setNotebookLMURL(link)
                        message = "Enlace guardado"
                    } label: { Label("Guardar enlace", systemImage: "link") }
                        .disabled(link == store.notebookLMURL)
                    Spacer()
                    Button { openURL(URL(string: link) ?? Self.home) } label: {
                        Label(link.isEmpty ? "Abrir NotebookLM" : "Abrir mi cuaderno", systemImage: "arrow.up.forward.app")
                    }
                }
                .buttonStyle(.borderless)
            } header: {
                Text("1 · Enlace")
            } footer: {
                Text("En NotebookLM, abre (o crea) el cuaderno del tema, toca «Compartir» › «Copiar enlace» y pégalo aquí.")
            }

            Section {
                Button { prepareSources() } label: {
                    Label(pdfURLs.isEmpty ? "Compartir el resumen de mis marcas"
                          : "Compartir \(pdfURLs.count) PDF + resumen de mis marcas",
                          systemImage: "square.and.arrow.up.on.square")
                }
            } header: {
                Text("2 · Preparar fuentes")
            } footer: {
                Text("Guárdalos en Google Drive (o compártelos a la app de NotebookLM) y añádelos como fuentes. El resumen lleva tus ideas, conceptos, dudas y preguntas por tema, con la página de cada una.")
            }

            Section {
                TextField("Título (ej. Resumen de apendicitis)", text: $noteTitle)
                TextEditor(text: $pasted)
                    .frame(minHeight: 120)
                    .overlay(alignment: .topLeading) {
                        if pasted.isEmpty {
                            Text("Pega aquí lo que te dio NotebookLM…")
                                .foregroundStyle(.tertiary)
                                .padding(.top, 8)
                                .padding(.leading, 5)
                                .allowsHitTesting(false)
                        }
                    }
                HStack {
                    Button("Pegar") { pasted = UIPasteboard.general.string ?? pasted }
                    Spacer()
                    Button("Guardar nota") {
                        store.addLMNote(title: noteTitle, text: pasted)
                        message = "Nota guardada"
                        pasted = ""; noteTitle = ""
                    }
                    .disabled(pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("Pasar preguntas al banco") { importQuestions() }
                        .disabled(LMImport.questions(in: pasted).isEmpty)
                }
                .buttonStyle(.borderless)
            } header: {
                Text("3 · Traer de NotebookLM")
            } footer: {
                Text("Pídele a NotebookLM: «Hazme 20 preguntas de examen con su respuesta, en formato P: … R: …». Las preguntas pasan al banco y se vuelven tarjetas de repaso.")
            }

            if !store.lmNotes.isEmpty {
                Section("Notas de NotebookLM") {
                    ForEach(store.lmNotes) { note in
                        Button { openedNote = note } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(note.title).font(.subheadline.weight(.semibold))
                                Text(note.text).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                Text(note.created.formatted(date: .abbreviated, time: .shortened)
                                     + (note.author.isEmpty ? "" : " · \(note.author)"))
                                    .font(.caption2).foregroundStyle(.tertiary)
                            }
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button("Borrar", role: .destructive) { store.deleteLMNote(note.id) }
                        }
                    }
                }
            }
        }
        .onAppear { link = store.notebookLMURL }
        .onChange(of: store.revision) { _, _ in if link.isEmpty { link = store.notebookLMURL } }
        .sheet(item: $share) { ShareSheet(items: $0.urls) }
        .sheet(item: $openedNote) { note in
            NavigationStack {
                ScrollView {
                    Text(note.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding()
                }
                .navigationTitle(note.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Listo") { openedNote = nil } }
                    ToolbarItem(placement: .primaryAction) {
                        Button { UIPasteboard.general.string = note.text } label: { Image(systemName: "doc.on.doc") }
                    }
                }
            }
        }
        .overlay(alignment: .bottom) {
            if let message {
                Text(message)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.thinMaterial, in: Capsule())
                    .padding(.bottom, 20)
                    .task {
                        try? await Task.sleep(nanoseconds: 1_800_000_000)
                        self.message = nil
                    }
            }
        }
    }

    private func prepareSources() {
        let md = LMImport.summary(of: store)
        let name = NotebookStore.safeName("Resumen de marcas · " + store.bookName) + ".md"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try? md.data(using: .utf8)?.write(to: url, options: .atomic)
        share = ExportFiles(urls: pdfURLs + [url])
    }

    private func importQuestions() {
        let found = LMImport.questions(in: pasted)
        for (q, a) in found {
            var item = BankQuestion(question: q, answer: a, author: Author.current)
            item.topic = noteTitle
            item.citation = "NotebookLM"
            store.addToBank(item)
        }
        store.addLMNote(title: noteTitle.isEmpty ? "Preguntas de NotebookLM" : noteTitle, text: pasted)
        message = found.count == 1 ? "1 pregunta al banco" : "\(found.count) preguntas al banco"
        pasted = ""; noteTitle = ""
    }
}

/// Lo mismo, como hoja aparte (desde una carpeta de estudio, sin abrir el cuaderno).
struct NotebookLMSheet: View {
    @StateObject private var store: NotebookStore
    let pdfURLs: [URL]
    @Environment(\.dismiss) private var dismiss

    init(bookName: String, pdfURLs: [URL]) {
        _store = StateObject(wrappedValue: NotebookStore(bookName: bookName))
        self.pdfURLs = pdfURLs
    }

    var body: some View {
        NavigationStack {
            NotebookLMView(store: store, pdfURLs: pdfURLs)
                .navigationTitle("NotebookLM")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { store.saveNow(); dismiss() } } }
        }
    }
}

/// Texto que va y viene de NotebookLM.
enum LMImport {
    /// Reconoce «P: … R: …», «Pregunta: … Respuesta: …», «Q: … A: …» y listas numeradas con «?».
    static func questions(in text: String) -> [(String, String)] {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let qPrefixes = ["p:", "pregunta:", "q:", "question:"]
        let aPrefixes = ["r:", "respuesta:", "a:", "answer:"]
        func strip(_ s: String, _ prefixes: [String]) -> String? {
            var t = s.replacingOccurrences(of: "**", with: "")
            // Quita la numeración: «1.», «1)», «- ».
            if let r = t.range(of: #"^(\d+[\.\)]|[-•*])\s*"#, options: .regularExpression) { t.removeSubrange(r) }
            let low = t.lowercased()
            for p in prefixes where low.hasPrefix(p) {
                return String(t.dropFirst(p.count)).trimmingCharacters(in: .whitespaces)
            }
            return nil
        }
        var out: [(String, String)] = []
        var q: String?
        var a = ""
        func flush() {
            if let qq = q, !qq.isEmpty { out.append((qq, a.trimmingCharacters(in: .whitespaces))) }
            q = nil; a = ""
        }
        for line in lines {
            if let s = strip(line, qPrefixes) {
                flush(); q = s
            } else if let s = strip(line, aPrefixes), q != nil {
                a = s
            } else if line.hasSuffix("?"), line.range(of: #"^\d+[\.\)]\s*"#, options: .regularExpression) != nil {
                flush()
                q = line.replacingOccurrences(of: #"^\d+[\.\)]\s*"#, with: "", options: .regularExpression)
            } else if q != nil {
                a += (a.isEmpty ? "" : " ") + line
            }
        }
        flush()
        return out
    }

    /// Resumen en Markdown de las marcas y preguntas del cuaderno (fuente para NotebookLM).
    static func summary(of store: NotebookStore) -> String {
        var md = "# \(store.bookName)\n\nResumen de mis marcas hecho con Bisturi PDF (\(Date().formatted(date: .abbreviated, time: .omitted))).\n"
        let marks = store.marks.filter { !$0.text.isEmpty }
        let byTopic = Dictionary(grouping: marks) { $0.topic.isEmpty ? "Sin tema" : $0.topic }
        for topic in byTopic.keys.sorted() {
            md += "\n## \(topic)\n"
            for m in byTopic[topic]!.sorted(by: { ($0.pageIndex, -$0.y) < ($1.pageIndex, -$1.y) }) {
                let label = m.group.isEmpty ? m.kind : m.group
                let tags = m.tags.isEmpty ? "" : " [\(m.tags.joined(separator: ", "))]"
                let from = m.source.isEmpty ? "" : "\(m.source), "
                md += "- **\(label)**: \(m.text) _(\(from)p. \(m.pageIndex + 1))_\(tags)\n"
            }
        }
        let bank = store.bank
        if !bank.isEmpty {
            md += "\n## Preguntas\n"
            for q in bank {
                md += "- P: \(q.question)\n"
                if !q.answer.isEmpty { md += "  R: \(q.answer)\n" }
            }
        }
        return md
    }
}

/// Estado de la sincronización del cuaderno, a la vista (para confiar en que nada se pierde).
struct SyncStateChip: View {
    let state: NotebookStore.SyncState
    var onTap: (String) -> Void = { _ in }
    @ObservedObject private var sync = SyncFolder.shared

    var body: some View {
        let (symbol, text, color): (String, String, Color) = {
            switch state {
            case .idle: return (sync.isConnected ? "checkmark.icloud" : "ipad", sync.isConnected ? "Al día" : "En este iPad", .secondary)
            case .pending: return ("arrow.triangle.2.circlepath", "Guardando…", .orange)
            case .saved: return (sync.isConnected ? "checkmark.icloud.fill" : "checkmark.circle", "Guardado", .green)
            case .merged: return ("arrow.triangle.merge", "Unido con otro dispositivo", Theme.accent)
            case .failed: return ("exclamationmark.icloud", "No se pudo guardar", .red)
            }
        }()
        return Button { onTap(text) } label: {
            Label(text, systemImage: symbol)
                .labelStyle(.iconOnly)
                .font(.subheadline)
                .foregroundStyle(color)
        }
        .buttonStyle(.plain)
        .help(text)
            .accessibilityLabel("Sincronización: \(text)")
    }
}
