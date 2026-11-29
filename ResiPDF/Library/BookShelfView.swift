import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

/// «Seguir leyendo»: tus libros y capítulos con su portada, la página donde te quedaste
/// y el avance. Toca una portada para seguir leyendo.
struct BookShelfView: View {
    @ObservedObject private var shelf = BookShelf.shared
    @ObservedObject private var sync = SyncFolder.shared
    var onOpen: (URL) -> Void
    var onOpenOther: () -> Void

    @State private var folderBooks: [URL] = []
    @State private var coverTarget: String?
    @State private var photoItem: PhotosPickerItem?
    @State private var pickingPhoto = false
    @State private var pickingFile = false
    @State private var missing: String?

    /// Libros de la carpeta que aún no has abierto en este iPad.
    private var unopened: [URL] {
        let known = Set(shelf.books.map(\.name))
        return folderBooks.filter { !known.contains($0.deletingPathExtension().lastPathComponent) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Seguir leyendo").font(.title3.weight(.bold))
                Spacer()
                Button(action: onOpenOther) {
                    Label("Abrir PDF", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 18) {
                    ForEach(shelf.books) { rec in
                        Button { open(rec) } label: { BookCover(name: rec.name, record: rec) }
                            .buttonStyle(.plain)
                            .contextMenu { menu(rec) }
                    }
                    ForEach(unopened, id: \.self) { url in
                        Button { onOpen(url) } label: {
                            BookCover(name: url.deletingPathExtension().lastPathComponent, record: nil)
                        }
                        .buttonStyle(.plain)
                        .onAppear { shelf.loadCover(for: url) }
                    }
                    if shelf.books.isEmpty && unopened.isEmpty {
                        Button(action: onOpenOther) {
                            VStack(spacing: 8) {
                                Image(systemName: "book.closed").font(.largeTitle)
                                Text("Abre tu primer libro").font(.subheadline.weight(.semibold))
                            }
                            .foregroundStyle(Theme.accent)
                            .frame(width: 130, height: 175)
                            .background(RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(Theme.accent.opacity(0.5), style: StrokeStyle(lineWidth: 2, dash: [7, 5])))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 2)
            }
        }
        .task(id: sync.pulse) {
            // Lo que leíste en tus otros dispositivos (iCloud).
            shelf.mergeFromSync()
            let found: [URL] = await withCheckedContinuation { cont in
                DispatchQueue.global(qos: .utility).async { cont.resume(returning: BookShelf.shared.folderBooks()) }
            }
            folderBooks = found
        }
        .photosPicker(isPresented: $pickingPhoto, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item, let name = coverTarget else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    shelf.setCover(img, for: name)
                }
                photoItem = nil
            }
        }
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result, let name = coverTarget else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            if let data = CoordinatedFile.read(url), let img = UIImage(data: data) { shelf.setCover(img, for: name) }
        }
        .alert("No se encontró el libro", isPresented: Binding(get: { missing != nil }, set: { if !$0 { missing = nil } })) {
            Button("Abrir desde Archivos") { onOpenOther() }
            Button("Quitar de la lista", role: .destructive) { if let m = missing { shelf.remove(m) } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("No está en tu carpeta de iCloud (BISTURÍ) ni donde lo abriste. Puede que se haya movido o renombrado: ábrelo de nuevo desde Archivos y quedará enlazado.")
        }
    }

    private func open(_ rec: BookRecord) {
        if let url = shelf.resolve(rec) { onOpen(url) } else { missing = rec.name }
    }

    @ViewBuilder
    private func menu(_ rec: BookRecord) -> some View {
        Button { open(rec) } label: { Label("Seguir leyendo (p. \(rec.lastPage + 1))", systemImage: "book") }
        Section("Portada") {
            Button { coverTarget = rec.name; pickingPhoto = true } label: {
                Label("Elegir de Fotos…", systemImage: "photo")
            }
            Button { coverTarget = rec.name; pickingFile = true } label: {
                Label("Elegir imagen de Archivos…", systemImage: "folder")
            }
            if rec.customCover {
                Button { shelf.resetCover(rec.name) } label: {
                    Label("Usar la primera página", systemImage: "arrow.uturn.backward")
                }
            }
        }
        Button(role: .destructive) { shelf.remove(rec.name) } label: {
            Label("Quitar de «Seguir leyendo»", systemImage: "minus.circle")
        }
    }
}

/// Portada de un libro con su avance.
struct BookCover: View {
    let name: String
    let record: BookRecord?
    @ObservedObject private var shelf = BookShelf.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottom) {
                if let img = shelf.cover(name) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                } else {
                    placeholder
                }
                if let record, record.pageCount > 1 {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(Color.black.opacity(0.35))
                            Rectangle().fill(Theme.accent).frame(width: geo.size.width * record.progress)
                        }
                    }
                    .frame(height: 5)
                }
            }
            .frame(width: 130, height: 175)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.black.opacity(0.1)))
            .shadow(color: .black.opacity(0.2), radius: 6, x: 1, y: 4)
            .id(shelf.coverVersion)

            Text(name)
                .font(.caption.weight(.semibold))
                .lineLimit(2)
                .frame(width: 130, alignment: .leading)
            Text(record.map { $0.pageCount > 0 ? "p. \($0.lastPage + 1) de \($0.pageCount)" : "Abierto" } ?? "En tu carpeta")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    /// Portada generada (cuando aún no hay imagen).
    private var placeholder: some View {
        let colors: [Color] = [.indigo, .teal, .pink, .orange, .blue, .purple, .green]
        let seed = name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        let c = colors[seed % colors.count]
        return ZStack(alignment: .topLeading) {
            LinearGradient(colors: [c, c.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Rectangle().fill(Color.black.opacity(0.15)).frame(width: 8)
            Text(name)
                .font(.system(size: 15, weight: .bold, design: .serif))
                .foregroundStyle(.white)
                .lineLimit(5)
                .padding(.leading, 18)
                .padding([.top, .trailing], 12)
        }
    }
}
