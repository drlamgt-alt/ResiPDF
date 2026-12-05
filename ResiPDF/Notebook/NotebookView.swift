import SwiftUI
import PDFKit

/// Qué se ve en el cuaderno.
enum NotebookSection: Hashable {
    /// Guía de estudio por temas (se arma sola con las marcas).
    case guide
    /// Marcas por materia (anatomía, fisiología, histología…).
    case subjects
    /// Todas las hojas en miniatura (como en GoodNotes).
    case overview
    case page(UUID)
    case annex(AnnexKind)
    /// Enlace con NotebookLM: fuentes de ida, resúmenes y preguntas de vuelta.
    case notebookLM
}

struct ExportFiles: Identifiable {
    let id = UUID()
    let urls: [URL]
}

/// Cuaderno del libro (estilo GoodNotes). Se abre junto al PDF o solo, desde «Cuadernos».
struct NotebookView: View {
    @ObservedObject var store: NotebookStore
    @ObservedObject var editor: EditorState
    @ObservedObject var settings: SettingsStore
    /// nil cuando el cuaderno se abre sin su libro (desde «Cuadernos»).
    let pdf: PDFDocument?
    @Binding var fullScreen: Bool
    /// PDF abierto, cuando el cuaderno es de una carpeta de estudio (varios PDF, un cuaderno).
    var source: String = ""
    /// PDF del cuaderno (para compartirlos a NotebookLM).
    var sourceURLs: [URL] = []
    var onClose: () -> Void

    @State private var section: NotebookSection?
    @StateObject private var canvas = CanvasController()
    @State private var moveImages = false
    /// Candado de la hoja (se recuerda entre cuadernos).
    @AppStorage("cuaderno.candado") private var sheetLocked = false
    @State private var renamingID: UUID?
    @State private var renameText = ""
    @State private var exportFiles: ExportFiles?
    @State private var exporting = false
    @State private var importingTemplate = false

