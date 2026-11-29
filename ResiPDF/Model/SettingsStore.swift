import SwiftUI
import Combine

/// Acción asignable al doble toque / apretón del Apple Pencil.
enum PencilAction: String, Codable, CaseIterable, Identifiable {
    case toggleStyle, quickPalette, handPalette, previousTool, eraser, nextPreset, none

    var id: String { rawValue }

    var label: String {
        switch self {
        case .toggleStyle: return "Resaltar ↔ Subrayar (mismo color)"
        case .quickPalette: return "Abrir colores junto al lápiz"
        case .handPalette: return "Colores para la otra mano"
        case .previousTool: return "Volver a la herramienta anterior"
        case .eraser: return "Borrador ↔ herramienta actual"
        case .nextPreset: return "Siguiente color"
        case .none: return "Nada"
        }
    }
}

enum ButtonSize: String, Codable, CaseIterable, Identifiable {
    case compact, normal, large, thumb
    var id: String { rawValue }
    var points: CGFloat {
        switch self {
        case .compact: return 30
        case .normal: return 36
        case .large: return 44
        case .thumb: return 52
        }
    }
    var label: String {
        switch self {
        case .compact: return "Compacto"
        case .normal: return "Normal"
        case .large: return "Grande"
        case .thumb: return "Pulgar"
        }
    }
}

/// Borde de la pantalla donde se pega el dock de colores.
enum DockEdge: String, Codable, CaseIterable, Identifiable {
    case bottom, left, right, top
    var id: String { rawValue }
    var isVertical: Bool { self == .left || self == .right }
    var label: String {
        switch self {
        case .bottom: return "Abajo"
        case .left: return "Izquierda"
        case .right: return "Derecha"
        case .top: return "Arriba"
        }
    }
}

/// Tono de la página del PDF al leer.
enum PageTone: String, Codable, CaseIterable, Identifiable {
    case auto, day, sepia, night
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: return "Automático"
        case .day: return "Día"
        case .sepia: return "Sepia"
        case .night: return "Noche"
        }
    }
    var symbol: String {
        switch self {
        case .auto: return "circle.lefthalf.filled"
        case .day: return "sun.max"
        case .sepia: return "cup.and.saucer"
        case .night: return "moon.stars"
        }
    }
}

/// Apariencia de la app (barras, menús, cuaderno).
enum AppAppearance: String, Codable, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: return "Como el iPad"
        case .light: return "Clara"
        case .dark: return "Oscura"
        }
    }
    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum ReadingMode: String, Codable, CaseIterable, Identifiable {
    case continuous, paged
    var id: String { rawValue }
    var label: String {
        switch self {
        case .continuous: return "Continuo"
        case .paged: return "Página a página"
        }
    }
}

/// Forma de la flecha.
enum ArrowKind: String, Codable, CaseIterable, Identifiable {
    case single, double, line, dashed, curved
    var id: String { rawValue }
    var label: String {
        switch self {
        case .single: return "Flecha"
        case .double: return "Flecha doble"
        case .line: return "Línea"
        case .dashed: return "Flecha punteada"
        case .curved: return "Flecha curva (sigue tu trazo)"
        }
    }
    var symbol: String {
        switch self {
        case .single: return "arrow.up.right"
        case .double: return "arrow.up.left.and.arrow.down.right"
        case .line: return "line.diagonal"
        case .dashed: return "arrow.right.to.line.compact"
        case .curved: return "arrow.turn.up.right"
        }
    }
}

/// Mano con la que escribes: los controles rápidos salen del lado de la OTRA mano.
enum WritingHand: String, Codable, CaseIterable, Identifiable {
    case right, left
    var id: String { rawValue }
    var label: String { self == .right ? "Derecha" : "Izquierda" }
    /// Borde donde conviene poner los colores (el de la mano libre).
    var freeEdge: DockEdge { self == .right ? .left : .right }
}

