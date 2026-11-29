import SwiftUI
import PencilKit

/// Un cuaderno guardado (para la biblioteca «Cuadernos»).
struct NotebookSummary: Identifiable {
    let id: URL                 // carpeta del cuaderno
    let notebook: Notebook
    let firstPage: UIImage?

    var title: String { notebook.bookTitle }
    var pageCount: Int { notebook.pages.count }
    var figureCount: Int { notebook.figures.count }
    var questionCount: Int { notebook.studyMarks.filter { $0.action == .question }.count }
    var studyCount: Int { notebook.studyMarks.count }
    var reviewedCount: Int { notebook.studyMarks.filter { notebook.reviewed.contains($0.id) }.count }
    var dueCount: Int { StudyCards.dueCount(in: notebook) }
}

/// Resultado de la búsqueda en todos los cuadernos.
struct LibraryHit: Identifiable {
    let id = UUID()
    let item: NotebookSummary
    let mark: StudyMark?
    let pageTitle: String?
}

enum NotebookLibrary {
    /// Lee todos los cuadernos de la carpeta (en segundo plano: iCloud puede tener que bajarlos).
    static func scan(_ root: URL) -> [NotebookSummary] {
        let fm = FileManager.default
        let folders = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil,
                                                   options: [.skipsHiddenFiles])) ?? []
        return folders.compactMap { folder -> NotebookSummary? in
            guard folder.hasDirectoryPath,
                  let data = CoordinatedFile.read(folder.appendingPathComponent("cuaderno.json")),
                  let nb = try? JSONDecoder().decode(Notebook.self, from: data) else { return nil }
            return NotebookSummary(id: folder, notebook: nb, firstPage: nil)
        }
        .sorted { $0.notebook.modified > $1.notebook.modified }
    }
}

/// «Cuadernos»: todos tus cuadernos, de todos los libros, como en la biblioteca de GoodNotes.
/// Se puede abrir cada uno sin su libro (hojas, guía de estudio y anexos).
struct NotebookLibraryView: View {
    @EnvironmentObject private var settings: SettingsStore
    @ObservedObject private var sync = SyncFolder.shared
    @State private var items: [NotebookSummary] = []
    @State private var loading = true
    @State private var query = ""
    @State private var sortByName = false
    @State private var toDelete: NotebookSummary?
    @State private var opened: NotebookSummary?
    @State private var openSection: NotebookSection?
    @State private var exportFiles: ExportFiles?
    @State private var exportError = false
    @State private var studyMode: StudySession.Mode?
    @State private var showNewNotebook = false
    @State private var showMethod = false
    @State private var openedBook: OpenedBook?
    @State private var backupsFor: NotebookSummary?
    @State private var pickingBook = false
    @State private var bookError: BookError?
    @State private var micro = false
    @State private var preCase = false
    @State private var errorsStore: NotebookStore?

    /// Libro que ya está abierto detrás de esta pantalla (tocar su portada solo cierra la biblioteca).
    var currentBook: String? = nil
    var onReturnToCurrent: (() -> Void)? = nil
    @State private var newName = ""

