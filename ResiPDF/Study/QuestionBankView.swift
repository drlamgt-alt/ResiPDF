import SwiftUI
import UniformTypeIdentifiers

/// Banco de preguntas: cada uno añade preguntas de examen y vota las más probables.
/// En un grupo de estudio se suman las de todos (con su autor); sin grupo, es tu banco personal.
struct QuestionBankView: View {
    @ObservedObject var store: NotebookStore
    @Environment(\.dismiss) private var dismiss

    @State private var practice = false
    @State private var revealed: Set<String> = []
    @State private var editing: BankQuestion?
    @State private var adding = false
    @State private var addingError = false
    @State private var editingError: BankQuestion?
    @State private var showErrors = false
    @State private var ankiShare: ExportFiles?
    @State private var importingAnki = false
    /// Abre directo en «Mis errores».
    var startWithErrors = false

    private var shown: [BankQuestion] { store.bank.filter { $0.isError == showErrors } }

    /// Tus marcas de «Pregunta de examen» que aún no están en el banco.
    private var suggestions: [StudyMark] {
        let used = Set(store.bank.compactMap(\.markID))
        return store.studyMarks.filter { m in
            (m.action == .question || m.tags.contains { ReviewAction.fromTag($0) == .question })
                && !used.contains(m.id) && !m.text.isEmpty
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Ver", selection: $showErrors) {
                        Text("Preguntas (\(store.bank.filter { !$0.isError }.count))").tag(false)
                        Text("Mis errores (\(store.bank.filter(\.isError).count))").tag(true)
                    }
                    .pickerStyle(.segmented)
                    Toggle(isOn: $practice) {
                        Label("Modo práctica (respuestas tapadas)", systemImage: "eye.slash")
                    }
                } footer: {
                    Text(store.isShared
                         ? "Banco del grupo: lo que añade cada uno aparece aquí con su nombre. Vota ▲ las que crees que vienen en el examen."
                         : "Tu banco personal. Si el libro está en una carpeta de grupo, se comparte con tus compañeros.")
                }

