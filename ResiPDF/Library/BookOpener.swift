import SwiftUI
import PDFKit

/// Libro abierto desde la estantería (con el archivo original para guardar en él).
struct OpenedBook: Identifiable {
    let id = UUID()
    let document: PDFFileDocument
    let name: String
    let url: URL?
    /// Marcas que tenía el archivo al abrirlo (para unir las que añada otro dispositivo).
    var base = MarkKeys()
}

/// Abre un PDF desde su URL y guarda las marcas en el MISMO archivo.
enum BookOpener {
    static func open(_ url: URL) -> Result<OpenedBook, BookError> {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        if !CoordinatedFile.isLocal(url) { try? FileManager.default.startDownloadingUbiquitousItem(at: url) }
        guard let data = CoordinatedFile.read(url), let pdf = PDFDocument(data: data) else {
            return .failure(BookError("No se pudo leer «\(url.lastPathComponent)». Si está en iCloud, espera a que se descargue y vuelve a intentarlo."))
        }
        if pdf.isLocked { return .failure(BookError("Este PDF tiene contraseña y no se puede abrir.")) }
        // Marcas hechas sin conexión en otro dispositivo (conflicto de iCloud): se suman y se guarda.
        let merged = PDFMarksMerge.mergeConflicts(into: pdf, url: url)
        if !merged.versions.isEmpty, let joined = pdf.dataRepresentation(),
           (try? CoordinatedFile.write(joined, to: url)) != nil {
            ICloudConflicts.resolve(merged.versions, at: url)
        }
        return .success(OpenedBook(document: PDFFileDocument(pdf: pdf),
                                   name: url.deletingPathExtension().lastPathComponent, url: url,
                                   base: MarkKeys(PDFMarksMerge.keys(of: pdf))))
    }

    /// Un PDF que está fuera de iCloud Drive (En mi iPad, Descargas…) se copia a tu carpeta de iCloud
    /// (BISTURÍ › Libros): así aparece y se abre en «Seguir leyendo» de todos tus dispositivos.
    static func copyIntoSyncIfNeeded(_ url: URL) -> URL {
        let sync = SyncFolder.shared
        guard sync.isICloud, sync.url != nil, BookShelf.relativePath(of: url) == nil,
              !url.path.contains("Mobile Documents") else { return url }
        let dest = sync.root.appendingPathComponent("Libros", isDirectory: true).appendingPathComponent(url.lastPathComponent)
        if FileManager.default.fileExists(atPath: dest.path) { return dest }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = CoordinatedFile.read(url), (try? CoordinatedFile.write(data, to: dest)) != nil else { return url }
        return dest
    }

    @discardableResult
    static func save(_ book: OpenedBook) -> BookError? {
        guard let url = book.url else { return nil }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        // Si otro dispositivo guardó marcas en este libro mientras leías, se suman antes de guardar.
        if CoordinatedFile.isLocal(url), let disk = CoordinatedFile.read(url).flatMap({ PDFDocument(data: $0) }) {
            PDFMarksMerge.mergeNew(from: disk, into: book.document.pdf, openedWith: book.base.keys)
        }
        guard let data = try? book.document.snapshot(contentType: .pdf) else { return nil }
        do {
            try CoordinatedFile.write(data, to: url)
            book.base.keys = PDFMarksMerge.keys(of: book.document.pdf)
            return nil
        } catch {
            return BookError("No se pudieron guardar las marcas en «\(url.lastPathComponent)».")
        }
    }
}

struct BookError: Error, Identifiable {
    let id = UUID()
    let message: String
    init(_ message: String) { self.message = message }
}

/// Editor a pantalla completa para un libro abierto desde la estantería.
/// Guarda al cerrar y al salir de la app.
struct BookEditorCover: View {
    let book: OpenedBook
    var onClose: () -> Void
    @EnvironmentObject private var store: SettingsStore
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            EditorView(document: book.document, bookName: book.name, fileURL: book.url)
                .navigationTitle(book.name + ".pdf")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            BookOpener.save(book)
                            onClose()
                        } label: {
                            Label("Biblioteca", systemImage: "books.vertical")
                        }
                    }
                }
        }
        .environmentObject(store)
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { BookOpener.save(book) }
        }
    }
}

/// Marcas conocidas del archivo en disco (se actualiza en cada guardado).
final class MarkKeys {
    var keys: Set<String>
    init(_ keys: Set<String> = []) { self.keys = keys }
}
