import SwiftUI

/// «Qué estudiar»: todo el libro (o toda la carpeta), o solo los capítulos / PDF que elijas.
/// Afecta la guía, las materias, las tarjetas y el examen de práctica de este cuaderno.
struct StudyScopeButton: View {
    @ObservedObject var store: NotebookStore
    @State private var showing = false

    private var summary: String {
        let scope = store.studyScope
        if scope.isEmpty { return store.isFolder ? "Toda la carpeta" : "Todo el libro" }
        let n = store.scopeOptions.filter { scope.contains($0.key) || scope.contains(StudyScope.pdfKey($0.source)) }.count
        return n == 1 ? "1 capítulo" : "\(n) capítulos"
    }

    var body: some View {
        Button { showing = true } label: {
            Label("Qué estudiar: \(summary)", systemImage: "scope")
                .font(.subheadline.weight(.semibold))
        }
        .sheet(isPresented: $showing) { StudyScopeSheet(store: store) }
    }
}

struct StudyScopeSheet: View {
    @ObservedObject var store: NotebookStore
    @Environment(\.dismiss) private var dismiss
    @State private var selection: Set<String> = []
    @State private var renaming: ChapterMark?
    @State private var newTitle = ""

    private var bySource: [(String, [NotebookStore.ScopeOption])] {
        var order: [String] = []
        var map: [String: [NotebookStore.ScopeOption]] = [:]
        for o in store.scopeOptions {
            if map[o.source] == nil { order.append(o.source) }
            map[o.source, default: []].append(o)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        selection = []
                    } label: {
                        Label(store.isFolder ? "Toda la carpeta" : "Todo el libro",
                              systemImage: selection.isEmpty ? "checkmark.circle.fill" : "circle")
                    }
                } footer: {
                    Text("Si el libro es gigante, elige solo los capítulos que estás estudiando. Los capítulos salen de los que marcaste con el botón «Capítulo» del libro o, si no marcaste ninguno, del índice del PDF.")
                }
                ForEach(bySource, id: \.0) { source, options in
                    Section {
                        if bySource.count > 1 {
                            toggleRow(key: StudyScope.pdfKey(source), title: "PDF completo",
                                      count: options.reduce(0) { $0 + $1.count }, symbol: "doc.richtext")
                        }
                        ForEach(options) { o in
                            toggleRow(key: o.key, title: o.title, count: o.count, symbol: "bookmark")
                        }
                    } header: {
                        if bySource.count > 1 { Text(source.isEmpty ? store.bookName : source) }
                    }
                }
                if !store.chapters.isEmpty {
                    Section("Capítulos que marcaste") {
                        ForEach(store.chapters) { ch in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ch.title)
                                    Text((ch.source.isEmpty ? "" : ch.source + " · ") + "empieza en la p. \(ch.pageIndex + 1)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Renombrar") { newTitle = ch.title; renaming = ch }
                                    .buttonStyle(.borderless)
                            }
                            .swipeActions {
                                Button(role: .destructive) { store.deleteChapter(ch.id) } label: {
                                    Label("Quitar", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Qué estudiar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") {
                        store.setStudyScope(selection)
                        dismiss()
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
            }
            .onAppear { selection = store.studyScope }
            .alert("Nombre del capítulo", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Título", text: $newTitle)
                Button("Guardar") {
                    if let ch = renaming { store.renameChapter(ch.id, to: newTitle) }
                    renaming = nil
                }
                Button("Cancelar", role: .cancel) { renaming = nil }
            } message: {
                Text("El nuevo nombre se verá al volver a abrir el libro.")
            }
        }
    }

    private func toggleRow(key: String, title: String, count: Int, symbol: String) -> some View {
        let on = selection.contains(key)
        return Button {
            if on { selection.remove(key) } else { selection.insert(key) }
        } label: {
            HStack {
                Image(systemName: on ? "checkmark.square.fill" : "square")
                    .foregroundStyle(on ? Color.accentColor : Color.secondary)
                Label(title, systemImage: symbol)
                    .foregroundStyle(.primary)
                Spacer()
                Text("\(count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }
}
