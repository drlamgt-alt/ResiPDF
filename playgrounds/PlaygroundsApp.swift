import SwiftUI
import PDFKit

// Punto de entrada de la versión para Swift Playgrounds (iPad).
// Playgrounds no permite declarar tipos de documento, así que la app empieza en la biblioteca
// («Seguir leyendo» con portadas + cuadernos). Los PDF se abren desde ahí y las marcas se
// guardan en el MISMO archivo al cerrar el libro o al salir de la app.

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

struct PlaygroundsHome: View {
    @EnvironmentObject private var store: SettingsStore
    @State private var demo: OpenedBook?
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            NotebookLibraryView()
                .navigationTitle("ResiPDF")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            demo = OpenedBook(document: DemoContent.makeDocument(), name: "Apendicitis aguda", url: nil)
                        } label: {
                            Label("Capítulo de ejemplo", systemImage: "sparkles")
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showSettings = true } label: { Label("Preferencias", systemImage: "gearshape") }
                    }
                }
        }
        .fullScreenCover(item: $demo) { book in
            BookEditorCover(book: book) { demo = nil }
                .environmentObject(store)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView().environmentObject(store)
        }
    }
}