/// Herramientas del dock (además de los colores). Se eligen, se quitan y se ordenan en Preferencias.
enum DockTool: String, Codable, CaseIterable, Identifiable {
    case mode, tags, tools, shapes, chapter, eraser, undo, redo
    var id: String { rawValue }
    static let defaultOrder: [DockTool] = [.mode, .tags, .shapes, .chapter, .tools, .eraser, .undo, .redo]
    var label: String {
        switch self {
        case .mode: return "Solo resaltar / solo subrayar"
        case .tags: return "Etiquetas"
        case .tools: return "Herramientas (flechas, íconos, notas…)"
        case .shapes: return "Formas a mano (círculo, cuadrado, línea)"
        case .chapter: return "Marcar inicio de capítulo"
        case .eraser: return "Borrador"
        case .undo: return "Deshacer"
        case .redo: return "Rehacer"
        }
    }
    var symbol: String {
        switch self {
        case .mode: return "highlighter"
        case .tags: return "tag"
        case .tools: return "ellipsis.circle"
        case .shapes: return "scribble.variable"
        case .chapter: return "bookmark"
        case .eraser: return "eraser"
        case .undo: return "arrow.uturn.backward"
        case .redo: return "arrow.uturn.forward"
        }
    }
}

struct AppSettings: Codable, Equatable {
    var profiles: [PresetProfile] = PresetProfile.builtIn
    var activeProfileID: UUID?
    var dockEdge: DockEdge = .bottom
    var dockOffset: Double = 0.5
    var buttonSize: ButtonSize = .normal
    var highlightOpacity: Double = 0.45
    var penWidth: Double = 2.0
    var fingerDrawing: Bool = false
    var doubleTap: PencilAction = .toggleStyle
    var squeeze: PencilAction = .quickPalette
    var pencilHover: Bool = true
    var springLoaded: Bool = true
    var autoReturn: Bool = true
    var twoFingerUndo: Bool = true
    var stamps: [String] = AppSettings.defaultStamps
    var currentStamp: String = "Q"
    var tags: [String] = AppSettings.defaultTags
    /// Forma de la flecha (simple, doble, línea, punteada, curva).
    var arrowKind: ArrowKind = .single
    var autoTagBar: Bool = true
    var readingMode: ReadingMode = .continuous
    /// Mantener el dedo quieto sobre la página abre la rueda de colores bajo el dedo.
    var fingerRing: Bool = true
    /// La barra que aparece tras marcar muestra los colores para cambiarlo con un toque.
    var quickRecolor: Bool = true
    /// Automático = noche cuando el iPad está en modo oscuro.
    var pageTone: PageTone = .auto
    var appearance: AppAppearance = .system
    var writingHand: WritingHand = .right
    /// Dejar el Pencil quieto sobre la página abre los colores del lado de la otra mano.
    var pencilHoldPalette: Bool = true
    /// Herramientas visibles en el dock, en orden (las que faltan están ocultas).
    var dockTools: [DockTool] = DockTool.defaultOrder
    /// Versión de la lista del dock (para añadir herramientas nuevas una sola vez).
    var dockToolsVersion = 2

    init() {
        activeProfileID = profiles.first?.id
    }

    /// Etiquetas que se ponen DESPUÉS de marcar (hasta 3 por marca).
    static let defaultTags = ["Pregunta de examen", "Memorizar", "Buscar más información",
                              "Complicaciones", "Dosis", "Ideas"]
    /// Etiquetas de versiones anteriores que ahora son colores (se quitan una sola vez).
    static let legacyTags: Set<String> = ["Dx", "Tx", "Cx", "Qx", "Clasificación", "Anatomía", "Fisiología",
                                          "Histología", "Farmacología", "Fisiopato", "Epidemio"]
    static let maxTagsPerMark = 3

    static let defaultStamps = ["Q", "❗", "⭐", "❓", "✔︎", "⚠️", "💊", "🔪", "📌", "🩸", "🧠", "❤️"]

    /// Pasa las etiquetas antiguas a las nuevas, conservando las que creaste tú.
    static func migrateTags(_ tags: [String]) -> [String] {
        guard !tags.contains("Pregunta de examen") else { return tags }
        let custom = tags.filter { !legacyTags.contains($0) && !defaultTags.contains($0) }
        return defaultTags + custom
    }

    // MARK: Patrón activo

    var activeIndex: Int {
        profiles.firstIndex { $0.id == activeProfileID } ?? 0
    }

    var activeProfile: PresetProfile {
        profiles.isEmpty ? PresetProfile(name: "Mi patrón", presets: []) : profiles[activeIndex]
    }

    /// Marcadores del patrón activo (lectura y escritura).
    var presets: [MarkPreset] {
        get { activeProfile.presets }
        set {
            if profiles.isEmpty {
                profiles = [PresetProfile(name: "Mi patrón", presets: newValue)]
            } else {
                profiles[activeIndex].presets = newValue
            }
        }
    }

