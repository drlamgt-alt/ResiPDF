import SwiftUI
import PDFKit

enum Tool: Hashable {
    case navigate
    case preset(UUID)
    case pen, arrow, circle, note, stamp, mask, eraser, crop
    /// Lápiz de formas: círculos, cuadrados y líneas a mano alzada que se enderezan solos.
    case shapes
    /// Marca dónde empieza un capítulo (toca el título o pásale el Pencil por encima).
    case chapter
}

struct NoteRequest: Identifiable {
    let id = UUID()
    var initialText: String
    var isEditing: Bool
    let onSave: (String) -> Void
    let onDelete: () -> Void
}

/// Petición para etiquetar (Dx, Tx, Cx…) la marca recién hecha.
struct TagRequest: Identifiable {
    let id = UUID()
    let groupID: String
    /// Punto en coordenadas de la vista PDF donde mostrar la barra.
    let point: CGPoint
    /// Rectángulo de la marca en la vista: el panel sale ENCIMA para que se vea lo marcado.
    var anchor: CGRect = .null
    var tags: [String]
    let apply: ([String]) -> Void
    /// Marcador con el que se hizo (para resaltarlo en la barra).
    var presetID: UUID? = nil
    /// Cambia el color/estilo de la marca recién hecha con un toque.
    var recolor: ((MarkPreset) -> Void)? = nil
    /// Borra la marca recién hecha.
    var delete: (() -> Void)? = nil
}

/// Ir a una marca concreta del libro (desde las dudas, ideas y preguntas del cuaderno).
struct RevealRequest: Identifiable, Equatable {
    let id = UUID()
    let pageIndex: Int
    let text: String
    let y: Double
}

/// Estado del editor de un documento (herramienta activa, color, avisos, página).
final class EditorState: ObservableObject {
    @Published var tool: Tool = .navigate
    @Published var currentHex: String = "#FFC94D"
    @Published var toast: String?
    @Published var noteRequest: NoteRequest?
    /// Punto (coordenadas de la vista PDF) donde mostrar la rueda de colores junto al lápiz.
    @Published var quickPalettePoint: CGPoint?
    /// Dónde está el dedo mientras se desliza sobre la rueda (mantener pulsado con el dedo).
    @Published var ringPointer: CGPoint?
    @Published var tagRequest: TagRequest?
    /// Columna grande de colores en el lado de la mano libre (Pencil quieto o acción del Pencil).
    @Published var handPaletteVisible = false
    @Published var dockCollapsed = false
    /// Solo resaltar o solo subrayar, con el MISMO color. El doble toque del Pencil alterna.
    /// Resaltado = la idea; subrayado = el concepto (las tarjetas los emparejan).
    @Published var markMode: MarkStyle = .highlight
    var styleSwap: Bool { markMode == .underline }
    /// Marca a la que hay que llevar la vista (desde el cuaderno). Se ilumina un momento.
    @Published var revealRequest: RevealRequest?
    @Published var currentPageIndex = 0
    @Published var currentPageIsFavorite = false
    /// Aumenta cada vez que cambian las anotaciones (para refrescar listas).
    @Published var annotationsVersion = 0

    /// Última marca hecha: el botón de etiquetas del dock la etiqueta.
    var lastTagTarget: TagRequest?
    private(set) var previousTool: Tool = .navigate
    /// Última posición del Pencil, para abrir la rueda de colores ahí.
    var lastPencilPoint: CGPoint?
    weak var pdfView: PDFView?
    /// Lo asigna el motor de anotación.
    var toggleFavorite: (() -> Void)?
    /// Recibe cada figura recortada del PDF (imagen e índice de página) para el cuaderno.
    var onFigure: ((UIImage, Int) -> Void)?
    /// Texto seleccionado que quieres investigar (texto, dónde, página, frase completa).
    var onResearch: ((String, ResearchEngine, Int, String) -> Void)?
    /// Toque con la herramienta «Capítulo»: página, altura y el renglón tocado (título sugerido).
    var onChapter: ((Int, Double, String) -> Void)?
    private var toastWork: DispatchWorkItem?

