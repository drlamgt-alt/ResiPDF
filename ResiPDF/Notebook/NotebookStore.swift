import SwiftUI
import Combine

/// Guarda el cuaderno de un libro en «<carpeta de sincronización> › Cuadernos › <libro>»
/// (o «En mi iPad › ResiPDF › Cuadernos › <libro>» si no hay carpeta elegida).
/// - `cuaderno.json`: hojas, trazos e imágenes colocadas.
/// - `figuras/`: figuras recortadas del PDF (PNG).
///
/// Si otro iPad cambia el cuaderno, se recarga solo (al volver a la app y cada 15 s).
final class NotebookStore: ObservableObject {
    let bookName: String

    /// Cambia cuando cambia la estructura (hojas, imágenes, figuras).
    /// Los trazos del Pencil NO lo cambian, para no redibujar la vista en cada trazo.
    @Published private(set) var revision = 0
    /// true mientras se descarga el cuaderno de iCloud.
    @Published private(set) var isLoading = false
    /// Estado visible de la sincronización de este cuaderno.
    enum SyncState: Equatable { case idle, pending, saved(Date), merged(Date), failed }
    @Published private(set) var syncState: SyncState = .idle
    private(set) var notebook: Notebook?
    /// Sube cada vez que el cuaderno se lee del disco (p. ej. cambios de otro iPad):
    /// la hoja abierta vuelve a cargar sus trazos.
    private(set) var loadCount = 0
    /// Última hoja abierta (para insertar figuras en ella).
    var currentPageID: UUID?
    /// Sección que debe abrirse la próxima vez que se muestre el cuaderno.
    var requestedSection: NotebookSection?

    private var saveWork: DispatchWorkItem?
    private var hasUnsavedChanges = false
    /// Fecha del archivo la última vez que lo leímos o escribimos nosotros.
    private var knownFileDate: Date?
    private let imageCache = NSCache<NSString, UIImage>()
    private var pendingImages: Set<String> = []
    private var bag: Set<AnyCancellable> = []
    private let io = DispatchQueue(label: "ResiPDF.cuaderno.io", qos: .userInitiated)

    /// Carpeta «Cuadernos» del grupo, si el PDF está en una carpeta compartida de un grupo.
    private let groupRoot: URL?