    private let columns = [GridItem(.adaptive(minimum: 180, maximum: 230), spacing: 28)]

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespaces) }

    private var visible: [NotebookSummary] {
        let q = trimmedQuery
        let list = q.isEmpty ? items : items.filter { $0.title.localizedCaseInsensitiveContains(q) }
        return sortByName ? list.sorted { $0.title.localizedCompare($1.title) == .orderedAscending } : list
    }

    /// Busca en los nombres de hojas y en las marcas (texto, frase, tema y etiquetas) de todos los cuadernos.
    private var hits: [LibraryHit] {
        let q = trimmedQuery
        guard q.count >= 2 else { return [] }
        var out: [LibraryHit] = []
        // Bilingüe: «colecistectomía» también encuentra «cholecystectomy».
        let variants = Bilingual.variants(q)
        for item in items {
            // Título de la hoja o lo escrito a mano en ella (reconocido en el iPad).
            let handwriting = HandwritingIndex.load(item.title)
            for page in item.notebook.pages
            where Bilingual.matches(page.title + " " + (handwriting[page.id.uuidString]?.text ?? ""), variants) {
                out.append(LibraryHit(item: item, mark: nil, pageTitle: page.title))
            }
            for m in item.notebook.marks where !m.group.hasPrefix("Sello") {
                if Bilingual.matches(m.text + " " + m.context + " " + m.topic + " " + m.tags.joined(separator: " "), variants) {
                    out.append(LibraryHit(item: item, mark: m, pageTitle: nil))
                }
            }
            if out.count > 200 { break }
        }
        return out
    }

    @ViewBuilder
    private var searchResults: some View {
        let books = visible
        let found = hits
        if books.isEmpty && found.isEmpty {
            ContentUnavailableView.search(text: trimmedQuery)
        } else {
            if !books.isEmpty {
                Text("Cuadernos").font(.title3.weight(.bold))
                LazyVGrid(columns: columns, alignment: .leading, spacing: 30) {
                    ForEach(books) { item in
                        Button { open(item) } label: { NotebookCover(item: item) }
                            .buttonStyle(.plain)
                    }
                }
            }
            if !found.isEmpty {
                Text("En tus marcas y hojas (\(found.count))").font(.title3.weight(.bold))
                VStack(spacing: 0) {
                    ForEach(found) { hit in
                        Button {
                            if let title = hit.pageTitle, let page = hit.item.notebook.pages.first(where: { $0.title == title }) {
                                open(hit.item, section: .page(page.id))
                            } else {
                                open(hit.item, section: .guide)
                            }
                        } label: { hitRow(hit) }
                        .buttonStyle(.plain)
                        Divider().padding(.leading, 44)
                    }
                }
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
            }
        }
        if trimmedQuery.count >= 3 {
            BookTextResults(query: trimmedQuery) { url, page in
                BookShelf.shared.updatePage(url.deletingPathExtension().lastPathComponent, page)
                openBook(url)
            }
        }
    }

    private func hitRow(_ hit: LibraryHit) -> some View {
        HStack(alignment: .top, spacing: 12) {
            if let m = hit.mark {
                Image(systemName: StudyGuide.symbol(for: m.action))
                    .foregroundStyle(Color(UIColor(hex: m.hex).darker(0.2)))
                    .frame(width: 20)
            } else {
                Image(systemName: "doc.text").foregroundStyle(.secondary).frame(width: 20)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(hit.mark?.displayText ?? hit.pageTitle ?? "")
                    .font(.body)
                    .lineLimit(2)
                    .foregroundStyle(.primary)
                Text(hit.mark.map { "\(hit.item.title) · \($0.topic) · p. \($0.pageIndex + 1)" }
                     ?? "\(hit.item.title) · hoja")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    /// Abre un libro de la estantería (o vuelve al que ya está abierto detrás).
    private func openBook(_ url: URL) {
        let name = url.deletingPathExtension().lastPathComponent
        if name == currentBook, let back = onReturnToCurrent {
            back()
            return
        }
        switch BookOpener.open(url) {
        case .success(let book): openedBook = book
        case .failure(let error): bookError = error
        }
    }

    private func open(_ item: NotebookSummary, section: NotebookSection? = nil) {
        openSection = section
        opened = item
    }

    /// Abre (o crea) el cuaderno de una carpeta de estudio.
    private func openNotebook(named name: String) {
        if let item = items.first(where: { $0.title == name }) { open(item, section: .guide); return }
        let store = NotebookStore(bookName: name)
        if !store.exists {
            store.create()
            store.saveNow()
        }
        open(NotebookSummary(id: store.folder, notebook: store.notebook ?? Notebook(bookTitle: name, pages: []),
                             firstPage: nil), section: .guide)
        Task { await reload(checkSync: false) }
    }

    private func createNotebook() {
        let name = NotebookStore.safeName(newName.isEmpty ? "Cuaderno \(items.count + 1)" : newName)
        newName = ""
        let store = NotebookStore(bookName: name)
        if !store.exists {
            store.create()
            store.saveNow()
        }
        let summary = NotebookSummary(id: store.folder, notebook: store.notebook ?? Notebook(bookTitle: name, pages: []),
                                      firstPage: nil)
        open(summary, section: store.pages.first.map { .page($0.id) })
        Task { await reload(checkSync: false) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if trimmedQuery.isEmpty, UIDevice.current.userInterfaceIdiom != .phone {
                    BookShelfView(onOpen: openBook, onOpenOther: { pickingBook = true })
                }
                SyncStatusBanner()
                if loading && items.isEmpty {
                    ProgressView("Buscando cuadernos…")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                } else if items.isEmpty {
                    ContentUnavailableView {
                        Label("Aún no hay cuadernos", systemImage: "books.vertical")
                    } description: {
                        Text("Abre un libro y toca 📖 «Cuaderno» en la barra superior: cada libro tiene el suyo, con guía de estudio, tarjetas y anexos que se llenan solos. También puedes crear un cuaderno suelto para clases o casos clínicos.")
                    } actions: {
                        Button { showNewNotebook = true } label: { Label("Nuevo cuaderno", systemImage: "plus") }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding(.top, 40)
                } else if !trimmedQuery.isEmpty {
                    searchResults
                } else {
                    Text("Tus cuadernos")
                        .font(.title3.weight(.bold))
                        .padding(.top, 4)
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 30) {
                        ForEach(visible) { item in
                            Button { open(item) } label: { NotebookCover(item: item) }
                                .buttonStyle(.plain)
                                .contextMenu { menu(item) }
                        }
                        NewNotebookTile { showNewNotebook = true }
                    }
                    StudyHomePanel(items: items,
                                   onReview: { studyMode = .review },
                                   onExam: { studyMode = .exam },
                                   onOpen: { open($0) })
                    StudyPlanCard(items: items,
                                  onMicro: { micro = true },
                                  onPreCase: { preCase = true },
                                  onErrors: { errorsStore = ErrorsNotebook.store() })
                    summaryStrip
                }
                if trimmedQuery.isEmpty {
                    StudyFoldersSection(
                        onOpenPDF: { url in DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { openBook(url) } },
                        onOpenNotebook: { name in DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { openNotebook(named: name) } })
                }
            }
            .padding(24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Cuadernos")
        .searchable(text: $query, prompt: "Buscar en cuadernos y marcas")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Picker("Ordenar", selection: $sortByName) {
                        Label("Recientes", systemImage: "clock").tag(false)
                        Label("Nombre", systemImage: "textformat").tag(true)
                    }
                } label: {
                    Label("Ordenar", systemImage: "arrow.up.arrow.down")
                }
            }
            ToolbarItem(placement: .topBarLeading) {
                Button { showNewNotebook = true } label: {
                    Label("Nuevo cuaderno", systemImage: "plus")
                }
            }
            ToolbarItem(placement: .topBarLeading) {
                Button { showMethod = true } label: {
                    Label("Cómo estudiar", systemImage: "graduationcap")
                }
            }
        }
        .refreshable { await reload(checkSync: true) }
        .task(id: sync.pulse) {
            OfflineKeeper.keepEverythingDownloaded()
            await reload(checkSync: false)
        }
        .fullScreenCover(item: $opened, onDismiss: { Task { await reload(checkSync: false) } }) { item in
            NotebookReader(bookName: item.title, section: openSection)
                .environmentObject(settings)
        }
        .fullScreenCover(item: $studyMode, onDismiss: { Task { await reload(checkSync: false) } }) { mode in
            FlashcardsView(mode: mode, stores: items.map { NotebookStore(bookName: $0.title) })
        }
        .fullScreenCover(isPresented: $micro, onDismiss: { Task { await reload(checkSync: false) } }) {
            let stores = items.map { NotebookStore(bookName: $0.title) }
            let due = items.reduce(0) { $0 + $1.dueCount }
            FlashcardsView(mode: due > 0 ? .review : .exam, stores: stores,
                           limit: StudyPlan.microSize, title: "Entre casos · 2 min")
        }
        .sheet(isPresented: $preCase) { PreCaseListView(notebooks: items.map(\.notebook)) }
        .sheet(item: $errorsStore, onDismiss: { Task { await reload(checkSync: false) } }) { store in
            QuestionBankView(store: store, startWithErrors: true)
        }
        .sheet(isPresented: $showMethod) { StudyMethodView() }
        .sheet(item: $backupsFor) { item in
            NotebookBackupsView(bookName: item.title) { Task { await reload(checkSync: false) } }
        }
        .fileImporter(isPresented: $pickingBook, allowedContentTypes: [.pdf]) { result in
            if case .success(let url) = result { openBook(BookOpener.copyIntoSyncIfNeeded(url)) }
        }
        .fullScreenCover(item: $openedBook, onDismiss: { Task { await reload(checkSync: false) } }) { book in
            BookEditorCover(book: book) { openedBook = nil }
                .environmentObject(settings)
        }
        .alert("ResiPDF", isPresented: Binding(get: { bookError != nil }, set: { if !$0 { bookError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(bookError?.message ?? "")
        }
        .alert("Nuevo cuaderno", isPresented: $showNewNotebook) {
            TextField("Nombre (p. ej. «Guardia de cirugía»)", text: $newName)
            Button("Crear") { createNotebook() }
            Button("Cancelar", role: .cancel) { newName = "" }
        } message: {
            Text("Un cuaderno suelto, sin libro: para clases, casos clínicos o guardias.")
        }
        .confirmationDialog(
            "¿Eliminar el cuaderno de «\(toDelete?.title ?? "")»?",
            isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Eliminar cuaderno", role: .destructive) {
                if let item = toDelete { delete(item) }
            }
        } message: {
            Text(sync.isConnected
                 ? "Se borran sus hojas y figuras en todos tus dispositivos. No se puede deshacer. El PDF y sus marcas no se tocan."
                 : "Se borran sus hojas y figuras. No se puede deshacer. El PDF y sus marcas no se tocan.")
        }
        .sheet(item: $exportFiles) { files in
            ShareSheet(items: files.urls)
        }
        .alert("No se pudo exportar el cuaderno", isPresented: $exportError) {
            Button("OK", role: .cancel) {}
        }
    }

    /// Resumen de todo lo que estás estudiando.
    private var summaryStrip: some View {
        let questions = items.reduce(0) { $0 + $1.questionCount }
        let study = items.reduce(0) { $0 + $1.studyCount }
        let reviewed = items.reduce(0) { $0 + $1.reviewedCount }
        return HStack(spacing: 12) {
            stat("\(items.count)", "cuadernos", "books.vertical.fill", .blue)
            stat("\(questions)", "preguntas", "questionmark.circle.fill", .purple)
            stat(study == 0 ? "—" : "\(Int(Double(reviewed) / Double(study) * 100)) %", "repasado",
                 "checkmark.circle.fill", .green)
        }
    }

    private func stat(_ value: String, _ label: String, _ symbol: String, _ color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.title2).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 0) {
                Text(value).font(.title3.weight(.bold).monospacedDigit())
                Text(label).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private func menu(_ item: NotebookSummary) -> some View {
        Button { open(item) } label: { Label("Abrir", systemImage: "book") }
        Button { open(item, section: .guide) } label: { Label("Guía de estudio", systemImage: "list.star") }
        Menu {
            ForEach(NotebookExporter.Format.allCases) { format in
                Button { export(item, format) } label: { Label(format.label, systemImage: format.symbol) }
            }
        } label: { Label("Exportar", systemImage: "square.and.arrow.up") }
        Menu {
            ForEach(Notebook.coverColors, id: \.self) { hex in
                Button { setCover(item, hex) } label: {
                    Label(hex == item.notebook.coverHex ? "Actual" : " ", systemImage: "circle.fill")
                }
                .tint(Color(UIColor(hex: hex)))
            }
        } label: { Label("Color de portada", systemImage: "paintpalette") }
        Button { backupsFor = item } label: { Label("Copias de seguridad…", systemImage: "clock.arrow.circlepath") }
        Divider()
        Button(role: .destructive) { toDelete = item } label: { Label("Eliminar cuaderno", systemImage: "trash") }
    }

    private func reload(checkSync: Bool) async {
        if checkSync { sync.checkNow() }
        loading = true
        let roots = [sync.notebooksRoot] + StudyGroups.shared.allNotebookRoots
        let found: [NotebookSummary] = await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                cont.resume(returning: roots.flatMap(NotebookLibrary.scan)
                    .sorted { $0.notebook.modified > $1.notebook.modified })
            }
        }
        items = found
        StudyReminders.reschedule(found.map(\.notebook))
        for s in found { HandwritingIndex.update(book: s.title, pages: s.notebook.pages) }
        loading = false
    }

    private func export(_ item: NotebookSummary, _ format: NotebookExporter.Format) {
        let store = NotebookStore(bookName: item.title)
        do {
            exportFiles = ExportFiles(urls: try NotebookExporter.export(store: store, format: format))
        } catch {
            exportError = true
        }
    }

    private func setCover(_ item: NotebookSummary, _ hex: String) {
        let store = NotebookStore(bookName: item.title)
        store.setCover(hex)
        store.saveNow()
        Task { await reload(checkSync: false) }
    }

    private func delete(_ item: NotebookSummary) {
        try? CoordinatedFile.delete(item.id)
        items.removeAll { $0.id == item.id }
        toDelete = nil
    }
}

