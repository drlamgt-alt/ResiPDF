import SwiftUI
import PDFKit

/// Busca dentro del TEXTO de tus libros (también en las copias con OCR y en las carpetas de estudio),
/// en español e inglés. Sin internet.
enum BookTextSearch {
    struct Hit: Identifiable, Hashable {
        let id = UUID()
        let book: String
        let url: URL
        let pageIndex: Int
        let snippet: String
    }

    /// Libros donde buscar: los de la estantería + «Libros con OCR» + carpetas de estudio.
    static func candidates() -> [(String, URL)] {
        var out: [(String, URL)] = []
        var seen: Set<String> = []
        func add(_ url: URL) {
            let name = url.deletingPathExtension().lastPathComponent
            guard !seen.contains(url.path) else { return }
            seen.insert(url.path)
            out.append((name, url))
        }
        for rec in BookShelf.shared.books.prefix(40) {
            if let url = BookShelf.shared.resolve(rec) { add(url) }
        }
        let fm = FileManager.default
        let ocr = SyncFolder.shared.root.appendingPathComponent("Libros con OCR", isDirectory: true)
        for url in (try? fm.contentsOfDirectory(at: ocr, includingPropertiesForKeys: nil)) ?? []
        where url.pathExtension.lowercased() == "pdf" { add(url) }
        for folder in StudyFolders.list() { StudyFolders.pdfs(in: folder).forEach(add) }
        return out
    }

    static func search(_ query: String, maxPerBook: Int = 6) async -> [Hit] {
        let variants = Bilingual.variants(query).filter { $0.count >= 3 }
        let books = candidates()
        return await Task.detached(priority: .userInitiated) {
            var hits: [Hit] = []
            for (name, url) in books {
                if Task.isCancelled { break }
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                guard let pdf = PDFDocument(url: url) else { continue }
                var count = 0
                for v in variants {
                    for sel in pdf.findString(v, withOptions: [.caseInsensitive, .diacriticInsensitive]) {
                        guard count < maxPerBook, let page = sel.pages.first else { break }
                        let index = pdf.index(for: page)
                        if hits.contains(where: { $0.url == url && $0.pageIndex == index }) { continue }
                        let ctx = sel.copy() as? PDFSelection ?? sel
                        ctx.extend(atStart: 40)
                        ctx.extend(atEnd: 60)
                        let snippet = (ctx.string ?? v).replacingOccurrences(of: "\n", with: " ")
                        hits.append(Hit(book: name, url: url, pageIndex: index, snippet: snippet))
                        count += 1
                    }
                }
            }
            return hits
        }.value
    }
}

/// Resultados «Dentro de tus libros» en el buscador de la biblioteca.
struct BookTextResults: View {
    let query: String
    var onOpen: (URL, Int) -> Void

    @State private var hits: [BookTextSearch.Hit]?
    @State private var searching = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Dentro de tus libros").font(.title3.weight(.bold))
                Spacer()
                if searching { ProgressView() }
            }
            if let hits {
                if hits.isEmpty {
                    Text("No aparece en el texto de tus libros. Si un libro es escaneado, hazle OCR (Más › Reconocer texto).")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 0) {
                        ForEach(hits) { hit in
                            Button { onOpen(hit.url, hit.pageIndex) } label: {
                                HStack(alignment: .top, spacing: 12) {
                                    Image(systemName: "doc.text.magnifyingglass").foregroundStyle(.secondary).frame(width: 20)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("…\(hit.snippet)…").font(.subheadline).lineLimit(3).foregroundStyle(.primary)
                                        Text("\(hit.book) · p. \(hit.pageIndex + 1)").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Divider().padding(.leading, 44)
                        }
                    }
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                }
            } else {
                Button {
                    Task {
                        searching = true
                        hits = await BookTextSearch.search(query)
                        searching = false
                    }
                } label: {
                    Label("Buscar «\(query)» en el texto de todos tus libros (español e inglés)",
                          systemImage: "text.magnifyingglass")
                }
                .disabled(searching)
            }
        }
        .onChange(of: query) { _, _ in hits = nil }
    }
}
