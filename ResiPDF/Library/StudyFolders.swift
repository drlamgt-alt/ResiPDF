import SwiftUI
import PDFKit
import UniformTypeIdentifiers

/// Carpetas de estudio: varios PDF del MISMO tema (ej. 10 artículos de apendicitis) con UN solo cuaderno.
/// Son carpetas reales en «ResiPDF › Carpetas de estudio › <tema>» (se sincronizan con iCloud).
/// Las marcas de todos los PDF van al mismo cuaderno, guía, tarjetas y banco de preguntas,
/// y la carpeta se puede enlazar con un cuaderno de NotebookLM.
enum StudyFolders {
    static let folderName = "Carpetas de estudio"
    static let notebookPrefix = "Carpeta · "

    static var root: URL { SyncFolder.shared.root.appendingPathComponent(folderName, isDirectory: true) }

    struct Folder: Identifiable, Hashable {
        let url: URL
        var id: URL { url }
        var name: String { url.lastPathComponent }
        var notebookName: String { StudyFolders.notebookPrefix + name }
    }

    static func list() -> [Folder] {
        let fm = FileManager.default
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        let items = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                                 options: [.skipsHiddenFiles])) ?? []
        return items.filter { $0.hasDirectoryPath }.map(Folder.init).sorted { $0.name < $1.name }
    }

    @discardableResult
    static func create(_ name: String) -> Folder? {
        let clean = NotebookStore.safeName(name)
        let url = root.appendingPathComponent(clean, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return Folder(url: url)
        } catch {
            return nil
        }
    }

    static func pdfs(in folder: Folder) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder.url, includingPropertiesForKeys: nil,
                                                                  options: [.skipsHiddenFiles])) ?? []
        return items.filter { $0.pathExtension.lowercased() == "pdf" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// Copia los PDF elegidos a la carpeta (el original queda donde estaba).
    static func add(_ urls: [URL], to folder: Folder) -> Int {
        var n = 0
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let data = CoordinatedFile.read(url) else { continue }
            var dest = folder.url.appendingPathComponent(url.lastPathComponent)
            var i = 2
            while FileManager.default.fileExists(atPath: dest.path) {
                dest = folder.url.appendingPathComponent("\(url.deletingPathExtension().lastPathComponent) \(i).pdf")
                i += 1
            }
            if (try? CoordinatedFile.write(data, to: dest)) != nil { n += 1 }
        }
        return n
    }

    /// Carpeta de estudio a la que pertenece un PDF (si está dentro de una).
    static func folder(containing file: URL?) -> Folder? {
        guard let file else { return nil }
        let parent = file.deletingLastPathComponent().standardizedFileURL
        guard parent.deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path else {
            return nil
        }
        return Folder(url: parent)
    }
}

// MARK: - Lista en la biblioteca

/// «Carpetas de estudio» en la biblioteca.
struct StudyFoldersSection: View {
    var onOpenPDF: (URL) -> Void
    var onOpenNotebook: (String) -> Void

    @State private var folders: [StudyFolders.Folder] = []
    @State private var creating = false
    @State private var newName = ""
    @State private var opened: StudyFolders.Folder?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Carpetas de estudio", systemImage: "folder.fill.badge.person.crop")
                    .font(.title3.weight(.bold))
                Spacer()
                Button { creating = true } label: { Label("Nueva carpeta", systemImage: "folder.badge.plus") }
                    .font(.subheadline.weight(.semibold))
            }
            if folders.isEmpty {
                Text("Junta varios PDF del mismo tema (ej. 10 artículos de apendicitis) con un solo cuaderno, guía y tarjetas. También puedes enlazarla con NotebookLM.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(folders) { f in
                            Button { opened = f } label: { tile(f) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .task { folders = StudyFolders.list() }
        .alert("Nueva carpeta de estudio", isPresented: $creating) {
            TextField("Ej. Apendicitis", text: $newName)
            Button("Crear") {
                if let f = StudyFolders.create(newName) { folders = StudyFolders.list(); opened = f }
                newName = ""
            }
            Button("Cancelar", role: .cancel) { newName = "" }
        }
        .sheet(item: $opened, onDismiss: { folders = StudyFolders.list() }) { f in
            StudyFolderView(folder: f, onOpenPDF: { url in opened = nil; onOpenPDF(url) },
                            onOpenNotebook: { name in opened = nil; onOpenNotebook(name) })
        }
    }

    private func tile(_ f: StudyFolders.Folder) -> some View {
        let count = StudyFolders.pdfs(in: f).count
        return VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "folder.fill")
                .font(.system(size: 34))
                .foregroundStyle(Theme.accent.gradient)
            Text(f.name).font(.subheadline.weight(.semibold)).lineLimit(2)
            Text(count == 1 ? "1 PDF" : "\(count) PDF").font(.caption).foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(width: 150, height: 130, alignment: .topLeading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Una carpeta de estudio: sus PDF, su cuaderno y su NotebookLM.
struct StudyFolderView: View {
    let folder: StudyFolders.Folder
    var onOpenPDF: (URL) -> Void
    var onOpenNotebook: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var pdfs: [URL] = []
    @State private var adding = false
    @State private var added: Int?
    @State private var showLM = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { onOpenNotebook(folder.notebookName) } label: {
                        Label("Abrir el cuaderno de la carpeta", systemImage: "book.pages.fill")
                    }
                    Button { showLM = true } label: {
                        Label("NotebookLM de esta carpeta", systemImage: "sparkles.rectangle.stack")
                    }
                } footer: {
                    Text("Un solo cuaderno para todos los PDF: guía de estudio, materias, tarjetas, errores y banco de preguntas juntos.")
                }
                Section("PDF (\(pdfs.count))") {
                    ForEach(pdfs, id: \.self) { url in
                        Button { onOpenPDF(url) } label: {
                            Label(url.deletingPathExtension().lastPathComponent, systemImage: "doc.richtext")
                        }
                    }
                    Button { adding = true } label: {
                        Label("Añadir PDF a la carpeta…", systemImage: "plus")
                    }
                    if let added {
                        Text("Se añadieron \(added) PDF.").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(folder.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
            .task { pdfs = StudyFolders.pdfs(in: folder) }
            .fileImporter(isPresented: $adding, allowedContentTypes: [.pdf], allowsMultipleSelection: true) { result in
                guard case .success(let urls) = result else { return }
                added = StudyFolders.add(urls, to: folder)
                pdfs = StudyFolders.pdfs(in: folder)
            }
            .sheet(isPresented: $showLM) {
                NotebookLMSheet(bookName: folder.notebookName, pdfURLs: pdfs)
            }
        }
        .tint(Theme.accent)
    }
}