/// Portada de un cuaderno, al estilo de una libreta.
struct NotebookCover: View {
    let item: NotebookSummary

    var body: some View {
        let color = Color(UIColor(hex: item.notebook.coverHex))
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(LinearGradient(colors: [color, color.opacity(0.78)], startPoint: .topLeading, endPoint: .bottomTrailing))
                // Lomo
                Rectangle()
                    .fill(Color.black.opacity(0.18))
                    .frame(width: 14)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 10))
                VStack(alignment: .leading, spacing: 8) {
                    Text(item.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(3)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 6))
                        .environment(\.colorScheme, .light)
                    Spacer(minLength: 0)
                    if item.studyCount > 0 {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(item.reviewedCount) de \(item.studyCount) repasadas")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                            ProgressView(value: Double(item.reviewedCount), total: Double(max(item.studyCount, 1)))
                                .tint(.white)
                        }
                    }
                }
                .padding(.leading, 26)
                .padding([.top, .trailing, .bottom], 14)
            }
            .aspectRatio(0.74, contentMode: .fit)
            .overlay(alignment: .bottomTrailing) { NotebookCoverBadge(item: item).padding(10) }
            .shadow(color: .black.opacity(0.22), radius: 8, x: 2, y: 5)

            HStack(spacing: 10) {
                Label("\(item.pageCount)", systemImage: "doc.text")
                if item.questionCount > 0 { Label("\(item.questionCount)", systemImage: "questionmark.circle") }
                if item.figureCount > 0 { Label("\(item.figureCount)", systemImage: "photo") }
                Spacer(minLength: 0)
                Text(item.notebook.modified, format: .relative(presentation: .named))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .contentShape(Rectangle())
    }
}

