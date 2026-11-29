import SwiftUI
import PDFKit
import Combine

/// Un libro o capítulo que estás leyendo (para «Seguir leyendo», con su portada).
struct BookRecord: Codable, Identifiable, Hashable {
    /// Nombre del archivo sin extensión (también es el nombre de su cuaderno).
    var name: String
    var bookmark: Data?
    var lastPage: Int = 0
    var pageCount: Int = 0
    var opened: Date = Date()
    /// true si elegiste tú la portada (no se reemplaza por la primera página).
    var customCover = false
    /// Ruta dentro de tu carpeta de iCloud (BISTURÍ): así se encuentra en todos tus dispositivos.
    var relativePath: String?

    var id: String { name }
    var progress: Double { pageCount > 1 ? Double(lastPage + 1) / Double(pageCount) : 0 }
}

/// Estantería de libros de ESTE iPad: últimos abiertos, página donde quedaste y portadas.
/// También muestra los PDF de tu carpeta de iCloud Drive (ResiPDF) aunque no los hayas abierto.
final class BookShelf: ObservableObject {
    static let shared = BookShelf()

    @Published private(set) var books: [BookRecord] = []
    /// Sube cuando cambia una portada (para redibujar).
    @Published private(set) var coverVersion = 0

    private let folder: URL
    private let io = DispatchQueue(label: "ResiPDF.estanteria", qos: .utility)
    private let covers = NSCache<NSString, UIImage>()
    private var saveWork: DispatchWorkItem?

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        folder = base.appendingPathComponent("ResiPDF/Libros", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder.appendingPathComponent("portadas"),
                                                 withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: indexURL),
           let list = try? JSONDecoder().decode([BookRecord].self, from: data) {
            books = list
        }
        mergeFromSync()
    }

    // MARK: - Sincronizar «Seguir leyendo» entre dispositivos (iCloud)

    /// Copia de la estantería en tu carpeta de iCloud (sin los enlaces, que son de cada dispositivo).
    private var syncURL: URL? {
        SyncFolder.shared.isConnected ? SyncFolder.shared.root.appendingPathComponent("estanteria.json") : nil
    }

    /// Trae lo que leíste en tus otros dispositivos: libros nuevos y la página donde quedaste.
    func mergeFromSync() {
        guard let url = syncURL else { return }
        // Se lee en segundo plano: si iCloud aún lo está bajando, no se traba la pantalla.
        io.async { [weak self] in
            guard let data = CoordinatedFile.read(url),
                  let remote = try? JSONDecoder().decode([BookRecord].self, from: data) else { return }
            DispatchQueue.main.async { self?.apply(remote) }
        }
    }

    private func apply(_ remote: [BookRecord]) {
        var list = books
        var changed = false
        for r in remote {
            if let i = list.firstIndex(where: { $0.name == r.name }) {
                if r.opened > list[i].opened.addingTimeInterval(1) {
                    list[i].opened = r.opened
                    list[i].lastPage = r.lastPage
                    if list[i].pageCount == 0 { list[i].pageCount = r.pageCount }
                    changed = true
                }
                if list[i].relativePath == nil, r.relativePath != nil {
                    list[i].relativePath = r.relativePath
                    changed = true
                }
            } else {
                var r = r
                r.bookmark = nil
                list.append(r)
                changed = true
            }
        }
        guard changed else { return }
        books = Array(list.sorted { $0.opened > $1.opened }.prefix(60))
        let local = books
        let index = indexURL
        io.async { try? JSONEncoder().encode(local).write(to: index, options: .atomic) }
    }

    /// Ruta de un archivo dentro de la carpeta de sincronización (nil si está fuera).
    static func relativePath(of url: URL) -> String? {
        guard SyncFolder.shared.isConnected else { return nil }
        let root = SyncFolder.shared.root.standardizedFileURL.resolvingSymlinksInPath().path
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        guard path.hasPrefix(root + "/") else { return nil }
        return String(path.dropFirst(root.count + 1))
    }

    private var indexURL: URL { folder.appendingPathComponent("libros.json") }
    private func coverURL(_ name: String) -> URL {
        folder.appendingPathComponent("portadas").appendingPathComponent(NotebookStore.safeName(name) + ".jpg")
    }

    func record(_ name: String) -> BookRecord? { books.first { $0.name == name } }

    // MARK: - Registro

    /// Al abrir un libro: lo sube al primer lugar, guarda cómo volver a abrirlo y su portada.
    func recordOpen(name: String, url: URL?, pdf: PDFDocument) {
        var rec = record(name) ?? BookRecord(name: name)
        rec.opened = Date()
        rec.pageCount = pdf.pageCount
        if let url {
            // El enlace solo se puede crear con permiso de acceso al archivo (Archivos / iCloud Drive).
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            if let mark = try? url.bookmarkData() { rec.bookmark = mark }
            if let rel = Self.relativePath(of: url) { rec.relativePath = rel }
        }
        upsert(rec)
        if !rec.customCover, covers.object(forKey: name as NSString) == nil,
           !FileManager.default.fileExists(atPath: coverURL(name).path),
           let page = pdf.page(at: 0) {
            setCover(page.thumbnail(of: CGSize(width: 360, height: 480), for: .cropBox), for: name, custom: false)
        }
    }

    func updatePage(_ name: String, _ page: Int) {
        guard var rec = record(name), rec.lastPage != page else { return }
        rec.lastPage = page
        if let i = books.firstIndex(where: { $0.name == name }) { books[i] = rec }
        scheduleSave()
    }

    func remove(_ name: String) {
        books.removeAll { $0.name == name }
        try? FileManager.default.removeItem(at: coverURL(name))
        covers.removeObject(forKey: name as NSString)
        scheduleSave()
    }

    private func upsert(_ rec: BookRecord) {
        books.removeAll { $0.name == rec.name }
        books.insert(rec, at: 0)
        if books.count > 60 { books = Array(books.prefix(60)) }
        scheduleSave()
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let snapshot = books
        let url = indexURL
        let shared = syncURL
        let work = DispatchWorkItem { [io] in
            io.async {
                try? JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
                // En iCloud va sin enlaces (son de cada dispositivo), con la página donde quedaste.
                if let shared {
                    let light = snapshot.map { r -> BookRecord in var r = r; r.bookmark = nil; return r }
                    if let data = try? JSONEncoder().encode(light) { try? CoordinatedFile.write(data, to: shared) }
                }
            }
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    /// Dónde está el libro: su enlace; si falló (se movió, o lo abriste en otro dispositivo),
    /// su ruta en la carpeta de iCloud; y si no, se busca por nombre en esa carpeta.
    func resolve(_ rec: BookRecord) -> URL? {
        if let mark = rec.bookmark {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: mark, bookmarkDataIsStale: &stale) {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                if Self.existsOrInCloud(url) {
                    if stale, let fresh = try? url.bookmarkData(), let i = books.firstIndex(where: { $0.name == rec.name }) {
                        books[i].bookmark = fresh
                        scheduleSave()
                    }
                    return url
                }
            }
        }
        if SyncFolder.shared.isConnected, let rel = rec.relativePath {
            let url = SyncFolder.shared.root.appendingPathComponent(rel)
            if Self.existsOrInCloud(url) { return url }
        }
        return findInSyncFolder(named: rec.name)
    }

    /// true si el archivo está, o está en iCloud aunque aún no se haya descargado.
    static func existsOrInCloud(_ url: URL) -> Bool {
        if FileManager.default.fileExists(atPath: url.path) { return true }
        let placeholder = url.deletingLastPathComponent().appendingPathComponent("." + url.lastPathComponent + ".icloud")
        return FileManager.default.fileExists(atPath: placeholder.path)
    }

    /// Busca «nombre.pdf» en tu carpeta de iCloud (hasta 4 niveles), aunque no esté descargado.
    func findInSyncFolder(named name: String) -> URL? {
        guard SyncFolder.shared.isConnected else { return nil }
        let target = (name + ".pdf").lowercased()
        let placeholder = ("." + name + ".pdf.icloud").lowercased()
        let root = SyncFolder.shared.root
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: []) else { return nil }
        for case let url as URL in walker {
            if walker.level > 4 { walker.skipDescendants(); continue }
            let file = url.lastPathComponent.lowercased()
            if file == "cuadernos" || file == "plantillas" { walker.skipDescendants(); continue }
            if file == target { return url }
            if file == placeholder {
                return url.deletingLastPathComponent().appendingPathComponent(name + ".pdf")
            }
        }
        return nil
    }

    // MARK: - Portadas

    func cover(_ name: String) -> UIImage? {
        if let img = covers.object(forKey: name as NSString) { return img }
        guard let data = try? Data(contentsOf: coverURL(name)), let img = UIImage(data: data) else { return nil }
        covers.setObject(img, forKey: name as NSString)
        return img
    }

    /// Cambia la portada (una foto, una imagen de Archivos o una página del libro).
    func setCover(_ image: UIImage, for name: String, custom: Bool = true) {
        let small = Self.fit(image, maxSide: 600)
        covers.setObject(small, forKey: name as NSString)
        if custom, var rec = record(name) {
            rec.customCover = true
            if let i = books.firstIndex(where: { $0.name == name }) { books[i] = rec }
            scheduleSave()
        }
        coverVersion += 1
        let url = coverURL(name)
        io.async { try? small.jpegData(compressionQuality: 0.85)?.write(to: url, options: .atomic) }
    }

    /// Vuelve a la primera página del PDF como portada.
    func resetCover(_ name: String) {
        guard var rec = record(name) else { return }
        rec.customCover = false
        if let i = books.firstIndex(where: { $0.name == name }) { books[i] = rec }
        try? FileManager.default.removeItem(at: coverURL(name))
        covers.removeObject(forKey: name as NSString)
        coverVersion += 1
        scheduleSave()
        // Se regenera en segundo plano desde el PDF, si se puede abrir.
        guard let url = resolve(rec) else { return }
        io.async { [weak self] in
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let page = PDFDocument(url: url)?.page(at: 0) else { return }
            let thumb = page.thumbnail(of: CGSize(width: 360, height: 480), for: .cropBox)
            DispatchQueue.main.async { self?.setCover(thumb, for: name, custom: false) }
        }
    }

    private static func fit(_ img: UIImage, maxSide: CGFloat) -> UIImage {
        let side = max(img.size.width, img.size.height)
        guard side > maxSide else { return img }
        let s = maxSide / side
        let size = CGSize(width: img.size.width * s, height: img.size.height * s)
        return UIGraphicsImageRenderer(size: size).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
    }

    // MARK: - PDF de la carpeta de iCloud Drive

    /// PDF que están en tu carpeta de sincronización (y en sus subcarpetas directas).
    func folderBooks() -> [URL] {
        guard SyncFolder.shared.isConnected else { return [] }
        let root = SyncFolder.shared.root
        let fm = FileManager.default
        var found: [URL] = []
        // Los PDF que aún no bajan de iCloud aparecen como «.Nombre.pdf.icloud»: también cuentan.
        func pdf(_ url: URL) -> URL? {
            let name = url.lastPathComponent
            if name.hasPrefix("."), name.lowercased().hasSuffix(".pdf.icloud") {
                return url.deletingLastPathComponent().appendingPathComponent(String(name.dropFirst().dropLast(7)))
            }
            if name.hasPrefix(".") { return nil }
            return url.pathExtension.lowercased() == "pdf" ? url : nil
        }
        let first = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [])) ?? []
        for url in first {
            if let p = pdf(url) { found.append(p) }
            else if url.hasDirectoryPath, !url.lastPathComponent.hasPrefix("."),
                    !["Cuadernos", "Plantillas", StudyFolders.folderName].contains(url.lastPathComponent) {
                let inner = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [])) ?? []
                found += inner.compactMap(pdf)
            }
            if found.count > 200 { break }
        }
        return found.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// Portada de un PDF de la carpeta (en segundo plano; solo si ya está descargado).
    func loadCover(for url: URL) {
        let name = url.deletingPathExtension().lastPathComponent
        guard cover(name) == nil, CoordinatedFile.isLocal(url) else { return }
        io.async { [weak self] in
            guard let page = PDFDocument(url: url)?.page(at: 0) else { return }
            let thumb = page.thumbnail(of: CGSize(width: 360, height: 480), for: .cropBox)
            DispatchQueue.main.async { self?.setCover(thumb, for: name, custom: false) }
        }
    }

    // MARK: - Capturas

    /// Libros de ejemplo para las capturas automáticas.
    func populateDemo(main pdf: PDFDocument) {
        books = []
        recordOpen(name: "Apendicitis aguda", url: nil, pdf: pdf)
        updatePage("Apendicitis aguda", 1)
        let extra: [(String, Int, Int)] = [("Schwartz — Principios de cirugía", 412, 1980),
                                           ("ATLS — 10.ª edición", 95, 420),
                                           ("Netter — Atlas de anatomía", 230, 640),
                                           ("Guyton — Fisiología médica", 88, 1150)]
        for (name, page, count) in extra {
            var rec = BookRecord(name: name)
            rec.lastPage = page
            rec.pageCount = count
            rec.opened = Date().addingTimeInterval(-Double(page) * 600)
            books.append(rec)
        }
    }
}
