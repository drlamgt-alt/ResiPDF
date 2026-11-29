import SwiftUI
import PDFKit
import UniformTypeIdentifiers

struct EditorView: View {
    @ObservedObject var document: PDFFileDocument
    @EnvironmentObject private var store: SettingsStore
    @Environment(\.undoManager) private var undoManager
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var editor = EditorState()

    @State private var showSettings = false
    @State private var showLibrary = false
    @State private var showLegend = false
    @State private var showSearch = false
    @State private var showSidebar = false
    @State private var sidebarTab: SidebarTab = .outline
    @State private var masksRevealed = false
    @State private var dockSize: CGSize = .zero
    @State private var showGoToPage = false
    @State private var goToPageText = ""
    @State private var showOnboarding = false
    @State private var showMethod = false
    @State private var demoCards = false
    // OCR de libros escaneados
    @State private var showOCR = false
    @State private var scannedBook = false
    @State private var ocrBook: OpenedBook?
    // Panel de etiquetas
    @State private var tagBarSize: CGSize = .zero
    @State private var tagTouches = 0
    // Paquete de estudio (.resipdf)
    @State private var packageFile: ExportFiles?
    @State private var importingPackage = false

    // Cuaderno del libro
    @StateObject private var notebook: NotebookStore
    @State private var showNotebook = false
    @State private var notebookFull = false
    @State private var showNotebookPrompt = false
    // Capítulo nuevo (herramienta «Capítulo»)
    @State private var pendingChapter: (page: Int, y: Double)?
    @State private var chapterTitle = ""
    @State private var promptIsAutomatic = false

    private let bookName: String
    private let fileURL: URL?
    /// Carpeta de estudio del PDF (varios PDF del mismo tema con un solo cuaderno).
    private let studyFolder: StudyFolders.Folder?

    init(document: PDFFileDocument, bookName: String, fileURL: URL? = nil) {
        _document = ObservedObject(wrappedValue: document)
        let folder = StudyFolders.folder(containing: fileURL)
        studyFolder = folder
        _notebook = StateObject(wrappedValue: NotebookStore(bookName: folder?.notebookName ?? bookName, pdfURL: fileURL))
        self.bookName = bookName
        self.fileURL = fileURL
    }