    func select(_ newTool: Tool, store: SettingsStore, announce: Bool = true) {
        if newTool != tool { previousTool = tool }
        tool = newTool
        let message: String
        switch newTool {
        case .preset(let id):
            guard let p = store.preset(id: id) else { return }
            currentHex = p.hex
            message = "\(p.name) · \(p.action.destination)"
        case .navigate: message = "Navegar (el Pencil no anota)"
        case .pen: message = "Lápiz libre"
        case .arrow: message = store.settings.arrowKind.label
        case .circle: message = "Círculo"
        case .note: message = "Comentario: toca donde quieras"
        case .stamp: message = "Sello «\(store.settings.currentStamp)»: toca para colocar"
        case .mask: message = "Tapa: arrastra sobre lo que quieras ocultar"
        case .eraser: message = "Borrador"
        case .crop: message = "Recortar: enmarca la figura con el Pencil"
        case .shapes: message = "Formas: dibuja un círculo, un cuadrado o una línea y se endereza sola"
        case .chapter: message = "Capítulo: toca el título donde empieza (o pásale el Pencil por encima)"
        }
        if announce { showToast(message) }
    }

    func perform(_ action: PencilAction, store: SettingsStore) {
        switch action {
        case .none:
            break
        case .toggleStyle:
            toggleStyle(store: store)
        case .handPalette:
            withAnimation(.spring(response: 0.3)) { handPaletteVisible.toggle() }
        case .quickPalette:
            if quickPalettePoint != nil {
                quickPalettePoint = nil
            } else {
                let fallback = pdfView.map { CGPoint(x: $0.bounds.midX, y: $0.bounds.midY) } ?? CGPoint(x: 300, y: 300)
                quickPalettePoint = lastPencilPoint ?? fallback
            }
        case .previousTool:
            select(previousTool, store: store)
        case .eraser:
            select(tool == .eraser ? previousTool : .eraser, store: store)
        case .nextPreset:
            let presets = store.settings.presets
            guard !presets.isEmpty else { return }
            var idx = 0
            if case .preset(let id) = tool, let i = presets.firstIndex(where: { $0.id == id }) {
                idx = (i + 1) % presets.count
            }
            select(.preset(presets[idx].id), store: store)
        }
    }

    /// Estilo con el que se marca de verdad (teniendo en cuenta el doble toque).
    func effectiveStyle(of preset: MarkPreset) -> MarkStyle {
        switch preset.style {
        case .highlight, .underline: return markMode
        default: return preset.style
        }
    }

    func toggleStyle(store: SettingsStore) {
        setMarkMode(markMode == .highlight ? .underline : .highlight, store: store)
    }

    /// Solo resaltar / solo subrayar.
    func setMarkMode(_ mode: MarkStyle, store: SettingsStore) {
        if case .preset = tool {} else { selectFirstPreset(store: store) }
        markMode = mode
        UISelectionFeedbackGenerator().selectionChanged()
        let what = mode == .underline ? "Solo subrayar (el concepto)" : "Solo resaltar (la idea)"
        if case .preset(let id) = tool, let p = store.preset(id: id) {
            showToast("\(what) · \(p.name)")
        } else {
            showToast(what)
        }
    }

    /// Lleva la vista a una marca del libro y la ilumina (desde el cuaderno).
    func reveal(pageIndex: Int, text: String, y: Double) {
        revealRequest = RevealRequest(pageIndex: pageIndex, text: text, y: y)
    }

    /// Tras una flecha, círculo, sello o comentario, vuelve al marcador que se estaba usando.
    func finishOneShot(store: SettingsStore) {
        guard store.settings.autoReturn, case .preset = previousTool else { return }
        select(previousTool, store: store, announce: false)
    }

    func selectFirstPreset(store: SettingsStore) {
        if let first = store.settings.presets.first {
            select(.preset(first.id), store: store)
        }
    }

    func showToast(_ text: String) {
        toast = text
        toastWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            withAnimation { self?.toast = nil }
        }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    func go(to page: PDFPage) {
        pdfView?.go(to: page)
    }

    func go(to selection: PDFSelection) {
        guard let view = pdfView else { return }
        view.go(to: selection)
        view.highlightedSelections = [selection]
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak view] in
            view?.highlightedSelections = nil
        }
    }

    func setAllMasks(revealed: Bool) {
        guard let pdf = pdfView?.document else { return }
        MaskStyle.setAll(in: pdf, revealed: revealed)
        showToast(revealed ? "Tapas destapadas" : "Tapas cubiertas: a evaluarte")
    }
}
