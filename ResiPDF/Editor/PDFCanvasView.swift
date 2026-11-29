import SwiftUI
import PDFKit

/// PDFView con «Preguntar a ChatGPT / Gemini / Buscar en Google» en el menú del texto seleccionado.
final class ResiPDFView: PDFView {
    var onResearch: ((String, ResearchEngine, Int, String) -> Void)?

    private var selectedText: String? {
        guard let t = currentSelection?.string?
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !t.isEmpty, t.count <= 500 else { return nil }
        return t
    }

    private func research(_ engine: ResearchEngine) {
        guard let text = selectedText, let sel = currentSelection else { return }
        let page = sel.pages.first.flatMap { document?.index(for: $0) } ?? 0
        var contextText = ""
        if let copy = sel.copy() as? PDFSelection {
            copy.extendForLineBoundaries()
            contextText = copy.string?.replacingOccurrences(of: "\n", with: " ") ?? ""
        }
        onResearch?(text, engine, page, contextText)
    }

    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard builder.system == .context, selectedText != nil else { return }
        let items = ResearchEngine.allCases.map { engine in
            UIAction(title: engine == .google ? "Buscar en Google" : "Preguntar a \(engine.rawValue)",
                     image: UIImage(systemName: engine.symbol)) { [weak self] _ in self?.research(engine) }
        }
        builder.insertChild(UIMenu(title: "Investigar", image: UIImage(systemName: "sparkle.magnifyingglass"),
                                   options: .displayInline, children: items), atStartOfMenu: .root)
    }
}

/// Envuelve PDFView (UIKit) para SwiftUI.
struct PDFCanvasView: UIViewRepresentable {
    let document: PDFDocument
    @ObservedObject var editor: EditorState
    @ObservedObject var store: SettingsStore
    var undoManager: UndoManager?

    func makeCoordinator() -> AnnotationController {
        AnnotationController()
    }

    func makeUIView(context: Context) -> PDFView {
        let view = ResiPDFView()
        view.onResearch = { [weak editor] text, engine, page, contextText in
            editor?.onResearch?(text, engine, page, contextText)
        }
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.autoScales = true
        view.pageShadowsEnabled = true
        view.backgroundColor = .systemGroupedBackground
        view.document = document
        Self.applyReadingMode(store.settings.readingMode, to: view)

        let controller = context.coordinator
        controller.editor = editor
        controller.store = store
        controller.undoManager = undoManager
        controller.attach(to: view)
        editor.pdfView = view
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        let controller = context.coordinator
        controller.editor = editor
        controller.store = store
        controller.undoManager = undoManager
        if view.document !== document { view.document = document }
        Self.applyReadingMode(store.settings.readingMode, to: view)
        controller.applyInputMode()
    }

    static func applyReadingMode(_ mode: ReadingMode, to view: PDFView) {
        switch mode {
        case .continuous:
            guard view.isUsingPageViewController || view.displayMode != .singlePageContinuous else { return }
            view.usePageViewController(false, withViewOptions: nil)
            view.displayMode = .singlePageContinuous
            view.displayDirection = .vertical
        case .paged:
            guard !view.isUsingPageViewController else { return }
            view.displayMode = .singlePage
            view.displayDirection = .horizontal
            view.usePageViewController(true, withViewOptions: nil)
        }
        view.autoScales = true
    }
}