    init(bookName: String, pdfURL: URL? = nil) {
        self.bookName = bookName
        groupRoot = StudyGroups.shared.group(containing: pdfURL).flatMap { StudyGroups.shared.notebooksRoot(of: $0) }
        load()
        let sync = SyncFolder.shared
        sync.willChangeRoot.sink { [weak self] in self?.saveNow() }.store(in: &bag)
        sync.$pulse.dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.checkForExternalChanges() }
            .store(in: &bag)
    }

    static func safeName(_ s: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let cleaned = s.components(separatedBy: bad).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Sin título" : String(cleaned.prefix(120))
    }

    /// Se calcula cada vez: si eliges otra carpeta de sincronización, el cuaderno la sigue.
    /// Si el libro es de un grupo (o su cuaderno ya está en una carpeta de grupo), se usa la del grupo.
    var folder: URL {
        let name = Self.safeName(bookName)
        if let groupRoot { return groupRoot.appendingPathComponent(name, isDirectory: true) }
        if let shared = StudyGroups.shared.existingNotebookFolder(named: name) { return shared }
        return SyncFolder.shared.notebooksRoot.appendingPathComponent(name, isDirectory: true)
    }

    /// true si este cuaderno se comparte con un grupo.
    /// Cuaderno de una carpeta de estudio (varios PDF).
    var isFolder: Bool { bookName.hasPrefix(StudyFolders.notebookPrefix) }
    var isShared: Bool { groupRoot != nil || StudyGroups.shared.existingNotebookFolder(named: Self.safeName(bookName)) != nil }
    private var fileURL: URL { folder.appendingPathComponent("cuaderno.json") }
    private var figuresFolder: URL { folder.appendingPathComponent("figuras", isDirectory: true) }

    var exists: Bool { notebook != nil }
    var pages: [NotebookPage] { notebook?.pages ?? [] }
    var figures: [NotebookFigure] { notebook?.figures ?? [] }

    // MARK: - Pregunta al abrir un libro

    private var declineKey: String { "ResiPDF.notebook.noPreguntar." + bookName }

    var promptDeclined: Bool {
        get { UserDefaults.standard.bool(forKey: declineKey) }
        set { UserDefaults.standard.set(newValue, forKey: declineKey) }
    }

    // MARK: - Carga

    /// Lee el cuaderno. Si ya está en el iPad, al instante; si iCloud aún lo está bajando, en segundo plano.
    func load() {
        let url = fileURL
        if CoordinatedFile.isLocal(url) {
            apply(CoordinatedFile.read(url), date: CoordinatedFile.modificationDate(url), from: url)
            return
        }
        isLoading = true
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        io.async { [weak self] in
            let data = CoordinatedFile.read(url)
            let date = CoordinatedFile.modificationDate(url)
            DispatchQueue.main.async {
                self?.isLoading = false
                self?.apply(data, date: date, from: url)
            }
        }
    }

    private func apply(_ data: Data?, date: Date?, from url: URL) {
        guard url == fileURL else { return }   // cambió la carpeta mientras se leía
        // Versiones en conflicto de iCloud (dos dispositivos guardaron sin conexión): se unen todas.
        let conflicts = ICloudConflicts.versions(of: url)
        var incoming = data.flatMap { try? JSONDecoder().decode(Notebook.self, from: $0) }
        for v in conflicts {
            guard let d = ICloudConflicts.data(of: v),
                  let other = try? JSONDecoder().decode(Notebook.self, from: d) else { continue }
            incoming = incoming.map { NotebookMerge.merge($0, other) } ?? other
        }
        guard var nb = incoming else {
            if notebook != nil {
                // La carpeta cambió y aquí no hay cuaderno: se guarda el actual en la nueva.
                saveNow()
            }
            return
        }
        // Lo de este dispositivo y lo que llegó se UNEN (nada se pisa ni se pierde).
        var needsWrite = !conflicts.isEmpty
        if let current = notebook {
            let merged = NotebookMerge.merge(current, nb)
            if Self.encoded(merged) != Self.encoded(nb) { needsWrite = true }
            nb = merged
        }
        notebook = nb
        knownFileDate = date
        hasUnsavedChanges = false
        if needsWrite {
            writeMerged(nb, conflicts: conflicts)
        }
        if needsWrite || loadCount > 0 { syncState = .merged(Date()) }
        imageCache.removeAllObjects()
        if let id = currentPageID, !nb.pages.contains(where: { $0.id == id }) { currentPageID = nil }
        loadCount += 1
        revision += 1
    }

    /// Si otro dispositivo guardó una versión nueva, la carga.
    func checkForExternalChanges() {
        let url = fileURL
        guard !isLoading else { return }
        let date = CoordinatedFile.modificationDate(url)
        if notebook == nil {
            if date != nil { load() }   // el cuaderno se creó en otro iPad
            return
        }
        guard let date else {
            saveNow()                   // carpeta nueva y vacía: se guarda aquí
            return
        }
        if let known = knownFileDate, date.timeIntervalSince(known) < 0.5,
           ICloudConflicts.versions(of: url).isEmpty { return }
        // Llegó una versión de otro dispositivo: se une con la de aquí (aunque haya cambios sin guardar).
        load()
    }

    private static func encoded(_ nb: Notebook) -> Data? {
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        return try? e.encode(nb)
    }

    /// Guarda la versión unida y marca resueltos los conflictos de iCloud.
    private func writeMerged(_ nb: Notebook, conflicts: [NSFileVersion]) {
        guard let data = try? JSONEncoder().encode(nb) else { return }
        do {
            try CoordinatedFile.write(data, to: fileURL)
            knownFileDate = CoordinatedFile.modificationDate(fileURL)
            hasUnsavedChanges = false
            ICloudConflicts.resolve(conflicts, at: fileURL)
        } catch {
            hasUnsavedChanges = true
            print("No se pudo guardar el cuaderno unido: \(error)")
        }
    }

    func create() {
        guard notebook == nil else { return }
        notebook = Notebook(bookTitle: bookName, pages: [NotebookPage(title: "Notas", paper: .cornell)])
        revision += 1
        saveNow()
    }

    /// Restaura una copia de seguridad (la versión actual también queda guardada como copia).
    func restore(_ data: Data) -> Bool {
        guard var nb = try? JSONDecoder().decode(Notebook.self, from: data) else { return false }
        if let current = notebook, let old = try? JSONEncoder().encode(current) {
            NotebookBackups.snapshot(bookName, data: old, force: true)
        }
        nb.modified = Date()
        notebook = nb
        loadCount += 1
        revision += 1
        saveNow()
        return true
    }

    /// Borra el cuaderno del disco (solo lo usa el modo de demostración).
    func resetForDemo() {
        try? FileManager.default.removeItem(at: folder)
        notebook = nil
        knownFileDate = nil
        revision += 1
    }

    // MARK: - Guardado

    private func mutate(structural: Bool = true, _ change: (inout Notebook) -> Void) {
        guard var nb = notebook else { return }
        let before = Dictionary(nb.pages.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        change(&nb)
        // Cada hoja que cambió suma un cambio de ESTE dispositivo (para unir sin perder nada).
        for i in nb.pages.indices where before[nb.pages[i].id] != nb.pages[i] {
            nb.pages[i].versions[DeviceID.current, default: 0] += 1
        }
        nb.modified = Date()
        notebook = nb
        hasUnsavedChanges = true
        if structural { revision += 1 }
        scheduleSave()
    }

    func scheduleSave() {
        saveWork?.cancel()
        if syncState != .pending { syncState = .pending }
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
    }

    func saveNow() {
        saveWork?.cancel()
        guard var nb = notebook else { return }
        // Si otro dispositivo guardó mientras tanto, primero se une con lo suyo.
        let url = fileURL
        let date = CoordinatedFile.modificationDate(url)
        let conflicts = ICloudConflicts.versions(of: url)
        if let date, knownFileDate == nil || date.timeIntervalSince(knownFileDate!) > 0.5 || !conflicts.isEmpty,
           CoordinatedFile.isLocal(url) {
            var remotes = conflicts.compactMap { ICloudConflicts.data(of: $0) }
            if let d = CoordinatedFile.read(url) { remotes.insert(d, at: 0) }
            for d in remotes {
                if let other = try? JSONDecoder().decode(Notebook.self, from: d) { nb = NotebookMerge.merge(nb, other) }
            }
            if Self.encoded(nb) != Self.encoded(notebook!) {
                notebook = nb
                loadCount += 1
                revision += 1
            }
            writeMerged(nb, conflicts: conflicts)
            NotebookBackups.snapshot(bookName, data: (try? JSONEncoder().encode(nb)) ?? Data())
            syncState = .merged(Date())
            return
        }
        do {
            let data = try JSONEncoder().encode(nb)
            NotebookBackups.snapshot(bookName, data: data)
            try CoordinatedFile.write(data, to: fileURL)
            knownFileDate = CoordinatedFile.modificationDate(fileURL)
            hasUnsavedChanges = false
            syncState = .saved(Date())
        } catch {
            syncState = .failed
            print("No se pudo guardar el cuaderno: \(error)")
        }
    }

    // MARK: - Hojas

    func page(_ id: UUID) -> NotebookPage? {
        notebook?.pages.first { $0.id == id }
    }

    @discardableResult
    func addPage(_ paper: PaperStyle, after id: UUID? = nil) -> UUID? {
        var newID: UUID?
        mutate { nb in
            let page = NotebookPage(title: "Hoja \(nb.pages.count + 1)", paper: paper)
            newID = page.id
            if let id, let i = nb.pages.firstIndex(where: { $0.id == id }) {
                nb.pages.insert(page, at: i + 1)
            } else {
                nb.pages.append(page)
            }
        }
        return newID
    }

    func deletePage(_ id: UUID) {
        mutate { nb in
            guard nb.pages.count > 1, let page = nb.pages.first(where: { $0.id == id }) else { return }
            nb.deletedPages[id.uuidString] = page.versions
            nb.pages.removeAll { $0.id == id }
            nb.trash.removeAll { $0.expired || $0.id == id }
            nb.trash.append(TrashedPage(page: page))
        }
    }

    var trash: [TrashedPage] { (notebook?.trash ?? []).filter { !$0.expired && !$0.restored }.sorted { $0.deleted > $1.deleted } }

    /// Recupera una hoja de la papelera (vuelve al final, como copia nueva).
    @discardableResult
    func restorePage(_ id: UUID) -> UUID? {
        var newID: UUID?
        mutate { nb in
            guard let i = nb.trash.firstIndex(where: { $0.id == id }) else { return }
            var page = nb.trash[i].page
            page.id = UUID()
            page.versions = [:]
            nb.pages.append(page)
            nb.trash[i].restored = true
            newID = page.id
        }
        return newID
    }

    func renamePage(_ id: UUID, to title: String) {
        mutate { nb in
            if let i = nb.pages.firstIndex(where: { $0.id == id }) { nb.pages[i].title = title }
        }
    }

    func setPaper(_ id: UUID, _ paper: PaperStyle) {
        mutate { nb in
            if let i = nb.pages.firstIndex(where: { $0.id == id }) {
                nb.pages[i].paper = paper
                nb.pages[i].template = nil
            }
        }
    }

    /// Pone (o quita, con nil) una hoja propia importada.
    func setTemplate(_ id: UUID, _ file: String?) {
        mutate { nb in
            if let i = nb.pages.firstIndex(where: { $0.id == id }) { nb.pages[i].template = file }
        }
    }

    /// Nueva hoja con una plantilla propia.
    @discardableResult
    func addPage(template file: String, after id: UUID? = nil) -> UUID? {
        guard let newID = addPage(.blank, after: id) else { return nil }
        setTemplate(newID, file)
        return newID
    }

    func setTint(_ id: UUID, _ tint: PaperTint) {
        mutate { nb in
            if let i = nb.pages.firstIndex(where: { $0.id == id }) { nb.pages[i].tint = tint }
        }
    }

    @discardableResult
    func duplicatePage(_ id: UUID) -> UUID? {
        var newID: UUID?
        mutate { nb in
            guard let i = nb.pages.firstIndex(where: { $0.id == id }) else { return }
            var copy = nb.pages[i]
            copy.id = UUID()
            copy.title += " (copia)"
            copy.images = copy.images.map { var img = $0; img.id = UUID(); return img }
            copy.created = Date()
            nb.pages.insert(copy, at: i + 1)
            newID = copy.id
        }
        return newID
    }

    /// Mueve una hoja una posición antes (-1) o después (+1).
    func movePage(_ id: UUID, by offset: Int) {
        mutate { nb in
            guard let i = nb.pages.firstIndex(where: { $0.id == id }) else { return }
            let j = i + offset
            guard nb.pages.indices.contains(j) else { return }
            nb.pages.swapAt(i, j)
        }
    }

    func setCover(_ hex: String) {
        mutate { $0.coverHex = hex }
    }

    /// Materia principal del libro (nil = la app la deduce de cada tema).
    var subjectID: String? { notebook?.subject }

    func setSubject(_ id: String?) {
        mutate { $0.subject = id }
    }

    // MARK: - Guía de estudio

    var marks: [StudyMark] { notebook?.marks ?? [] }
    var studyMarks: [StudyMark] { notebook?.studyMarks ?? [] }
    var reviewed: Set<String> { notebook?.reviewed ?? [] }

    /// Guarda una copia de las marcas del libro (solo si cambiaron).
    /// `source`: nombre del PDF (en carpetas de estudio solo se reemplazan las marcas de ese PDF).
    func updateMarks(_ marks: [StudyMark], source: String = "") {
        guard let nb = notebook else { return }
        let tagged = marks.map { m -> StudyMark in
            var m = m
            m.source = source
            // Capítulo marcado a mano: manda sobre el índice del PDF.
            if let ch = nb.chapter(source: source, page: m.pageIndex, y: m.y) {
                m.chapter = ch.title
                m.topic = ch.title
            } else {
                // Sin capítulos marcados: el capítulo del índice (primer nivel).
                m.chapter = m.topic.components(separatedBy: " › ").first ?? m.topic
            }
            if !source.isEmpty {
                m.id = source + "›" + m.id
                m.topic = m.topic.isEmpty ? source : source + " › " + m.topic
            }
            return m
        }
        let others = nb.marks.filter { $0.source != source }
        let merged = others + tagged
        guard merged != nb.marks else { return }
        mutate { $0.marks = merged }
    }

    func toggleReviewed(_ id: String) {
        mutate { nb in
            if nb.reviewed.contains(id) { nb.reviewed.remove(id) } else { nb.reviewed.insert(id) }
        }
    }

    // MARK: - Banco de preguntas del grupo

    /// Preguntas vigentes, las más votadas primero.
    var bank: [BankQuestion] {
        (notebook?.bank ?? []).filter { !$0.deleted }
            .sorted { ($0.votes.count, $0.created) > ($1.votes.count, $1.created) }
    }

    func addToBank(_ q: BankQuestion) {
        let text = q.question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        mutate { nb in
            if let id = q.markID, nb.bank.contains(where: { $0.markID == id && !$0.deleted }) { return }
            var item = q
            item.question = text
            item.votes = [Author.current]
            nb.bank.append(item)
        }
    }

    /// Tu voto: «esta sí viene en el examen».
    func vote(_ id: String) {
        mutate { nb in
            guard let i = nb.bank.firstIndex(where: { $0.id == id }) else { return }
            nb.bank[i].votes.insert(Author.current)
        }
    }

    func updateBank(_ id: String, question: String, answer: String) {
        mutate { nb in
            guard let i = nb.bank.firstIndex(where: { $0.id == id }) else { return }
            nb.bank[i].question = question
            nb.bank[i].answer = answer
            nb.bank[i].edited = Date()
        }
    }

    /// Guarda todos los campos (errores, cita, video, dato dudoso…).
    func saveBankItem(_ q: BankQuestion) {
        if notebook == nil, !isLoading { create() }
        mutate { nb in
            var item = q
            item.edited = Date()
            if let i = nb.bank.firstIndex(where: { $0.id == q.id }) {
                nb.bank[i] = item
            } else {
                if item.votes.isEmpty { item.votes = [Author.current] }
                nb.bank.append(item)
            }
        }
    }

    /// Marca o desmarca «dato dudoso» (tu voto) con una nota opcional.
    func toggleFlag(_ id: String, note: String = "") {
        mutate { nb in
            guard let i = nb.bank.firstIndex(where: { $0.id == id }) else { return }
            if nb.bank[i].flags.contains(Author.current) {
                nb.bank[i].flags.remove(Author.current)
            } else {
                nb.bank[i].flags.insert(Author.current)
                nb.bank[i].verified = false
                if !note.isEmpty { nb.bank[i].flagNote = note }
            }
            nb.bank[i].edited = Date()
        }
    }

    /// Ya se revisó contra el libro: deja de ser «dudoso».
    func markVerified(_ id: String, citation: String) {
        mutate { nb in
            guard let i = nb.bank.firstIndex(where: { $0.id == id }) else { return }
            nb.bank[i].verified = true
            nb.bank[i].flags = []
            if !citation.isEmpty { nb.bank[i].citation = citation }
            nb.bank[i].edited = Date()
        }
    }

    /// Suma preguntas de un paquete o de otro dispositivo.
    func importBank(_ questions: [BankQuestion]) {
        guard !questions.isEmpty else { return }
        mutate { nb in nb.bank = NotebookMerge.mergeBank(nb.bank, questions) }
    }

    func deleteFromBank(_ id: String) {
        mutate { nb in
            guard let i = nb.bank.firstIndex(where: { $0.id == id }) else { return }
            nb.bank[i].deleted = true
            nb.bank[i].edited = Date()
        }
    }

    // MARK: - NotebookLM

    var notebookLMURL: String { notebook?.notebookLMURL ?? "" }
    var lmNotes: [LMNote] { (notebook?.lmNotes ?? []).filter { !$0.deleted }.sorted { $0.created > $1.created } }

    func setNotebookLMURL(_ url: String) {
        if notebook == nil, !isLoading { create() }
        let clean = url.trimmingCharacters(in: .whitespacesAndNewlines)
        mutate { $0.notebookLMURL = clean }
    }

    func addLMNote(title: String, text: String) {
        if notebook == nil, !isLoading { create() }
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        mutate { $0.lmNotes.append(LMNote(title: t.isEmpty ? "Nota de NotebookLM" : t, text: body, author: Author.current)) }
    }

    // MARK: - Capítulos y alcance de estudio

    var chapters: [ChapterMark] { notebook?.liveChapters ?? [] }
    var studyScope: Set<String> { Set(notebook?.studyScope ?? []) }
    /// Todas las marcas de estudio, sin el filtro de capítulos.
    var allStudyMarks: [StudyMark] { notebook?.allStudyMarks ?? [] }

    func addChapter(title: String, source: String, pageIndex: Int, y: Double) {
        if notebook == nil, !isLoading { create() }
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        mutate { $0.chapters.append(ChapterMark(title: t.isEmpty ? "Capítulo (p. \(pageIndex + 1))" : t,
                                                source: source, pageIndex: pageIndex, y: y)) }
    }

    func renameChapter(_ id: String, to title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        mutate { nb in
            guard let i = nb.chapters.firstIndex(where: { $0.id == id }) else { return }
            nb.chapters[i].title = t
            nb.chapters[i].edited = Date()
        }
    }

    func deleteChapter(_ id: String) {
        mutate { nb in
            guard let i = nb.chapters.firstIndex(where: { $0.id == id }) else { return }
            nb.chapters[i].deleted = true
            nb.chapters[i].edited = Date()
        }
    }

    /// Qué estudiar (vacío = todo el libro o toda la carpeta).
    func setStudyScope(_ scope: Set<String>) {
        mutate { $0.studyScope = scope.sorted() }
    }

    /// Capítulos (y PDF) disponibles para elegir qué estudiar, en el orden del libro.
    struct ScopeOption: Identifiable, Hashable {
        let key: String
        let title: String
        let source: String
        let count: Int
        var id: String { key }
    }

    var scopeOptions: [ScopeOption] {
        var order: [String] = []
        var info: [String: (String, String, Int)] = [:]
        let sorted = allStudyMarks.sorted { ($0.source, $0.pageIndex, -$0.y) < ($1.source, $1.pageIndex, -$1.y) }
        for m in sorted {
            let k = m.chapterKey
            if info[k] == nil { order.append(k); info[k] = (m.chapterName, m.source, 0) }
            info[k]!.2 += 1
        }
        return order.map { ScopeOption(key: $0, title: info[$0]!.0, source: info[$0]!.1, count: info[$0]!.2) }
    }

    // MARK: - Investigaciones (anexo F)

    var research: [ResearchNote] { (notebook?.research ?? []).filter { !$0.deleted } }

    @discardableResult
    func addResearch(term: String, answer: String, engine: String, pageIndex: Int?, source: String) -> String? {
        if notebook == nil, !isLoading { create() }
        let t = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let note = ResearchNote(term: t, answer: answer.trimmingCharacters(in: .whitespacesAndNewlines),
                                engine: engine, pageIndex: pageIndex, source: source)
        mutate { $0.research.append(note) }
        return note.id
    }

    func updateResearch(_ id: String, answer: String) {
        mutate { nb in
            guard let i = nb.research.firstIndex(where: { $0.id == id }) else { return }
            nb.research[i].answer = answer.trimmingCharacters(in: .whitespacesAndNewlines)
            nb.research[i].edited = Date()
        }
    }

    func deleteResearch(_ id: String) {
        mutate { nb in
            guard let i = nb.research.firstIndex(where: { $0.id == id }) else { return }
            nb.research[i].deleted = true
            nb.research[i].edited = Date()
        }
    }

    func deleteLMNote(_ id: String) {
        mutate { nb in
            guard let i = nb.lmNotes.firstIndex(where: { $0.id == id }) else { return }
            nb.lmNotes[i].deleted = true
        }
    }

    // MARK: - Tarjetas (repaso espaciado)

    var cardStates: [String: CardState] { notebook?.cards ?? [:] }
    var studyLog: [String: Int] { notebook?.studyLog ?? [:] }

    /// Tarjetas que se pueden hacer con las marcas de este cuaderno.
    var flashcards: [Flashcard] { notebook.map { StudyCards.cards(for: $0) } ?? [] }

    /// Tarjetas que tocan hoy (vencidas + nuevas, con un tope de nuevas por día).
    func dueCards(now: Date = Date()) -> [Flashcard] {
        guard let nb = notebook else { return [] }
        return StudyCards.due(in: nb, now: now)
    }

    /// Guarda tu respuesta a una tarjeta y programa el próximo repaso.
    func grade(_ cardID: String, _ grade: StudyCards.Grade, now: Date = Date()) {
        mutate(structural: false) { nb in
            let old = nb.cards[cardID] ?? CardState()
            nb.cards[cardID] = StudyCards.schedule(old, grade, now: now)
            nb.studyLog[StudyCards.dayKey(now), default: 0] += 1
            if grade != .again { nb.reviewed.insert(cardID) }
        }
        revision += 1
    }

    /// Solo apunta que estudiaste (examen de práctica), sin mover el repaso salvo si fallaste.
    func logExamAnswer(_ cardID: String, correct: Bool, now: Date = Date()) {
        if !correct {
            grade(cardID, .again, now: now)
            return
        }
        mutate(structural: false) { nb in
            nb.studyLog[StudyCards.dayKey(now), default: 0] += 1
        }
    }

    func updateDrawing(_ id: UUID, _ data: Data) {
        mutate(structural: false) { nb in
            if let i = nb.pages.firstIndex(where: { $0.id == id }) { nb.pages[i].drawing = data }
        }
    }

    // MARK: - Imágenes en hojas

    func updateImage(_ image: NotebookImage, on pageID: UUID) {
        mutate(structural: false) { nb in
            guard let p = nb.pages.firstIndex(where: { $0.id == pageID }),
                  let i = nb.pages[p].images.firstIndex(where: { $0.id == image.id }) else { return }
            nb.pages[p].images[i] = image
        }
    }

    func removeImage(_ imageID: UUID, from pageID: UUID) {
        mutate { nb in
            guard let p = nb.pages.firstIndex(where: { $0.id == pageID }) else { return }
            nb.pages[p].images.removeAll { $0.id == imageID }
        }
    }

    /// Coloca una figura en una hoja (en la zona de notas si es Cornell).
    func insert(_ figure: NotebookFigure, into pageID: UUID) {
        guard let img = image(named: figure.file) else { return }
        mutate { nb in
            guard let p = nb.pages.firstIndex(where: { $0.id == pageID }) else { return }
            let layout = PaperLayout(size: Notebook.pageSize)
            let left = nb.pages[p].paper == .cornell ? layout.cueWidth + 24 : 60
            let maxWidth = min(Notebook.pageSize.width - left - 40, 420)
            let aspect = img.size.height / max(img.size.width, 1)
            let width = min(maxWidth, img.size.width)
            let offset = CGFloat(nb.pages[p].images.count % 6) * 36
            let frame = CGRect(x: left + offset, y: layout.header + 24 + offset,
                               width: width, height: width * aspect)
            nb.pages[p].images.append(NotebookImage(file: figure.file,
                                                    x: frame.minX, y: frame.minY,
                                                    width: frame.width, height: frame.height,
                                                    sourcePage: figure.sourcePage))
        }
    }

    // MARK: - Figuras (Anexo C)

    /// Guarda una figura recortada del PDF. Crea el cuaderno si aún no existe.
    @discardableResult
    func addFigure(_ image: UIImage, sourcePage: Int) -> NotebookFigure? {
        if notebook == nil { create() }
        guard let data = image.pngData() else { return nil }
        let file = UUID().uuidString + ".png"
        do {
            try CoordinatedFile.write(data, to: figuresFolder.appendingPathComponent(file))
        } catch {
            print("No se pudo guardar la figura: \(error)")
            return nil
        }
        imageCache.setObject(image, forKey: file as NSString)
        let figure = NotebookFigure(file: file, sourcePage: sourcePage,
                                    caption: "Figura de la p. \(sourcePage + 1)")
        mutate { $0.figures.append(figure) }
        return figure
    }

    func deleteFigure(_ id: UUID) {
        mutate { nb in
            nb.deletedFigures.insert(id.uuidString)
            nb.figures.removeAll { $0.id == id }
        }
    }

    /// Devuelve la figura si ya está en el iPad. Si iCloud aún la está bajando, devuelve nil
    /// y redibuja el cuaderno cuando llegue.
    // MARK: - Videos anclados a una marca

    func video(for markID: String) -> String? {
        let v = notebook?.markVideos[markID] ?? ""
        return v.isEmpty ? nil : v
    }

    func setVideo(_ url: String, for markID: String) {
        let clean = url.trimmingCharacters(in: .whitespacesAndNewlines)
        mutate { $0.markVideos[markID] = clean }
    }

    // MARK: - Tarjetas de imagen (tapas)

    var occlusions: [OcclusionImage] { notebook?.occlusions ?? [] }

    /// Pone las figuras con tapas de un PDF (reemplaza las de ese PDF). Guarda las imágenes nuevas.
    func setOcclusions(_ list: [OcclusionImage], images: [String: UIImage], source: String) {
        guard notebook != nil else { return }
        for (file, image) in images {
            guard let data = image.jpegData(compressionQuality: 0.82) else { continue }
            try? CoordinatedFile.write(data, to: figuresFolder.appendingPathComponent(file))
            imageCache.setObject(image, forKey: file as NSString)
        }
        let others = (notebook?.occlusions ?? []).filter { $0.source != source }
        let merged = others + list
        guard merged != notebook?.occlusions else { return }
        mutate(structural: false) { $0.occlusions = merged }
    }

    func image(named file: String) -> UIImage? {
        if let cached = imageCache.object(forKey: file as NSString) { return cached }
        let url = figuresFolder.appendingPathComponent(file)
        if CoordinatedFile.isLocal(url) {
            guard let data = CoordinatedFile.read(url), let img = UIImage(data: data) else { return nil }
            imageCache.setObject(img, forKey: file as NSString)
            return img
        }
        guard !pendingImages.contains(file) else { return nil }
        pendingImages.insert(file)
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        io.async { [weak self] in
            let img = CoordinatedFile.read(url).flatMap(UIImage.init(data:))
            DispatchQueue.main.async {
                guard let self else { return }
                self.pendingImages.remove(file)
                if let img {
                    self.imageCache.setObject(img, forKey: file as NSString)
                    self.revision += 1
                }
            }
        }
        return nil
    }
}