                Section(showErrors ? "Mis errores (\(shown.count))" : "Preguntas (\(shown.count))") {
                    if shown.isEmpty {
                        Text(showErrors
                             ? "Anota aquí cada pregunta que falles en TrueLearn, ENARM o un simulacro (con foto o texto), con su tema y por qué la fallaste. Con la respuesta se vuelve tarjeta de repaso."
                             : "Aún no hay preguntas. Añade una con + o desde tus marcas de abajo.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(shown) { q in row(q) }
                }

                if showErrors, !errorTopics.isEmpty {
                    Section("Temas donde más fallas") {
                        ForEach(errorTopics, id: \.0) { topic, n in
                            HStack {
                                Text(topic)
                                Spacer()
                                Text("\(n)").monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                if !showErrors, !suggestions.isEmpty {
                    Section("De tus marcas «Pregunta de examen»") {
                        ForEach(suggestions.prefix(30)) { m in
                            HStack {
                                Text(m.text).lineLimit(3)
                                Spacer()
                                Button {
                                    var q = BankQuestion(question: "¿\(m.text)?", answer: m.context,
                                                         pageIndex: m.pageIndex, author: Author.current)
                                    q.markID = m.id
                                    q.markText = m.text
                                    q.markY = m.y
                                    store.addToBank(q)
                                } label: {
                                    Image(systemName: "plus.circle.fill").font(.title3)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(Theme.accent)
                                .accessibilityLabel("Añadir al banco")
                            }
                        }
                    }
                }
            }
            .navigationTitle("Banco de preguntas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Listo") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { adding = true } label: { Label("Nueva pregunta", systemImage: "plus.bubble") }
                        Button { addingError = true } label: { Label("Anotar un error", systemImage: "xmark.octagon") }
                        Section("Anki") {
                            Button {
                                if let url = AnkiExport.file(for: store) { ankiShare = ExportFiles(urls: [url]) }
                            } label: { Label("Exportar mis tarjetas a Anki", systemImage: "square.and.arrow.up") }
                            Button { importingAnki = true } label: {
                                Label("Importar de Anki (.txt)", systemImage: "square.and.arrow.down")
                            }
                        }
                    } label: { Label("Añadir", systemImage: "plus") }
                }
            }
            .sheet(item: $ankiShare) { ShareSheet(items: $0.urls) }
            .fileImporter(isPresented: $importingAnki, allowedContentTypes: [.plainText, .tabSeparatedText, .text]) { result in
                guard case .success(let url) = result else { return }
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else { return }
                for (q, a) in AnkiExport.questions(from: text) {
                    var item = BankQuestion(question: q, answer: a, author: Author.current)
                    item.citation = "Anki"
                    store.addToBank(item)
                }
            }
            .sheet(isPresented: $adding) {
                BankEditor(title: "Nueva pregunta", initial: BankQuestion(question: "", author: Author.current),
                           requireCitation: store.isShared) { q in
                    store.addToBank(q)
                }
            }
            .sheet(isPresented: $addingError) {
                ErrorEditor(initial: BankQuestion(question: "", author: Author.current)) { store.saveBankItem($0) }
            }
            .sheet(item: $editingError) { q in
                ErrorEditor(initial: q) { store.saveBankItem($0) }
            }
            .sheet(item: $editing) { q in
                BankEditor(title: "Editar pregunta", initial: q, requireCitation: store.isShared) { edited in
                    store.saveBankItem(edited)
                }
            }
        }
        .tint(Theme.accent)
        .onAppear { if startWithErrors { showErrors = true } }
    }

    /// Temas con más errores anotados.
    private var errorTopics: [(String, Int)] {
        let errs = store.bank.filter(\.isError)
        let counts = Dictionary(grouping: errs) { $0.topic.isEmpty ? "Sin tema" : $0.topic }.mapValues(\.count)
        return counts.sorted { $0.value > $1.value }.prefix(5).map { ($0.key, $0.value) }
    }

    private func row(_ q: BankQuestion) -> some View {
        let voted = q.votes.contains(Author.current)
        let hidden = practice && !revealed.contains(q.id)
        return HStack(alignment: .top, spacing: 12) {
            Button {
                store.vote(q.id)
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: voted ? "arrowtriangle.up.fill" : "arrowtriangle.up")
                    Text("\(q.votes.count)").font(.caption.monospacedDigit().weight(.bold))
                }
                .foregroundStyle(voted ? Theme.accent : Color.secondary)
                .frame(width: 34)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(voted ? "Ya votaste" : "Votar: viene en el examen")

            VStack(alignment: .leading, spacing: 6) {
                if q.isDoubtful {
                    Label(q.flagNote.isEmpty ? "Dato dudoso: revisar en el libro" : "Dato dudoso: \(q.flagNote)",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                } else if q.verified {
                    Label("Verificado en el libro", systemImage: "checkmark.seal.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                }
                if q.isError {
                    HStack(spacing: 6) {
                        if !q.topic.isEmpty { tagPill(q.topic, .red) }
                        if !q.reason.isEmpty { tagPill(q.reason, .orange) }
                    }
                }
                Text(q.question).font(.body.weight(.semibold))
                if !q.answer.isEmpty {
                    if hidden {
                        Button("Ver respuesta") { revealed.insert(q.id) }
                            .font(.caption.weight(.semibold))
                    } else {
                        Text(q.answer).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 8) {
                    Label(Author.isMine(q.author) ? "Tú" : q.author, systemImage: "person.fill")
                    if let p = q.pageIndex { Text("p. \(p + 1)") }
                    if !q.citation.isEmpty { Label(q.citation, systemImage: "book.closed").lineLimit(1) }
                    if let url = URL(string: q.videoURL), !q.videoURL.isEmpty {
                        Link(destination: url) { Label("Video", systemImage: "play.rectangle.fill") }
                    }
                    SourcesMenu(query: q.markText ?? q.question) {
                        Label("Investigar", systemImage: "magnifyingglass")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .swipeActions {
            if Author.isMine(q.author) {
                Button("Borrar", role: .destructive) { store.deleteFromBank(q.id) }
            }
            Button("Editar") { if q.isError { editingError = q } else { editing = q } }.tint(.orange)
        }
        .swipeActions(edge: .leading) {
            Button { store.toggleFlag(q.id) } label: {
                Label(q.flags.contains(Author.current) ? "Ya no es dudoso" : "Dato dudoso",
                      systemImage: "exclamationmark.triangle")
            }
            .tint(.orange)
            if q.isDoubtful {
                Button { store.markVerified(q.id, citation: q.citation) } label: {
                    Label("Verificado", systemImage: "checkmark.seal")
                }
                .tint(.green)
            }
        }
    }

    private func tagPill(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.15)))
            .foregroundStyle(color)
    }
}

private struct BankEditor: View {
    let title: String
    let initial: BankQuestion
    /// En el banco del grupo la cita es obligatoria (para no estudiar errores de otros).
    var requireCitation = false
    let onSave: (BankQuestion) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var question = ""
    @State private var answer = ""
    @State private var page = ""
    @State private var citation = ""
    @State private var video = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Pregunta") {
                    TextField("Ej. ¿Cuál es la arteria del apéndice?", text: $question, axis: .vertical)
                        .lineLimit(2...6)
                }
                Section("Respuesta") {
                    TextField("Respuesta corta", text: $answer, axis: .vertical)
                        .lineLimit(2...8)
                }
                Section("Página del libro (opcional)") {
                    TextField("Ej. 413", text: $page).keyboardType(.numberPad)
                }
                Section {
                    TextField("Libro, edición y página (ej. Sabiston 21.ª ed., p. 1301)", text: $citation)
                } header: {
                    Text(requireCitation ? "Fuente (obligatoria en el grupo)" : "Fuente")
                } footer: {
                    Text("Con la cita, cualquiera del grupo puede comprobar el dato antes de estudiarlo.")
                }
                Section("Video (opcional)") {
                    TextField("Enlace de YouTube, WebSurg…", text: $video)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        var q = initial
                        q.question = question
                        q.answer = answer
                        if let n = Int(page), n > 0 { q.pageIndex = n - 1 }
                        q.citation = citation.trimmingCharacters(in: .whitespaces)
                        q.videoURL = video.trimmingCharacters(in: .whitespaces)
                        onSave(q)
                        dismiss()
                    }
                    .disabled(question.trimmingCharacters(in: .whitespaces).isEmpty
                              || (requireCitation && citation.trimmingCharacters(in: .whitespaces).isEmpty))
                }
            }
            .onAppear {
                question = initial.question
                answer = initial.answer
                page = initial.pageIndex.map { String($0 + 1) } ?? ""
                citation = initial.citation
                video = initial.videoURL
            }
        }
    }
}