/// Miniatura abajo a la derecha de la portada del cuaderno:
/// - cuaderno de un libro: la portada del libro, en pequeño;
/// - carpeta de estudio: cuadritos apilados con las portadas de sus PDF (se ve que hay varios archivos).
struct NotebookCoverBadge: View {
    let item: NotebookSummary
    @ObservedObject private var shelf = BookShelf.shared

    private var isFolder: Bool { item.title.hasPrefix(StudyFolders.notebookPrefix) }

    /// PDF de la carpeta (los que ya tienen marcas, y los que están en la carpeta).
    private var sources: [String] {
        var names = Array(Set(item.notebook.marks.map(\.source).filter { !$0.isEmpty })).sorted()
        if isFolder {
            let folderName = String(item.title.dropFirst(StudyFolders.notebookPrefix.count))
            if let folder = StudyFolders.list().first(where: { $0.name == folderName }) {
                for url in StudyFolders.pdfs(in: folder) {
                    let n = url.deletingPathExtension().lastPathComponent
                    if !names.contains(n) { names.append(n) }
                }
            }
        }
        return names
    }

    var body: some View {
        if isFolder {
            let list = sources
            ZStack(alignment: .bottomTrailing) {
                ForEach(Array(list.prefix(3).enumerated().reversed()), id: \.offset) { i, name in
                    mini(name, width: 34)
                        .offset(x: CGFloat(-i) * 10, y: CGFloat(-i) * 8)
                }
                if list.isEmpty {
                    ForEach(0..<3, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.9 - Double(i) * 0.15))
                            .frame(width: 30, height: 40)
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.black.opacity(0.15)))
                            .offset(x: CGFloat(-i) * 10, y: CGFloat(-i) * 8)
                    }
                }
            }
            .overlay(alignment: .topLeading) {
                Text("\(max(list.count, 1))")
                    .font(.caption2.weight(.heavy).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule().fill(Color.black.opacity(0.55)))
                    .offset(x: -24, y: -20)
            }
            .accessibilityLabel("Carpeta con \(list.count) archivos")
            .onAppear {
                // Portadas de los PDF de la carpeta (en segundo plano, solo los ya descargados).
                let folderName = String(item.title.dropFirst(StudyFolders.notebookPrefix.count))
                if let folder = StudyFolders.list().first(where: { $0.name == folderName }) {
                    for url in StudyFolders.pdfs(in: folder).prefix(3) { shelf.loadCover(for: url) }
                }
            }
        } else if shelf.cover(item.title) != nil {
            mini(item.title, width: 46)
                .id(shelf.coverVersion)
                .accessibilityLabel("Portada de \(item.title)")
        }
    }

    private func mini(_ name: String, width: CGFloat) -> some View {
        Group {
            if let img = shelf.cover(name) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                ZStack {
                    Color.white
                    Image(systemName: "doc.text").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: width, height: width * 1.32)
        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(Color.white, lineWidth: 1.5))
        .shadow(color: .black.opacity(0.3), radius: 3, x: 1, y: 2)
    }
}

