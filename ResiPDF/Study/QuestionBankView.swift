import SwiftUI

/// Banco de preguntas: cada uno añade preguntas de examen y vota las más probables.
/// En un grupo de estudio se suman las de todos (con su autor); sin grupo, es tu banco personal.
struct QuestionBankView: View {
    @ObservedObject var store: NotebookStore
    @Environment(\.dismiss) private var dismiss

    @State private var practice = false
    @State private var revealed: Set<String> = []
    @State private var editing: BankQuestion?
    @State private var adding = false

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
                    Toggle(isOn: $practice) {
                        Label("Modo práctica (respuestas tapadas)", systemImage: "eye.slash")
                    }
                } footer: {
                    Text(store.isShared
                         ? "Banco del grupo: lo que añade cada uno aparece aquí con su nombre. Vota ▲ las que crees que vienen en el examen."
                         : "Tu banco personal. Si el libro está en una carpeta de grupo, se comparte con tus compañeros.")
                }

                Section("Preguntas (\(store.bank.count))") {
                    if store.bank.isEmpty {
                        Text("Aún no hay preguntas. Añade una con + o desde tus marcas de abajo.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(store.bank) { q in row(q) }
                }

                if !suggestions.isEmpty {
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
                    Button { adding = true } label: { Label("Nueva pregunta", systemImage: "plus") }
                }
            }
            .sheet(isPresented: $adding) {
                BankEditor(title: "Nueva pregunta", initial: BankQuestion(question: "", author: Author.current)) { q in
                    store.addToBank(q)
                }
            }
            .sheet(item: $editing) { q in
                BankEditor(title: "Editar pregunta", initial: q) { edited in
                    store.updateBank(q.id, question: edited.question, answer: edited.answer)
                }
            }
        }
        .tint(Theme.accent)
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
            Button("Editar") { editing = q }.tint(.orange)
        }
    }
}

private struct BankEditor: View {
    let title: String
    let initial: BankQuestion
    let onSave: (BankQuestion) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var question = ""
    @State private var answer = ""
    @State private var page = ""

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
                        onSave(q)
                        dismiss()
                    }
                    .disabled(question.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                question = initial.question
                answer = initial.answer
                page = initial.pageIndex.map { String($0 + 1) } ?? ""
            }
        }
    }
}