    var activeProfileName: String {
        get { activeProfile.name }
        set { if !profiles.isEmpty { profiles[activeIndex].name = newValue } }
    }

    // MARK: Codable tolerante (las opciones nuevas no borran las guardadas)

    enum CodingKeys: String, CodingKey {
        case profiles, activeProfileID, dockEdge, dockOffset, buttonSize, highlightOpacity, penWidth,
             fingerDrawing, doubleTap, squeeze, pencilHover, springLoaded, autoReturn, twoFingerUndo,
             stamps, currentStamp, tags, autoTagBar, readingMode, fingerRing, quickRecolor, pageTone, appearance,
             writingHand, pencilHoldPalette, arrowKind, dockTools, dockToolsVersion
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            let decoded: T? = (try? c.decodeIfPresent(T.self, forKey: key)) ?? nil
            return decoded ?? fallback
        }
        profiles = value(.profiles, d.profiles)
        activeProfileID = value(.activeProfileID, d.activeProfileID)
        dockEdge = value(.dockEdge, d.dockEdge)
        dockOffset = value(.dockOffset, d.dockOffset)
        buttonSize = value(.buttonSize, d.buttonSize)
        highlightOpacity = value(.highlightOpacity, d.highlightOpacity)
        penWidth = value(.penWidth, d.penWidth)
        fingerDrawing = value(.fingerDrawing, d.fingerDrawing)
        doubleTap = value(.doubleTap, d.doubleTap)
        squeeze = value(.squeeze, d.squeeze)
        pencilHover = value(.pencilHover, d.pencilHover)
        springLoaded = value(.springLoaded, d.springLoaded)
        autoReturn = value(.autoReturn, d.autoReturn)
        twoFingerUndo = value(.twoFingerUndo, d.twoFingerUndo)
        stamps = value(.stamps, d.stamps)
        currentStamp = value(.currentStamp, d.currentStamp)
        tags = AppSettings.migrateTags(value(.tags, d.tags))
        for s in AppSettings.defaultStamps where !stamps.contains(s) { stamps.append(s) }
        arrowKind = value(.arrowKind, d.arrowKind)
        autoTagBar = value(.autoTagBar, d.autoTagBar)
        readingMode = value(.readingMode, d.readingMode)
        fingerRing = value(.fingerRing, d.fingerRing)
        quickRecolor = value(.quickRecolor, d.quickRecolor)
        pageTone = value(.pageTone, d.pageTone)
        appearance = value(.appearance, d.appearance)
        writingHand = value(.writingHand, d.writingHand)
        pencilHoldPalette = value(.pencilHoldPalette, d.pencilHoldPalette)
        dockTools = value(.dockTools, d.dockTools)
        // Herramientas nuevas (formas y capítulo): aparecen una vez; si las quitas, no vuelven.
        dockToolsVersion = value(.dockToolsVersion, 1)
        if dockToolsVersion < 2 {
            let at = (dockTools.firstIndex(of: .tools) ?? dockTools.count)
            for t in [DockTool.chapter, .shapes] where !dockTools.contains(t) { dockTools.insert(t, at: at) }
            dockToolsVersion = 2
        }
        if profiles.isEmpty { profiles = d.profiles }
        // Las 5 configuraciones nuevas sustituyen a los patrones antiguos (una sola vez).
        PresetProfile.migrate(&profiles, active: &activeProfileID)
    }
}

/// Lo que se comparte entre tus dispositivos: tu sistema de colores y etiquetas.
/// La posición del dock, el tamaño de botones o el Pencil se quedan en cada iPad
/// (un iPad mini y un iPad Pro no se usan igual).
struct SyncedSettings: Codable, Equatable {
    var profiles: [PresetProfile]
    var activeProfileID: UUID?
    var tags: [String]
    var stamps: [String]
    var currentStamp: String

    init(_ s: AppSettings) {
        profiles = s.profiles
        activeProfileID = s.activeProfileID
        tags = s.tags
        stamps = s.stamps
        currentStamp = s.currentStamp
    }

    func apply(to s: inout AppSettings) {
        if !profiles.isEmpty { s.profiles = profiles }
        s.activeProfileID = profiles.contains { $0.id == activeProfileID } ? activeProfileID : s.profiles.first?.id
        // Si otro iPad aún tiene los patrones antiguos, también se actualizan.
        PresetProfile.migrate(&s.profiles, active: &s.activeProfileID)
        s.tags = AppSettings.migrateTags(tags)
        if !stamps.isEmpty { s.stamps = stamps }
        s.currentStamp = s.stamps.contains(currentStamp) ? currentStamp : s.stamps[0]
    }
}

