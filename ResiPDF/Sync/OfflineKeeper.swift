import Foundation

/// Trabajar SIN conexión: pide a iCloud que deje descargados en este dispositivo
/// todos los cuadernos (y sus figuras) y los libros que estás leyendo.
/// Lo que hagas sin conexión se guarda aquí y iCloud lo sube solo al volver la conexión;
/// si otro dispositivo cambió lo mismo, la app UNE las dos versiones (no se pisa nada).
enum OfflineKeeper {
    private static let queue = DispatchQueue(label: "ResiPDF.sinConexion", qos: .utility)
    private static var lastRun: Date?

    static func keepEverythingDownloaded() {
        if let last = lastRun, Date().timeIntervalSince(last) < 120 { return }
        lastRun = Date()
        let notebookRoots = [SyncFolder.shared.notebooksRoot] + StudyGroups.shared.allNotebookRoots
        let books = BookShelf.shared.books.prefix(15).compactMap { BookShelf.shared.resolve($0) }
        queue.async {
            let fm = FileManager.default
            for notebooks in notebookRoots { if let walker = fm.enumerator(at: notebooks, includingPropertiesForKeys: nil) {
                for case let url as URL in walker where !CoordinatedFile.isLocal(url) {
                    try? fm.startDownloadingUbiquitousItem(at: url)
                }
            } }
            for url in books {
                let access = url.startAccessingSecurityScopedResource()
                if !CoordinatedFile.isLocal(url) { try? fm.startDownloadingUbiquitousItem(at: url) }
                if access { url.stopAccessingSecurityScopedResource() }
            }
        }
    }
}