    private var standalone: Bool { pdf == nil }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            sectionStrip
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemGray5))
        }
        .background(Color(.secondarySystemBackground))
        .onAppear(perform: selectInitialSection)
        .onChange(of: store.revision) { _, _ in validateSection() }
        .onChange(of: section) { _, newValue in
            if case .page(let id) = newValue { store.currentPageID = id } else { moveImages = false }
        }
        .task(id: editor.annotationsVersion) {
            // Copia las marcas del libro al cuaderno: así la guía se ve también sin el PDF.
            guard let pdf else { return }
            // Espera a que dejes de marcar: en libros de 1000+ páginas recorrerlas en cada trazo traba.
            if editor.annotationsVersion > 0 {
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                if Task.isCancelled { return }
            }
            let items = AnnotationBrowser.collect(pdf: pdf, store: settings)
            store.updateMarks(StudyGuide.build(items: items, pdf: pdf), source: source)
            OcclusionMaker.update(store: store, pdf: pdf, source: source)
        }
        .onDisappear {
            store.saveNow()
            HandwritingIndex.update(book: store.bookName, pages: store.pages)
        }
        .alert("Nombre de la hoja", isPresented: Binding(
            get: { renamingID != nil },
            set: { if !$0 { renamingID = nil } }
        )) {
            TextField("Título", text: $renameText)
            Button("Guardar") {
                if let id = renamingID { store.renamePage(id, to: renameText) }
                renamingID = nil
            }
            Button("Cancelar", role: .cancel) { renamingID = nil }
        }
        .sheet(item: $exportFiles) { files in
            ShareSheet(items: files.urls)
        }
        .fileImporter(isPresented: $importingTemplate, allowedContentTypes: PaperTemplates.importTypes,
                      allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            var created: [PaperTemplates.Template] = []
            for url in urls { created += (try? PaperTemplates.importFile(url)) ?? [] }
            if let first = created.first {
                addTemplatePage(first.file)
                editor.showToast(created.count == 1 ? "Hoja importada" : "\(created.count) hojas importadas en «Mis hojas»")
            } else {
                editor.showToast("No se pudo importar ese archivo")
            }
        }
        .overlay {
            if exporting {
                ProgressView("Exportando…")
                    .padding(20)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    // MARK: - Barra superior

    private var header: some View {
        HStack(spacing: 14) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color(UIColor(hex: store.notebook?.coverHex ?? "#3B6FD9")))
                    .frame(width: 14, height: 20)
                // Si no cabe junto a los botones, se oculta el título (el color de portada queda).
                ViewThatFits(in: .horizontal) {
                    Text(store.bookName).font(.headline).lineLimit(1)
                    Color.clear.frame(width: 0, height: 0)
                }
                SyncStateChip(state: store.syncState) { editor.showToast($0) }
            }
            .layoutPriority(-1)
            Spacer(minLength: 0)
            if case .page(let id) = section {
                pageStepper(id)
                Menu {
                    Button { canvas.zoom(by: 1.25) } label: { Label("Ampliar", systemImage: "plus.magnifyingglass") }
                    Button { canvas.zoom(by: 0.8) } label: { Label("Reducir", systemImage: "minus.magnifyingglass") }
                    Button { canvas.fitWidth() } label: { Label("Hoja a lo ancho", systemImage: "arrow.left.and.right") }
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                }
                .menuIndicator(.hidden)
                .disabled(sheetLocked)
                .opacity(sheetLocked ? 0.35 : 1)
                .accessibilityLabel("Zoom de la hoja (también con dos dedos)")
                Button {
                    sheetLocked.toggle()
                    editor.showToast(sheetLocked ? "Hoja fija: no se mueve ni cambia de zoom. Puedes seguir escribiendo."
                                                 : "Hoja libre: ya puedes moverla y ampliarla")
                } label: {
                    Image(systemName: sheetLocked ? "lock.fill" : "lock.open")
                        .foregroundStyle(sheetLocked ? Color.orange : Color.primary)
                }
                .accessibilityLabel(sheetLocked ? "Quitar el candado de la hoja" : "Candado: dejar la hoja fija")
                iconButton("pencil.tip.crop.circle", "Mostrar u ocultar bolígrafos") { canvas.toggleTools() }
                iconButton("arrow.uturn.backward", "Deshacer") { canvas.undo() }
                iconButton("arrow.uturn.forward", "Rehacer") { canvas.redo() }
                Button { moveImages.toggle() } label: {
                    Image(systemName: moveImages ? "hand.draw.fill" : "hand.draw")
                        .foregroundStyle(moveImages ? Color.accentColor : Color.primary)
                }
                .accessibilityLabel(moveImages ? "Terminar de mover imágenes" : "Mover imágenes")
            }
            addPageMenu
            exportMenu
            if !standalone {
                iconButton(fullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                           fullScreen ? "Ver junto al libro" : "Cuaderno a pantalla completa") {
                    withAnimation(.spring(response: 0.35)) { fullScreen.toggle() }
                }
            }
            iconButton("xmark", "Cerrar cuaderno") { onClose() }
        }
        .font(.body.weight(.medium))
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func iconButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol) }
            .accessibilityLabel(label)
    }

    /// ‹ 2 / 5 › para pasar de hoja como en un cuaderno.
    private func pageStepper(_ id: UUID) -> some View {
        let pages = store.pages
        let index = pages.firstIndex { $0.id == id } ?? 0
        return HStack(spacing: 6) {
            Button { section = .page(pages[max(index - 1, 0)].id) } label: { Image(systemName: "chevron.left") }
                .disabled(index == 0)
                .accessibilityLabel("Hoja anterior")
            Text("\(index + 1) / \(pages.count)")
                .font(.footnote.monospacedDigit().weight(.semibold))
                .foregroundStyle(.secondary)
                .fixedSize()
            Button { section = .page(pages[min(index + 1, pages.count - 1)].id) } label: { Image(systemName: "chevron.right") }
                .disabled(index >= pages.count - 1)
                .accessibilityLabel("Hoja siguiente")
        }
    }

    private var addPageMenu: some View {
        Menu {
            Section("Nueva hoja") {
                ForEach(PaperStyle.allCases) { paper in
                    Button {
                        var after: UUID?
                        if case .page(let id) = section { after = id }
                        if let id = store.addPage(paper, after: after) { section = .page(id) }
                    } label: {
                        Label(paper.label, systemImage: paper.symbol)
                        Text(paper.hint)
                    }
                }
            }
            Section("Mis hojas") {
                ForEach(PaperTemplates.list()) { t in
                    Button { addTemplatePage(t.file) } label: {
                        Label(t.name, systemImage: "doc.richtext")
                    }
                }
                Button { importingTemplate = true } label: {
                    Label("Importar hoja (PDF o imagen)…", systemImage: "square.and.arrow.down")
                    Text("Desde iCloud Drive o Archivos, como en GoodNotes")
                }
            }
        } label: {
            Image(systemName: "doc.badge.plus")
        }
        .menuIndicator(.hidden)
        .accessibilityLabel("Nueva hoja")
    }

    private var exportMenu: some View {
        Menu {
            Section("Exportar cuaderno") {
                ForEach(NotebookExporter.Format.allCases) { format in
                    Button { export(format) } label: {
                        Label(format.label, systemImage: format.symbol)
                        Text(format.hint)
                    }
                }
            }
        } label: {
            Image(systemName: "square.and.arrow.up")
        }
        .menuIndicator(.hidden)
        .accessibilityLabel("Exportar")
    }

    // MARK: - Hojas y anexos

    private var sectionStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    chip(.guide, selected: section == .guide, highlight: true) {
                        Label("Guía de estudio", systemImage: "list.star")
                        countBadge(store.studyMarks.count, selected: section == .guide)
                    }
                    chip(.subjects, selected: section == .subjects, highlight: true) {
                        Label("Materias", systemImage: "square.stack.3d.up")
                    }
                    chip(.overview, selected: section == .overview) {
                        Label("Hojas", systemImage: "square.grid.2x2")
                    }
                    chip(.notebookLM, selected: section == .notebookLM) {
                        Label("NotebookLM", systemImage: "sparkles.rectangle.stack")
                    }
                    Divider().frame(height: 22).padding(.horizontal, 4)
                    ForEach(Array(store.pages.enumerated()), id: \.element.id) { index, page in
                        pageChip(page, number: index + 1)
                            .id(NotebookSection.page(page.id))
                    }
                    Divider().frame(height: 22).padding(.horizontal, 4)
                    Text("ANEXOS")
                        .font(.caption2.weight(.bold))
                        .kerning(0.8)
                        .foregroundStyle(.secondary)
                    ForEach(AnnexKind.allCases) { kind in
                        annexChip(kind)
                            .id(NotebookSection.annex(kind))
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .onChange(of: section) { _, newValue in
                if let newValue { withAnimation { proxy.scrollTo(newValue, anchor: .center) } }
            }
        }
    }

    private func chip<L: View>(_ target: NotebookSection, selected: Bool, highlight: Bool = false,
                               @ViewBuilder label: () -> L) -> some View {
        Button { section = target } label: {
            HStack(spacing: 5) { label() }
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(selected ? Color.accentColor
                                           : (highlight ? Color.accentColor.opacity(0.14) : Color(.tertiarySystemFill))))
                .foregroundStyle(selected ? Color.white : (highlight ? Color.accentColor : Color.primary))
        }
        .buttonStyle(.plain)
        .id(target)
    }

    @ViewBuilder
    private func countBadge(_ count: Int, selected: Bool) -> some View {
        if count > 0 {
            Text("\(count)")
                .font(.caption2.weight(.bold).monospacedDigit())
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Capsule().fill(selected ? Color.white.opacity(0.3) : Color(.systemGray4)))
        }
    }

    private func pageChip(_ page: NotebookPage, number: Int) -> some View {
        let selected = section == .page(page.id)
        return Button { section = .page(page.id) } label: {
            HStack(spacing: 5) {
                Image(systemName: page.paper.symbol).font(.caption2)
                Text("\(number) · \(page.title)").lineLimit(1)
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(selected ? Color.accentColor : Color(.tertiarySystemFill)))
            .foregroundStyle(selected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
        .contextMenu { PageMenu(page: page, store: store, onRename: startRename, onOpen: { section = .page($0) }) }
    }

    private func annexChip(_ kind: AnnexKind) -> some View {
        let selected = section == .annex(kind)
        let count = AnnexView.count(kind, store: store)
        let color = settings.settings.presets.first { $0.action == kind.action }?.color
        return Button { section = .annex(kind) } label: {
            HStack(spacing: 5) {
                if let color {
                    Circle().fill(Color(color)).frame(width: 8, height: 8)
                } else {
                    Image(systemName: kind.symbol).font(.caption2)
                }
                Text("\(kind.letter) · \(kind.shortTitle)")
                countBadge(count, selected: selected)
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(selected ? Color.accentColor : Color(.tertiarySystemFill)))
            .foregroundStyle(selected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Contenido

    @ViewBuilder
    private var content: some View {
        switch section {
        case .guide?:
            StudyGuideView(store: store, standalone: standalone, onGo: goToBookPage, onReveal: revealMark)
        case .subjects?:
            SubjectsView(store: store, onGo: goToBookPage, onReveal: revealMark)
        case .overview?:
            PagesOverview(store: store, onOpen: { section = .page($0) }, onRename: startRename)
        case .page(let id)?:
            PageCanvas(pageID: id, store: store, controller: canvas, moveMode: moveImages, locked: sheetLocked) { goToBookPage($0) }
                .clipped()
                .padding(12)
                .clipped()
                .overlay(alignment: .bottom) {
                    if moveImages {
                        Text("Arrastra o pellizca las imágenes · mantén pulsada una para quitarla")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(.thinMaterial, in: Capsule())
                            .padding(.bottom, 20)
                    }
                }
        case .annex(let kind)?:
            AnnexView(kind: kind, store: store, presets: settings.settings.presets,
                      onGo: goToBookPage, onInsert: insertFigure, onReveal: revealMark,
                      currentPage: pdf == nil ? nil : editor.currentPageIndex, source: source)
        case .notebookLM?:
            NotebookLMView(store: store, pdfURLs: sourceURLs)
        case nil:
            Color.clear
        }
    }

    // MARK: - Acciones

    private func addTemplatePage(_ file: String) {
        var after: UUID?
        if case .page(let id) = section { after = id }
        if let id = store.addPage(template: file, after: after) { section = .page(id) }
    }

    private func startRename(_ page: NotebookPage) {
        renameText = page.title
        renamingID = page.id
    }

    private func selectInitialSection() {
        if let requested = store.requestedSection {
            store.requestedSection = nil
            section = requested
            return
        }
        guard section == nil else { return }
        if let id = store.currentPageID, store.page(id) != nil {
            section = .page(id)
        } else if standalone {
            section = .guide
        } else if let first = store.pages.first {
            section = .page(first.id)
        }
    }

    private func validateSection() {
        if case .page(let id) = section, store.page(id) == nil {
            section = store.pages.first.map { .page($0.id) }
        }
        if section == nil { selectInitialSection() }
    }

    private func goToBookPage(_ index: Int) {
        guard let pdf, let page = pdf.page(at: index) else {
            editor.showToast("Abre el libro para ir a la p. \(index + 1)")
            return
        }
        if fullScreen { withAnimation { fullScreen = false } }
        editor.go(to: page)
    }

    /// Lleva al libro y deja la marca iluminada (dudas, ideas, preguntas…).
    private func revealMark(_ mark: StudyMark) {
        if !mark.source.isEmpty, mark.source != source {
            editor.showToast("Esta marca es de «\(mark.source)», p. \(mark.pageIndex + 1). Ábrelo desde su carpeta.")
            return
        }
        guard let pdf, pdf.page(at: mark.pageIndex) != nil else {
            editor.showToast("Abre el libro para ir a la p. \(mark.pageIndex + 1)")
            return
        }
        let wasFull = fullScreen
        if wasFull { withAnimation { fullScreen = false } }
        // Espera a que el cuaderno deje sitio al libro antes de iluminar.
        DispatchQueue.main.asyncAfter(deadline: .now() + (wasFull ? 0.4 : 0.05)) {
            editor.reveal(pageIndex: mark.pageIndex, text: mark.text, y: mark.y)
        }
    }

    private func insertFigure(_ figure: NotebookFigure) {
        guard let pageID = store.currentPageID ?? store.pages.first?.id else { return }
        store.insert(figure, into: pageID)
        section = .page(pageID)
        editor.showToast("Figura insertada en la hoja")
    }

    private func export(_ format: NotebookExporter.Format) {
        store.saveNow()
        exporting = true
        DispatchQueue.main.async {
            defer { exporting = false }
            do {
                exportFiles = ExportFiles(urls: try NotebookExporter.export(store: store, format: format))
            } catch {
                editor.showToast("No se pudo exportar el cuaderno")
            }
        }
    }
}

/// Menú de una hoja (renombrar, plantilla, color, duplicar, mover, eliminar).
struct PageMenu: View {
    let page: NotebookPage
    @ObservedObject var store: NotebookStore
    var onRename: (NotebookPage) -> Void
    var onOpen: (UUID) -> Void

    var body: some View {
        Button { onRename(page) } label: { Label("Renombrar", systemImage: "pencil") }
        Menu {
            ForEach(PaperStyle.allCases) { paper in
                Button { store.setPaper(page.id, paper) } label: {
                    Label(paper.label, systemImage: page.template == nil && paper == page.paper ? "checkmark" : paper.symbol)
                }
            }
            Section("Mis hojas") {
                ForEach(PaperTemplates.list()) { t in
                    Button { store.setTemplate(page.id, t.file) } label: {
                        Label(t.name, systemImage: page.template == t.file ? "checkmark" : "doc.richtext")
                    }
                }
            }
        } label: { Label("Plantilla", systemImage: "doc.richtext") }
        Menu {
            ForEach(PaperTint.allCases) { tint in
                Button { store.setTint(page.id, tint) } label: {
                    Label(tint.label, systemImage: tint == page.tint ? "checkmark" : "circle.fill")
                }
            }
        } label: { Label("Color del papel", systemImage: "paintpalette") }
        Button {
            if let id = store.duplicatePage(page.id) { onOpen(id) }
        } label: { Label("Duplicar", systemImage: "plus.square.on.square") }
        Button { store.movePage(page.id, by: -1) } label: { Label("Mover antes", systemImage: "arrow.left") }
        Button { store.movePage(page.id, by: 1) } label: { Label("Mover después", systemImage: "arrow.right") }
        if store.pages.count > 1 {
            Divider()
            Button(role: .destructive) { store.deletePage(page.id) } label: {
                Label("Eliminar hoja", systemImage: "trash")
            }
        }
    }
}

/// Todas las hojas en miniatura, como la vista de páginas de GoodNotes.
struct PagesOverview: View {
    @ObservedObject var store: NotebookStore
    var onOpen: (UUID) -> Void
    var onRename: (NotebookPage) -> Void

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 200), spacing: 22)], spacing: 26) {
                ForEach(Array(store.pages.enumerated()), id: \.element.id) { index, page in
                    Button { onOpen(page.id) } label: {
                        VStack(spacing: 8) {
                            PageThumbnail(page: page, store: store, revision: store.revision)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .shadow(color: .black.opacity(0.18), radius: 5, y: 2)
                            Text("\(index + 1) · \(page.title)")
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                            Text(page.paper.label)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu { PageMenu(page: page, store: store, onRename: onRename, onOpen: onOpen) }
                }
                Menu {
                    ForEach(PaperStyle.allCases) { paper in
                        Button {
                            if let id = store.addPage(paper) { onOpen(id) }
                        } label: { Label(paper.label, systemImage: paper.symbol) }
                    }
                } label: {
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(Color.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                        .aspectRatio(Notebook.pageSize.width / Notebook.pageSize.height, contentMode: .fit)
                        .overlay(Label("Nueva hoja", systemImage: "plus").font(.callout.weight(.semibold)))
                }
            }
            .padding(24)
            if !store.trash.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Papelera · se guardan \(TrashedPage.days) días", systemImage: "trash")
                        .font(.headline)
                    ForEach(store.trash) { t in
                        HStack {
                            Image(systemName: t.page.paper.symbol).foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(t.page.title).lineLimit(1)
                                Text("Borrada el \(t.deleted.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Recuperar") {
                                if let id = store.restorePage(t.id) { onOpen(id) }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
                .padding(16)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
        }
    }
}

/// Miniatura de una hoja (papel, imágenes y tinta).
struct PageThumbnail: View {
    let page: NotebookPage
    let store: NotebookStore?
    var revision: Int = 0
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fit)
            } else {
                Rectangle().fill(Color(page.tint.color))
                    .aspectRatio(Notebook.pageSize.width / Notebook.pageSize.height, contentMode: .fit)
            }
        }
        .task(id: "\(page.id)-\(revision)-\(page.drawing.count)-\(page.paper.rawValue)-\(page.tint.rawValue)") {
            image = NotebookExporter.render(page, store: store, scale: 0.3)
        }
    }
}

/// Hoja de compartir del sistema (AirDrop, Archivos, imprimir…).
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
