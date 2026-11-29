import SwiftUI
import UniformTypeIdentifiers

/// Tu nombre: firma cada marca, pregunta y voto (para saber quién aportó qué en el grupo).
enum Author {
    static let key = "ResiPDF.autor"

    static var current: String {
        let n = (UserDefaults.standard.string(forKey: key) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? "Yo" : n
    }

    static var isSet: Bool {
        !(UserDefaults.standard.string(forKey: key) ?? "").trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// true si la marca es tuya (o de antes de que existieran los autores).
    static func isMine(_ name: String?) -> Bool {
        guard let name, !name.isEmpty, name != "ResiPDF", name != "Yo" else { return true }
        return name == current
    }
}

/// Grupos de estudio con carpetas COMPARTIDAS de iCloud Drive («Colaborar» en Archivos).
/// Si el PDF está dentro de la carpeta del grupo, su cuaderno también se guarda ahí:
/// las marcas, preguntas, hojas y el banco de preguntas de todos se SUMAN (sin pisarse).
final class StudyGroups: ObservableObject {
    static let shared = StudyGroups()
    private static let storeKey = "ResiPDF.grupos"

    struct Group: Codable, Identifiable, Hashable {
        var id = UUID()
        var name: String
        var bookmark: Data
    }

    @Published private(set) var groups: [Group] = []
    @Published var lastError: String?
    private var urls: [UUID: URL] = [:]

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.storeKey),
           let saved = try? JSONDecoder().decode([Group].self, from: data) {
            groups = saved
        }
        for g in groups { _ = resolve(g) }
    }

    @discardableResult
    private func resolve(_ g: Group) -> URL? {
        if let u = urls[g.id] { return u }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: g.bookmark, options: [], relativeTo: nil,
                                 bookmarkDataIsStale: &stale) else { return nil }
        _ = url.startAccessingSecurityScopedResource()
        urls[g.id] = url
        return url
    }

    func url(of g: Group) -> URL? { resolve(g) }

    func notebooksRoot(of g: Group) -> URL? {
        url(of: g)?.appendingPathComponent("Cuadernos", isDirectory: true)
    }

    var allNotebookRoots: [URL] { groups.compactMap(notebooksRoot(of:)) }

    func add(_ picked: URL) {
        guard picked.startAccessingSecurityScopedResource() else {
            lastError = "Sin permiso para usar esa carpeta."
            return
        }
        guard let data = try? picked.bookmarkData() else {
            lastError = "No se pudo usar esa carpeta."
            return
        }
        let g = Group(name: picked.lastPathComponent, bookmark: data)
        urls[g.id] = picked
        groups.append(g)
        save()
        try? FileManager.default.createDirectory(at: picked.appendingPathComponent("Cuadernos"),
                                                 withIntermediateDirectories: true)
    }

    func remove(_ g: Group) {
        urls[g.id]?.stopAccessingSecurityScopedResource()
        urls[g.id] = nil
        groups.removeAll { $0.id == g.id }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(groups) { UserDefaults.standard.set(data, forKey: Self.storeKey) }
    }

    /// Grupo al que pertenece un archivo (si el PDF está dentro de su carpeta).
    func group(containing file: URL?) -> Group? {
        guard let path = file?.standardizedFileURL.path else { return nil }
        return groups.first { g in
            guard let root = url(of: g)?.standardizedFileURL.path else { return false }
            return path.hasPrefix(root + "/")
        }
    }

    /// Carpeta de grupo donde YA existe el cuaderno de ese libro.
    func existingNotebookFolder(named safeName: String) -> URL? {
        for root in allNotebookRoots {
            let folder = root.appendingPathComponent(safeName, isDirectory: true)
            if FileManager.default.fileExists(atPath: folder.appendingPathComponent("cuaderno.json").path) {
                return folder
            }
        }
        return nil
    }
}

/// Preferencias › Grupos de estudio.
struct StudyGroupsSection: View {
    @ObservedObject private var groups = StudyGroups.shared
    @State private var name = UserDefaults.standard.string(forKey: Author.key) ?? ""
    @State private var picking = false

    var body: some View {
        Section {
            TextField("Tu nombre (ej. Luis, R2 Cirugía)", text: $name)
                .textContentType(.name)
                .onChange(of: name) { _, v in UserDefaults.standard.set(v, forKey: Author.key) }
            ForEach(groups.groups) { g in
                HStack {
                    Image(systemName: "person.3.fill").foregroundStyle(Theme.accent)
                    VStack(alignment: .leading) {
                        Text(g.name)
                        Text(groups.url(of: g) == nil ? "No se encuentra la carpeta" : "Carpeta compartida")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .swipeActions { Button("Quitar", role: .destructive) { groups.remove(g) } }
            }
            Button { picking = true } label: {
                Label("Añadir carpeta compartida del grupo…", systemImage: "folder.badge.person.crop")
            }
            if let error = groups.lastError {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        } header: {
            Text("Grupos de estudio")
        } footer: {
            Text("""
            Cómo compartir: en Archivos, crea en iCloud Drive una carpeta (ej. «Grupo Cirugía») y pon ahí el PDF. \
            Mantén pulsada la carpeta › Compartir › Colaborar e invita a tu compañero. Los dos la añaden aquí. \
            Las marcas, preguntas, hojas y el banco de preguntas de todos se suman, con el nombre de quien los hizo. \
            Se puede trabajar sin conexión: al volver, se une todo sin pisar nada.
            """)
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { groups.add(url) }
        }
    }
}
