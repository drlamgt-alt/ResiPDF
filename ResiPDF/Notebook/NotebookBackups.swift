import SwiftUI

/// Copias de seguridad automáticas de cada cuaderno, en ESTE iPad (fuera de iCloud).
/// Si la sincronización falla o borras algo sin querer, puedes volver a una versión anterior.
/// Se guarda una copia como máximo cada 10 minutos y se conservan las últimas 20.
enum NotebookBackups {
    struct Backup: Identifiable {
        let url: URL
        let date: Date
        let size: Int
        var id: URL { url }
    }

    static let interval: TimeInterval = 10 * 60
    static let keep = 20
    private static let io = DispatchQueue(label: "ResiPDF.copias", qos: .utility)

    private static var root: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ResiPDF/Copias", isDirectory: true)
    }

    private static func folder(_ book: String) -> URL {
        root.appendingPathComponent(NotebookStore.safeName(book), isDirectory: true)
    }

    /// Guarda una copia si la última tiene más de 10 minutos (o siempre, con `force`).
    static func snapshot(_ book: String, data: Data, force: Bool = false) {
        let dir = folder(book)
        io.async {
            let fm = FileManager.default
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let existing = list(book)
            if !force, let last = existing.first, Date().timeIntervalSince(last.date) < interval { return }
            let name = "cuaderno-\(Int(Date().timeIntervalSince1970)).json"
            try? data.write(to: dir.appendingPathComponent(name), options: .atomic)
            for old in list(book).dropFirst(keep) { try? fm.removeItem(at: old.url) }
        }
    }

    /// Copias de un cuaderno, de la más nueva a la más vieja.
    static func list(_ book: String) -> [Backup] {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: folder(book), includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.compactMap { url -> Backup? in
            let stem = url.deletingPathExtension().lastPathComponent
            guard stem.hasPrefix("cuaderno-"), let t = Double(stem.dropFirst("cuaderno-".count)) else { return nil }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return Backup(url: url, date: Date(timeIntervalSince1970: t), size: size)
        }
        .sorted { $0.date > $1.date }
    }
}

/// Lista de copias de un cuaderno para volver a una versión anterior.
struct NotebookBackupsView: View {
    let bookName: String
    var onRestored: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var backups: [NotebookBackups.Backup] = []
    @State private var toRestore: NotebookBackups.Backup?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if backups.isEmpty {
                        Text("Aún no hay copias. Se guarda una automáticamente cada 10 minutos mientras usas el cuaderno.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(backups) { b in
                        Button { toRestore = b } label: {
                            HStack {
                                Image(systemName: "clock.arrow.circlepath").foregroundStyle(Theme.accent)
                                VStack(alignment: .leading) {
                                    Text(b.date, format: .dateTime.day().month().year().hour().minute())
                                        .foregroundStyle(.primary)
                                    Text(b.date, format: .relative(presentation: .named))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(ByteCountFormatter.string(fromByteCount: Int64(b.size), countStyle: .file))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                } footer: {
                    Text("Las copias se guardan solo en este iPad (las últimas 20). Al restaurar, la versión actual también se guarda como copia, así que puedes deshacerlo.")
                }
            }
            .navigationTitle("Copias de «\(bookName)»")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
            .task { backups = NotebookBackups.list(bookName) }
            .confirmationDialog("¿Volver a esta versión del cuaderno?",
                                isPresented: Binding(get: { toRestore != nil }, set: { if !$0 { toRestore = nil } }),
                                titleVisibility: .visible) {
                Button("Restaurar esta versión") {
                    guard let b = toRestore, let data = try? Data(contentsOf: b.url) else { failed = true; return }
                    let store = NotebookStore(bookName: bookName)
                    if store.restore(data) {
                        onRestored()
                        dismiss()
                    } else {
                        failed = true
                    }
                }
            } message: {
                Text("La versión actual se guarda como copia antes de restaurar.")
            }
            .alert("No se pudo restaurar esa copia", isPresented: $failed) { Button("OK", role: .cancel) {} }
        }
        .tint(Theme.accent)
    }
}