    var body: some View {
        HStack(spacing: 0) {
            if showSidebar && !(showNotebook && notebookFull) {
                SidebarView(pdf: document.pdf, editor: editor, store: store, initialTab: sidebarTab)
                    .frame(width: 320)
                    .transition(.move(edge: .leading))
                Divider()
            }
            if !(showNotebook && notebookFull) {
                ZStack {
                    canvas
                    DockView(editor: editor, undoManager: undoManager) { dockSize = $0 }
                }
            }
            if showNotebook {
                Divider()
                notebookPanel
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: showNotebook)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: notebookFull)
        .alert("¿Crear un cuaderno para este libro?", isPresented: $showNotebookPrompt) {
            Button("Crear cuaderno") {
                notebook.create()
                showNotebook = true
            }
            if promptIsAutomatic {
                Button("No volver a preguntar") { notebook.promptDeclined = true }
            }
            Button("Ahora no", role: .cancel) {}
        } message: {
            Text("Hojas para escribir con el Pencil (plantilla Cornell) y anexos que se llenan solos con tus preguntas de examen, lo que hay que memorizar, figuras recortadas y dudas.")
        }
        .overlay(alignment: .top) { toastView }
        .overlay(alignment: .top) { scannedBanner }
        .animation(.spring(response: 0.35), value: scannedBook)
        .animation(.easeOut(duration: 0.2), value: editor.toast)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: showSidebar)
        .toolbar { toolbarContent }
        .preferredColorScheme(store.settings.appearance.scheme)
        .tint(Theme.accent)
        .sheet(isPresented: $showLegend) {
            ColorLegendView().environmentObject(store)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView().environmentObject(store)
        }
        .sheet(isPresented: $showOnboarding) {
            OnboardingView().environmentObject(store)
        }
        .sheet(isPresented: $showMethod) { StudyMethodView() }
        .fullScreenCover(isPresented: $demoCards) {
            FlashcardsView(mode: .review, stores: [notebook], startRevealed: true)
        }
        .fullScreenCover(isPresented: $showLibrary) {
            NavigationStack {
                NotebookLibraryView(currentBook: bookName, onReturnToCurrent: { showLibrary = false })
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Listo") { showLibrary = false }
                        }
                    }
            }
            .environmentObject(store)
        }
        .sheet(isPresented: $showSearch) {
            SearchView(pdf: document.pdf,
                       onSelect: { editor.go(to: $0) },
                       onPage: { editor.go(to: $0) })
        }
        .sheet(item: $editor.noteRequest) { request in
            NoteEditorSheet(request: request)
        }
        .alert("Nuevo capítulo", isPresented: Binding(get: { pendingChapter != nil },
                                                      set: { if !$0 { pendingChapter = nil } })) {
            TextField("Nombre del capítulo", text: $chapterTitle)
            Button("Guardar") {
                if let c = pendingChapter {
                    if notebook.notebook == nil, !notebook.exists { notebook.create() }
                    notebook.addChapter(title: chapterTitle, source: studyFolder == nil ? "" : bookName,
                                        pageIndex: c.page, y: c.y)
                    notebook.saveNow()
                    // Vuelve a acomodar las marcas por capítulo.
                    editor.annotationsVersion += 1
                    editor.showToast("Capítulo «\(chapterTitle.isEmpty ? "p. \(c.page + 1)" : chapterTitle)» desde la p. \(c.page + 1)")
                }
                pendingChapter = nil
            }
            Button("Cancelar", role: .cancel) { pendingChapter = nil }
        } message: {
            Text("Desde aquí hasta el siguiente capítulo, tus marcas se agrupan con este nombre en la guía, las materias y las tarjetas.")
        }
        .alert("Ir a la página", isPresented: $showGoToPage) {
            TextField("Número de página", text: $goToPageText)
                .keyboardType(.numberPad)
            Button("Ir") {
                if let n = Int(goToPageText), let page = document.pdf.page(at: n - 1) { editor.go(to: page) }
                goToPageText = ""
            }
            Button("Cancelar", role: .cancel) { goToPageText = "" }
        } message: {
            Text("El libro tiene \(document.pdf.pageCount) páginas.")
        }
        .task(id: "\(editor.tagRequest?.id.uuidString ?? "-")#\(tagTouches)") {
            // La barra de etiquetas se cierra sola si no se usa (cada toque reinicia la cuenta).
            guard let id = editor.tagRequest?.id else { return }
            // En el modo de capturas se deja visible para poder fotografiarla.
            if ProcessInfo.processInfo.arguments.contains("-demoTags") { return }
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if editor.tagRequest?.id == id { withAnimation { editor.tagRequest = nil } }
        }
        .onAppear {
            // Al abrir un PDF ya queda listo el primer color: Pencil marca, dedo navega.
            if editor.tool == .navigate { editor.selectFirstPreset(store: store) }
            editor.onFigure = { image, pageIndex in saveFigure(image, pageIndex: pageIndex) }
            editor.onChapter = { page, y, title in
                chapterTitle = title
                pendingChapter = (page, y)
            }
            editor.onResearch = { text, engine, page, contextText in
                if notebook.notebook == nil, !notebook.exists { notebook.create() }
                notebook.addResearch(term: text, answer: "", engine: engine.rawValue, pageIndex: page,
                                     source: studyFolder == nil ? "" : bookName)
                notebook.saveNow()
                engine.open(term: text, context: contextText)
                editor.showToast(engine == .gemini
                                 ? "Pregunta copiada: pégala en Gemini. La respuesta va en el anexo F · Investigaciones"
                                 : "Guardado en el anexo F · Investigaciones (p. \(page + 1))")
            }
            // Abierto desde Archivos: si hay versiones en conflicto (marcas sin conexión en otro
            // dispositivo), se suman sus marcas y el documento queda pendiente de guardar.
            if let url = fileURL, !ProcessInfo.processInfo.arguments.contains("-demo") {
                let merged = PDFMarksMerge.mergeConflicts(into: document.pdf, url: url)
                if merged.added > 0 {
                    undoManager?.registerUndo(withTarget: document) { _ in }
                    undoManager?.setActionName("Unir marcas de otro dispositivo")
                    editor.annotationsVersion += 1
                    editor.showToast("Se unieron \(merged.added) marcas hechas en otro dispositivo")
                }
                for v in merged.versions { v.isResolved = true }
            }
            if !ProcessInfo.processInfo.arguments.contains("-demo") {
                // Seguir donde te quedaste y registrar el libro en «Seguir leyendo».
                let last = BookShelf.shared.record(bookName)?.lastPage ?? 0
                BookShelf.shared.recordOpen(name: bookName, url: fileURL, pdf: document.pdf)
                if last > 0, let page = document.pdf.page(at: last) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        editor.go(to: page)
                        editor.showToast("Seguimos en la p. \(last + 1)")
                    }
                }
            }
            if !ProcessInfo.processInfo.arguments.contains("-demo"),
               !UserDefaults.standard.bool(forKey: OnboardingView.seenKey) {
                showOnboarding = true
            } else {
                offerNotebookIfNeeded()
            }
            openDemoScreenIfRequested()
        }
        .onDisappear { notebook.saveNow() }
        .onChange(of: editor.currentPageIndex) { _, page in
            BookShelf.shared.updatePage(bookName, page)
        }
        .onChange(of: editor.revealRequest) { _, request in
            guard let request, let view = editor.pdfView else { return }
            MarkLocator.reveal(request, in: view)
        }
        .sheet(item: $packageFile) { files in
            ShareSheet(items: files.urls)
        }
        .fileImporter(isPresented: $importingPackage, allowedContentTypes: [.item]) { result in
            if case .success(let url) = result { importPackage(url) }
        }
        .sheet(isPresented: $showOCR) {
            OCRSheet(pdf: document.pdf, bookName: bookName) { url in
                showOCR = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { openOCRCopy(url) }
            }
        }
        .fullScreenCover(item: $ocrBook) { book in
            BookEditorCover(book: book) { ocrBook = nil }
                .environmentObject(store)
        }
        .task {
            // Libro escaneado (sin texto): se ofrece crear una copia con texto reconocido.
            guard !ProcessInfo.processInfo.arguments.contains("-demo"),
                  OCRMaker.looksScanned(document.pdf), !bookName.hasSuffix(OCRMaker.suffix) else { return }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            scannedBook = true
        }
        .onChange(of: store.settings.activeProfileID) { _, _ in
            editor.selectFirstPreset(store: store)
        }
    }

    // MARK: - Cuaderno

    private var notebookPanel: some View {
        NotebookView(store: notebook, editor: editor, settings: store, pdf: document.pdf,
                     fullScreen: $notebookFull,
                     source: studyFolder == nil ? "" : bookName,
                     sourceURLs: studyFolder.map { StudyFolders.pdfs(in: $0) } ?? (fileURL.map { [$0] } ?? [])) {
            notebook.saveNow()
            showNotebook = false
            notebookFull = false
        }
        .containerRelativeFrame(.horizontal) { width, _ in
            notebookFull ? width : max(360, width * 0.46)
        }
        .transition(.move(edge: .trailing))
    }

    private func toggleNotebook() {
        if notebook.exists {
            showNotebook.toggle()
        } else {
            promptIsAutomatic = false
            showNotebookPrompt = true
        }
    }

    /// Al abrir un libro sin cuaderno, ofrece crearlo (salvo que se haya dicho «No volver a preguntar»).
    private func offerNotebookIfNeeded() {
        guard !ProcessInfo.processInfo.arguments.contains("-demo"),
              !notebook.exists, !notebook.promptDeclined else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            // Si el cuaderno llegó de iCloud mientras tanto, no se pregunta.
            guard !notebook.exists, !notebook.isLoading else { return }
            promptIsAutomatic = true
            showNotebookPrompt = true
        }
    }

    private func saveFigure(_ image: UIImage, pageIndex: Int) {
        guard let figure = notebook.addFigure(image, sourcePage: pageIndex) else {
            editor.showToast("No se pudo guardar la figura")
            return
        }
        if showNotebook, let pageID = notebook.currentPageID {
            notebook.insert(figure, into: pageID)
            editor.showToast("Figura insertada en el cuaderno")
        } else {
            editor.showToast("Figura guardada en el cuaderno · Anexo C")
        }
    }

    // MARK: - Lienzo

    /// Espacio que el PDF deja libre para que el dock no tape el texto.
    private var dockInset: CGFloat {
        let edge = store.settings.dockEdge
        let thickness = edge.isVertical ? dockSize.width : dockSize.height
        guard thickness > 0 else { return 0 }
        // En horizontal, el nombre del color activo flota sobre el dock: se reserva su altura.
        let labelSpace: CGFloat = edge.isVertical ? 0 : 30
        return thickness + DockView.margin * 2 + labelSpace
    }

    /// Tono real de la página: «Automático» = noche cuando el iPad está en modo oscuro.
    private var effectiveTone: PageTone {
        let tone = store.settings.pageTone
        if tone == .auto { return colorScheme == .dark ? .night : .day }
        return tone
    }

    private var canvas: some View {
        PDFCanvasView(document: document.pdf, editor: editor, store: store, undoManager: undoManager)
            .modifier(PageToneModifier(tone: effectiveTone))
            .overlay { canvasOverlays }
            .overlay(alignment: .topTrailing) { pageChip }
            .padding(store.settings.dockEdge.edgeSet, dockInset)
            .animation(.spring(response: 0.3), value: dockInset)
    }

    /// Capas sobre el PDF (mismas coordenadas que la vista PDF).
    private var canvasOverlays: some View {
        ZStack {
            if let request = editor.tagRequest {
                GeometryReader { geo in
                    TagBar(request: request, tags: store.settings.tags,
                           onInteract: { tagTouches += 1 }) {
                        withAnimation { editor.tagRequest = nil }
                    }
                    .background(GeometryReader { g in
                        Color.clear.onAppear { tagBarSize = g.size }
                            .onChange(of: g.size) { _, s in tagBarSize = s }
                    })
                    .position(tagBarPosition(request, in: geo.size))
                }
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
                .id(request.id)
            }
            if let point = editor.quickPalettePoint {
                QuickRing(center: point, editor: editor)
            }
            if editor.handPaletteVisible {
                HandPalette(editor: editor,
                            edgeInset: store.settings.dockEdge == store.settings.writingHand.freeEdge
                                ? dockSize.width + DockView.margin : 0)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: editor.handPaletteVisible)
        .animation(.spring(response: 0.25), value: editor.tagRequest?.id)
        .animation(.spring(response: 0.25), value: editor.quickPalettePoint)
    }

    private var pageChip: some View {
        Button {
            showGoToPage = true
        } label: {
            Text("\(editor.currentPageIndex + 1) / \(document.pdf.pageCount)")
                .font(.footnote.monospacedDigit().weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.thinMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
        .padding(12)
        .accessibilityLabel("Página \(editor.currentPageIndex + 1) de \(document.pdf.pageCount). Ir a otra página")
    }

    /// El panel de etiquetas va ENCIMA de lo marcado, con aire, para ver qué acabas de marcar.
    /// Si no cabe arriba, va debajo; nunca encima del texto marcado.
    private func tagBarPosition(_ request: TagRequest, in area: CGSize) -> CGPoint {
        let size = tagBarSize == .zero ? CGSize(width: 520, height: 150) : tagBarSize
        let gap: CGFloat = 28
        let anchor = request.anchor.isNull
            ? CGRect(origin: request.point, size: .zero).insetBy(dx: 0, dy: -12)
            : request.anchor
        let x = min(max(anchor.midX, size.width / 2 + 8), max(area.width - size.width / 2 - 8, size.width / 2 + 8))
        let above = anchor.minY - gap - size.height / 2
        if above - size.height / 2 > 8 { return CGPoint(x: x, y: above) }
        let below = anchor.maxY + gap + size.height / 2
        return CGPoint(x: x, y: min(below, area.height - size.height / 2 - 8))
    }

    /// Aviso para libros escaneados: crear una copia con texto para poder subrayar y buscar.
    @ViewBuilder
    private var scannedBanner: some View {
        if scannedBook {
            HStack(spacing: 10) {
                Image(systemName: "text.viewfinder").font(.title3).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Este libro es escaneado").font(.subheadline.weight(.semibold))
                    Text("Crea una copia con el texto reconocido para subrayar y buscar. El original no se toca.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button("Crear copia") { scannedBook = false; showOCR = true }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                Button { withAnimation { scannedBook = false } } label: {
                    Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cerrar aviso")
            }
            .padding(12)
            .frame(maxWidth: 560)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
            .padding(.top, 52)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    // MARK: - Paquete de estudio

    private func exportPackage() {
        do {
            let url = try StudyPackageIO.export(pdf: document.pdf, bookName: bookName, bank: notebook.bank)
            packageFile = ExportFiles(urls: [url])
        } catch {
            editor.showToast("No se pudo crear el paquete")
        }
    }

    private func importPackage(_ url: URL) {
        do {
            let package = try StudyPackageIO.read(url)
            let added = StudyPackageIO.apply(package, to: document.pdf)
            if notebook.exists { notebook.importBank(package.bank) }
            if added > 0 {
                undoManager?.registerUndo(withTarget: document) { _ in }
                undoManager?.setActionName("Sumar paquete")
                editor.annotationsVersion += 1
            }
            var message = "Se sumaron \(added) marcas de \(package.author)"
            if !package.bank.isEmpty { message += " y \(package.bank.count) preguntas" }
            if package.pageCount != document.pdf.pageCount {
                message += ". Ojo: su PDF tiene \(package.pageCount) págs. y el tuyo \(document.pdf.pageCount)"
            }
            editor.showToast(message)
        } catch {
            editor.showToast(error.localizedDescription)
        }
    }

    private func openOCRCopy(_ url: URL) {
        notebook.saveNow()
        switch BookOpener.open(url) {
        case .success(let book): ocrBook = book
        case .failure(let error): editor.showToast(error.message)
        }
    }

    @ViewBuilder
    private var toastView: some View {
        if let text = editor.toast {
            Text(text)
                .font(.callout.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.thinMaterial, in: Capsule())
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
        }
    }

    // MARK: - Barra superior

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                showSidebar.toggle()
            } label: {
                Label("Barra lateral", systemImage: "sidebar.left")
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { showSearch = true } label: {
                Label("Buscar o ir a página", systemImage: "magnifyingglass")
            }
            .keyboardShortcut("f", modifiers: .command)

            Button { toggleNotebook() } label: {
                Label("Cuaderno", systemImage: showNotebook ? "book.pages.fill" : "book.pages")
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])

            Button { notebook.saveNow(); showLibrary = true } label: {
                Label("Cuadernos", systemImage: "books.vertical")
            }

            Button { editor.toggleFavorite?() } label: {
                Label("Página favorita", systemImage: editor.currentPageIsFavorite ? "star.fill" : "star")
            }

            patternMenu

            Menu {
                Button {
                    masksRevealed.toggle()
                    editor.setAllMasks(revealed: masksRevealed)
                } label: {
                    Label(masksRevealed ? "Cubrir tapas" : "Destapar tapas",
                          systemImage: masksRevealed ? "eye.slash" : "eye")
                }
                Picker("Lectura", selection: $store.settings.readingMode) {
                    ForEach(ReadingMode.allCases) { Text($0.label).tag($0) }
                }
                Picker(selection: $store.settings.pageTone) {
                    ForEach(PageTone.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
                } label: {
                    Label("Color de la página", systemImage: "moon.stars")
                }
                .pickerStyle(.menu)
                Button {
                    sidebarTab = .marks
                    showSidebar = true
                } label: {
                    Label("Ver y exportar marcas", systemImage: "list.bullet.rectangle")
                }
                Button { showOCR = true } label: {
                    Label("Reconocer texto (OCR) en una copia…", systemImage: "text.viewfinder")
                }
                Section("Estudiar en grupo") {
                    Button { exportPackage() } label: {
                        Label("Compartir mis marcas (paquete)", systemImage: "square.and.arrow.up.on.square")
                    }
                    Button { importingPackage = true } label: {
                        Label("Sumar el paquete de un compañero…", systemImage: "square.and.arrow.down.on.square")
                    }
                }
                Button { showLibrary = true } label: {
                    Label("Mis cuadernos", systemImage: "books.vertical")
                }
                if UIDevice.current.userInterfaceIdiom == .pad {
                    Button {
                        // Abre otra ventana de Bisturí: con Split View o Stage Manager quedan dos libros lado a lado.
                        UIApplication.shared.requestSceneSessionActivation(nil, userActivity: nil,
                                                                           options: nil, errorHandler: nil)
                    } label: {
                        Label("Abrir otro libro al lado", systemImage: "rectangle.split.2x1")
                    }
                }
                Divider()
                Button { showSettings = true } label: {
                    Label("Preferencias", systemImage: "gearshape")
                }
            } label: {
                Label("Más", systemImage: "ellipsis.circle")
            }
        }
    }

    /// Cambio rápido de patrón de colores según el libro que estés leyendo.
    private var patternMenu: some View {
        Menu {
            Picker("Patrón de colores", selection: Binding(
                get: { store.settings.activeProfile.id },
                set: { store.settings.activeProfileID = $0 }
            )) {
                ForEach(store.settings.profiles) { profile in
                    Text(profile.name).tag(profile.id)
                }
            }
            Divider()
            Button { showLegend = true } label: {
                Label("Qué significa cada color", systemImage: "info.circle")
            }
        } label: {
            Label(store.settings.activeProfile.name, systemImage: "paintpalette")
        }
    }

    // MARK: - Capturas automáticas (modo `-demo`)

    private func openDemoScreenIfRequested() {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-demo") else { return }
        // Las capturas empiezan siempre en modo día (salvo la de noche).
        let night = args.contains("-demoNight")
        store.settings.pageTone = night ? .night : .day
        store.settings.appearance = night ? .dark : .system
        // El dock vuelve abajo en cada captura, salvo las que lo muestran de lado.
        store.settings.dockEdge = args.contains("-demoDockLeft") ? .left : .bottom
        store.settings.dockOffset = 0.5
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            if args.contains("-demoLegend") { showLegend = true }
            if args.contains("-demoOnboarding") { showOnboarding = true }
            if args.contains("-demoMethod") { showMethod = true }
            if args.contains("-demoHand") {
                store.settings.dockEdge = .right
                store.settings.dockOffset = 0.5
                editor.handPaletteVisible = true
            }
            if args.contains("-demoCards") {
                DemoNotebook.populate(notebook, pdf: document.pdf, settings: store)
                demoCards = true
            }
            if args.contains("-demoSettings") { showSettings = true }
            if args.contains("-demoLibrary") {
                DemoNotebook.populate(notebook, pdf: document.pdf, settings: store)
                DemoNotebook.populateLibrary()
                BookShelf.shared.populateDemo(main: document.pdf)
                showLibrary = true
            }
            if args.contains("-demoMarks") { sidebarTab = .marks; showSidebar = true }
            if args.contains("-demoSidebar") { sidebarTab = .outline; showSidebar = true }
            if args.contains("-demoRing") {
                let bounds = editor.pdfView?.bounds ?? CGRect(x: 0, y: 0, width: 800, height: 1000)
                let point = CGPoint(x: bounds.midX + 120, y: bounds.midY - 80)
                editor.quickPalettePoint = point
                // Como si el dedo se deslizara hacia el segundo color.
                let n = store.settings.presets.count
                let c = QuickRing.clampedCenter(point, in: bounds.size, count: n)
                editor.ringPointer = QuickRing.position(index: min(1, max(n - 1, 0)), count: n, around: c)
            }
            if args.contains("-demoNotebook") || args.contains("-demoAnnex") || args.contains("-demoGuide")
                || args.contains("-demoPages") || args.contains("-demoSubjects") {
                if args.contains("-demoSubjects") { notebook.requestedSection = .subjects; notebookFull = true }
                DemoNotebook.populate(notebook, pdf: document.pdf, settings: store)
                if args.contains("-demoAnnex") { notebook.requestedSection = .annex(.questions) }
                if night, let first = notebook.pages.first { notebook.setTint(first.id, .night) }
                if args.contains("-demoGuide") { notebook.requestedSection = .guide; notebookFull = true }
                if args.contains("-demoPages") { notebook.requestedSection = .overview; notebookFull = true }
                showNotebook = true
            }
            if args.contains("-demoTags") {
                let bounds = editor.pdfView?.bounds ?? CGRect(x: 0, y: 0, width: 800, height: 1000)
                var request = TagRequest(groupID: "demo", point: CGPoint(x: bounds.midX, y: bounds.height * 0.42),
                                         tags: ["Dx"]) { _ in }
                request.presetID = store.settings.presets.first?.id
                request.recolor = { _ in }
                request.delete = {}
                editor.tagRequest = request
            }
        }
    }
}