/// Archivo `ajustes.json` de la carpeta de sincronización.
private struct SettingsFile: Codable {
    var modified: Date
    var settings: SyncedSettings
}

/// Preferencias globales (valen para todos los PDF). Se guardan en el iPad y, si hay carpeta
/// de sincronización, los colores, patrones y etiquetas también allí.
final class SettingsStore: ObservableObject {
    private static let key = "ResiPDF.settings.v3"
    private static let modifiedKey = "ResiPDF.settings.modificado"

    @Published var settings: AppSettings {
        didSet {
            save()
            if !applyingRemote, SyncedSettings(oldValue) != SyncedSettings(settings) {
                localModified = Date()
                schedulePush()
            }
        }
    }

    private var applyingRemote = false
    private var pushWork: DispatchWorkItem?
    private var knownRemoteDate: Date?
    private var bag: Set<AnyCancellable> = []
    private let io = DispatchQueue(label: "ResiPDF.ajustes.io", qos: .utility)

    /// Cuándo cambiaste por última vez los colores en este iPad.
    private var localModified: Date {
        get { UserDefaults.standard.object(forKey: Self.modifiedKey) as? Date ?? .distantPast }
        set { UserDefaults.standard.set(newValue, forKey: Self.modifiedKey) }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = saved
        } else {
            settings = AppSettings()
        }
        guard !ProcessInfo.processInfo.arguments.contains("-demo") else { return }
        SyncFolder.shared.$pulse.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncWithFolder() }
            .store(in: &bag)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    // MARK: - Sincronización

    /// Compara con `ajustes.json`: gana la versión más reciente.
    /// Al conectar una carpeta que ya tiene ajustes (de otro iPad), ganan los de la carpeta.
    func syncWithFolder() {
        let sync = SyncFolder.shared
        guard let url = sync.settingsURL else { return }
        let preferRemote = sync.consumeJustConnected()
        guard let date = CoordinatedFile.modificationDate(url) else {
            pushNow()   // la carpeta aún no tiene ajustes: sube los de este iPad
            return
        }
        if !preferRemote, let known = knownRemoteDate, abs(date.timeIntervalSince(known)) < 0.5 { return }
        io.async { [weak self] in
            let file = CoordinatedFile.read(url).flatMap { try? Self.decoder.decode(SettingsFile.self, from: $0) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.knownRemoteDate = date
                guard let file else { return }
                let local = SyncedSettings(self.settings)
                if file.settings == local { return }
                if preferRemote || file.modified > self.localModified {
                    self.applyingRemote = true
                    var s = self.settings
                    file.settings.apply(to: &s)
                    self.settings = s
                    self.applyingRemote = false
                    self.localModified = file.modified
                } else {
                    self.pushNow()
                }
            }
        }
    }

    private func schedulePush() {
        guard SyncFolder.shared.settingsURL != nil else { return }
        pushWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.pushNow() }
        pushWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
    }

    private func pushNow() {
        pushWork?.cancel()
        guard let url = SyncFolder.shared.settingsURL else { return }
        let file = SettingsFile(modified: localModified == .distantPast ? Date() : localModified,
                                settings: SyncedSettings(settings))
        guard let data = try? Self.encoder.encode(file) else { return }
        do {
            try CoordinatedFile.write(data, to: url)
            knownRemoteDate = CoordinatedFile.modificationDate(url)
        } catch {
            print("No se pudieron guardar los ajustes en la carpeta: \(error)")
        }
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    func preset(id: UUID) -> MarkPreset? {
        settings.presets.first { $0.id == id }
    }

    /// Marcador del patrón activo cuyo color es más parecido.
    func nearestPreset(to color: UIColor?) -> MarkPreset? {
        guard let color else { return nil }
        let best = settings.presets.min { $0.color.rgbDistance(to: color) < $1.color.rgbDistance(to: color) }
        guard let best, best.color.rgbDistance(to: color) < 0.25 else { return nil }
        return best
    }

    /// Limpia un texto para usarlo como etiqueta.
    static func sanitizeTag(_ text: String) -> String {
        text.replacingOccurrences(of: "|", with: "")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "#", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