/// Un cuaderno abierto sin su libro (desde «Cuadernos»).
struct NotebookReader: View {
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var store: NotebookStore
    @StateObject private var editor = EditorState()

    init(bookName: String, section: NotebookSection? = nil) {
        let store = NotebookStore(bookName: bookName)
        store.requestedSection = section
        _store = StateObject(wrappedValue: store)
    }

    var body: some View {
        NotebookView(store: store, editor: editor, settings: settings, pdf: nil,
                     fullScreen: .constant(true)) {
            store.saveNow()
            dismiss()
        }
        .overlay(alignment: .top) {
            if let text = editor.toast {
                Text(text)
                    .font(.callout.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.thinMaterial, in: Capsule())
                    .padding(.top, 60)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.2), value: editor.toast)
    }
}

/// Dónde se guardan los cuadernos y si se sincronizan.
struct SyncStatusBanner: View {
    @ObservedObject private var sync = SyncFolder.shared

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: sync.isConnected ? (sync.isICloud ? "checkmark.icloud.fill" : "folder.fill") : "ipad")
                .font(.title2)
                .foregroundStyle(sync.isConnected ? Color.accentColor : Color.secondary)
                .frame(width: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(sync.isConnected ? "Sincronizando en \(sync.displayName)" : "Solo en este iPad")
                    .font(.subheadline.weight(.semibold))
                Text(sync.isConnected
                     ? "Cuadernos, colores, patrones y etiquetas se comparten con tus otros dispositivos."
                     : "Elige una carpeta de iCloud Drive en Preferencias › Sincronización para tenerlos en todos tus iPads.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}
