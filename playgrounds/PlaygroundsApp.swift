import SwiftUI
import PDFKit
import UniformTypeIdentifiers

// Punto de entrada de la versión para Swift Playgrounds (iPad).
// Playgrounds no permite declarar tipos de documento, así que en lugar del explorador
// de Archivos de DocumentGroup hay una pantalla de inicio propia que abre el PDF
// y lo guarda en el MISMO archivo al cerrarlo o al salir de la app.

@main
struct ResiPDFPlaygroundsApp: App {
    @StateObject private var store = SettingsStore()

    var body: some Scene {
        WindowGroup {
            PlaygroundsHome()
                .environmentObject(store)
                .tint(Theme.accent)
                .preferredColorScheme(store.settings.appearance.scheme)
        }
    }
}

/// Libro abierto (con el archivo original para guardar en él).
struct OpenedBook: Identifiable {
    let id = UUID()
    let document: PDFFileDocument
    let name: String
    let url: URL?
}

/// Libros abiertos recientemente (marcadores de archivo, solo en este iPad).
enum RecentBooks {
    private static let key = "ResiPDF.playgrounds.recientes"

    struct Entry: Codable, Identifiable {
        var id: String { name }
        let name: String
        let bookmark: Data
    }

    static func load() -> [Entry] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        return list
    }

    static func add(_ url: URL) {
        guard let mark = try? url.bookmarkData() else { return }
        let name = url.deletingPathExtension().lastPathComponent
        var list = load().filter { $0.name != name }
        list.insert(Entry(name: name, bookmark: mark), at: 0)
        if let data = try? JSONEncoder().encode(Array(list.prefix(6))) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func resolve(_ entry: Entry) -> URL? {
        var stale = false
        return try? URL(resolvingBookmarkData: entry.bookmark, bookmarkDataIsStale: &stale)
    }
}

struct PlaygroundsHome: View {
    @EnvironmentObject private var store: SettingsStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var importing = false
    @State private var opened: OpenedBook?
    @State private var showLibrary = false
    @State private var errorText: String?
    @State private var recents = RecentBooks.load()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                actions
                if !recents.isEmpty { recentList }
                Text("Versión para Swift Playgrounds. Tus marcas se guardan dentro del PDF al cerrar el libro o al salir de la app. Los cuadernos se guardan igual que en la app normal.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(28)
            .frame(maxWidth: 860)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf]) { result in
            switch result {
            case .success(let url): open(url)
            case .failure: errorText = "No se pudo abrir el archivo."
            }
        }
        .fullScreenCover(item: $opened, onDismiss: { recents = RecentBooks.load() }) { book in
            NavigationStack {
                EditorView(document: book.document, bookName: book.name)
                    .navigationTitle(book.name + ".pdf")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button {
                                save(book)
                                opened = nil
                            } label: {
                                Label("Inicio", systemImage: "house")
                            }
                        }
                    }
            }
            .environmentObject(store)
        }
        .fullScreenCover(isPresented: $showLibrary) {
            NavigationStack {
                NotebookLibraryView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Listo") { showLibrary = false }
                        }
                    }
            }
            .environmentObject(store)
        }
        .alert("ResiPDF", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorText ?? "")
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active, let book = opened { save(book) }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "highlighter")
                .font(.system(size: 40, weight: .semibold))
            Text("ResiPDF").font(.system(size: 44, weight: .bold))
            Text("Subraya, organiza y repasa tus libros de cirugía.")
                .font(.title3)
                .opacity(0.9)
        }
        .foregroundStyle(.white)
        .padding(28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Theme.accent, Color(red: 0.45, green: 0.30, blue: 0.80)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
    }

    private var actions: some View {
        VStack(spacing: 12) {
            bigButton("doc.badge.plus", "Abrir un PDF", "Desde Archivos, iCloud Drive o Drive") { importing = true }
            bigButton("books.vertical.fill", "Mis cuadernos", "Guía de estudio, tarjetas y examen") { showLibrary = true }
            bigButton("sparkles", "Probar con un capítulo de ejemplo", "Apendicitis aguda, ya marcado") {
                opened = OpenedBook(document: DemoContent.makeDocument(), name: "Apendicitis aguda", url: nil)
            }
        }
    }

    private var recentList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Seguir leyendo").font(.title3.weight(.bold))
            VStack(spacing: 0) {
                ForEach(recents) { entry in
                    Button {
                        if let url = RecentBooks.resolve(entry) { open(url) }
                        else { errorText = "No se encontró «\(entry.name)». Ábrelo de nuevo desde Archivos." }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "book.closed.fill").foregroundStyle(Theme.accent)
                            Text(entry.name).foregroundStyle(.primary).lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }
                        .padding(14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider().padding(.leading, 44)
                }
            }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private func bigButton(_ symbol: String, _ title: String, _ detail: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: symbol)
                    .font(.title2)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).foregroundStyle(.primary)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(18)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Abrir y guardar

    private func open(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = CoordinatedFile.read(url), let pdf = PDFDocument(data: data) else {
            errorText = "No se pudo leer «\(url.lastPathComponent)». Si está en iCloud, espera a que se descargue."
            return
        }
        if pdf.isLocked {
            errorText = "Este PDF tiene contraseña y no se puede abrir."
            return
        }
        RecentBooks.add(url)
        opened = OpenedBook(document: PDFFileDocument(pdf: pdf),
                            name: url.deletingPathExtension().lastPathComponent, url: url)
    }

    /// Guarda las marcas en el mismo archivo PDF.
    private func save(_ book: OpenedBook) {
        guard let url = book.url,
              let data = try? book.document.snapshot(contentType: .pdf) else { return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            try CoordinatedFile.write(data, to: url)
        } catch {
            errorText = "No se pudieron guardar las marcas en «\(url.lastPathComponent)»."
        }
    }
}
