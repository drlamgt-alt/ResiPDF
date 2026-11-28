import UIKit

/// Estilo de marca que se ajusta al texto (snap) al arrastrar el Pencil.
enum MarkStyle: String, Codable, CaseIterable, Identifiable {
    case highlight, underline, strikeOut, box

    var id: String { rawValue }

    var label: String {
        switch self {
        case .highlight: return "Resaltar"
        case .underline: return "Subrayar"
        case .strikeOut: return "Tachar"
        case .box: return "Recuadro"
        }
    }

    var symbol: String {
        switch self {
        case .highlight: return "highlighter"
        case .underline: return "underline"
        case .strikeOut: return "strikethrough"
        case .box: return "rectangle"
        }
    }
}

/// Qué harás con lo marcado al repasar. Es el corazón del sistema:
/// el color indica una ACCIÓN de estudio, no solo un tema (ver GUIA_ESTUDIO.md).
enum ReviewAction: String, Codable, CaseIterable, Identifiable {
    case summary, question, memorize, connect, doubt, research, none

    var id: String { rawValue }

    var label: String {
        switch self {
        case .summary: return "Idea principal"
        case .question: return "Pregunta de examen"
        case .memorize: return "Memorizar literal"
        case .connect: return "Conexión"
        case .doubt: return "No lo entendí"
        case .research: return "Buscar más"
        case .none: return "Sin acción"
        }
    }

    /// Qué hace la app con este color.
    var destination: String {
        switch self {
        case .summary: return "Va al resumen"
        case .question: return "Se vuelve pregunta"
        case .memorize: return "Se tapa en modo examen"
        case .connect: return "Únelo con una flecha"
        case .doubt: return "Va a la lista de dudas"
        case .research: return "Va a la lista para investigar"
        case .none: return "Solo marca"
        }
    }

    var symbol: String {
        switch self {
        case .summary: return "text.alignleft"
        case .question: return "questionmark.bubble"
        case .memorize: return "brain.head.profile"
        case .connect: return "link"
        case .doubt: return "questionmark.circle"
        case .research: return "magnifyingglass"
        case .none: return "circle.dashed"
        }
    }

    /// Título de la sección al agrupar o exportar.
    var sectionTitle: String {
        switch self {
        case .summary: return "Ideas principales"
        case .question: return "Preguntas de examen"
        case .memorize: return "Para memorizar"
        case .connect: return "Conexiones"
        case .doubt: return "Dudas"
        case .research: return "Buscar más"
        case .none: return "Otras marcas"
        }
    }

    var order: Int { ReviewAction.allCases.firstIndex(of: self) ?? 99 }

    /// Etiquetas que también mandan una marca a una lista (aunque su color sea otro).
    /// Ej.: un resaltado de Anatomía con la etiqueta «Pregunta de examen» va a las preguntas.
    static func fromTag(_ tag: String) -> ReviewAction? {
        let t = tag.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        if t.contains("pregunta") || t == "qx" { return .question }
        if t.contains("memoriz") || t.contains("dosis") { return .memorize }
        if t.contains("buscar") || t.contains("investig") { return .research }
        if t.contains("idea") { return .summary }
        if t.contains("duda") || t.contains("no entend") { return .doubt }
        return nil
    }
}

/// Un marcador: color + estilo + significado + acción de repaso.
struct MarkPreset: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var name: String
    var hex: String
    var style: MarkStyle
    var action: ReviewAction
    /// Qué va con este color, explicado en una frase (se muestra en la leyenda).
    var detail: String
    /// Letra que se ve dentro del círculo (A = Anatomía, F = Farmacología…). Vacía = inicial del nombre.
    /// Si empieza con «sf:» es un símbolo (ej. «sf:questionmark»).
    var letter: String

    var color: UIColor { UIColor(hex: hex) }

    /// Lo que se dibuja dentro del círculo.
    var badge: String {
        let l = letter.trimmingCharacters(in: .whitespaces)
        if !l.isEmpty { return l }
        return name.first.map { String($0).uppercased() } ?? "•"
    }

    /// Símbolo del sistema en lugar de letra (ej. el signo de pregunta de «Buscar más»).
    var badgeSymbol: String? { badge.hasPrefix("sf:") ? String(badge.dropFirst(3)) : nil }

    init(id: UUID = UUID(), name: String, hex: String, style: MarkStyle,
         action: ReviewAction = .none, detail: String = "", letter: String = "") {
        self.id = id
        self.name = name
        self.hex = hex
        self.style = style
        self.action = action
        self.detail = detail
        self.letter = letter
    }

    enum CodingKeys: String, CodingKey { case id, name, hex, style, action, detail, letter }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        name = (try? c.decode(String.self, forKey: .name)) ?? "Marcador"
        hex = (try? c.decode(String.self, forKey: .hex)) ?? "#FFC94D"
        style = (try? c.decode(MarkStyle.self, forKey: .style)) ?? .highlight
        action = (try? c.decode(ReviewAction.self, forKey: .action)) ?? .none
        detail = (try? c.decode(String.self, forKey: .detail)) ?? ""
        letter = (try? c.decode(String.self, forKey: .letter)) ?? ""
    }
}

/// Conjunto de marcadores (un «patrón de colores») para un tipo de libro.
struct PresetProfile: Identifiable, Codable, Equatable, Hashable {
    var id: UUID = UUID()
    var name: String
    var presets: [MarkPreset]
}

extension PresetProfile {
    /// Las 5 configuraciones de colores. Todas tienen los MISMOS apartados (10 + 2 libres),
    /// solo cambian los colores. Todo se puede editar en Preferencias › Colores.
    static var builtIn: [PresetProfile] { [resident, pastel, contrast, colorBlind, night] }

    static let residentName = "Residente de cirugía"
    /// Patrones de versiones anteriores: se sustituyen por los nuevos una sola vez.
    static let legacyNames: Set<String> = [
        "Residente de cirugía (7 colores)", "Estudio activo (5 colores)", "Cirugía por tema (9 colores)",
        "Atlas de anatomía", "Clínico (8 colores)",
    ]

    /// Apartados comunes a las 5 configuraciones.
    private struct Slot {
        let name: String
        let letter: String
        let action: ReviewAction
        let detail: String
    }

    private static let slots: [Slot] = [
        Slot(name: "Conceptos clave", letter: "C", action: .summary,
             detail: "La idea central del párrafo: lo que dirías si te preguntan «¿de qué trata?»."),
        Slot(name: "Epidemiología", letter: "E", action: .summary,
             detail: "Frecuencia, factores de riesgo, edad, sexo y mortalidad."),
        Slot(name: "Anatomía", letter: "A", action: .summary,
             detail: "Relaciones, irrigación, inervación, reparos y planos."),
        Slot(name: "Fisiopatología", letter: "Fp", action: .summary,
             detail: "Por qué pasa: el mecanismo de la enfermedad."),
        Slot(name: "Farmacología", letter: "F", action: .memorize,
             detail: "Fármacos, dosis, vías, efectos adversos e interacciones."),
        Slot(name: "Técnica quirúrgica", letter: "T", action: .summary,
             detail: "Abordaje, pasos, tiempos quirúrgicos y trucos."),
        Slot(name: "Clasificaciones", letter: "Cl", action: .memorize,
             detail: "Escalas, grados y criterios: van al pie de la letra."),
        Slot(name: "Tratamientos", letter: "Tx", action: .summary,
             detail: "Conducta médica y quirúrgica, indicaciones y contraindicaciones."),
        Slot(name: "No entendí", letter: "N", action: .doubt,
             detail: "Para preguntar al adjunto o repasar. Va a la lista de dudas."),
        Slot(name: "Buscar más", letter: "sf:questionmark", action: .research,
             detail: "Para investigar en otras fuentes (StatPearls, PubMed…)."),
        Slot(name: "Color libre 1", letter: "1", action: .summary,
             detail: "Ponle el nombre que quieras (ej. «Dosis de fármacos») en Preferencias › Colores."),
        Slot(name: "Color libre 2", letter: "2", action: .summary,
             detail: "Ponle el nombre que quieras en Preferencias › Colores."),
    ]

    private static func make(_ name: String, _ hexes: [String]) -> PresetProfile {
        PresetProfile(name: name, presets: zip(slots, hexes).map { pair in
            MarkPreset(name: pair.0.name, hex: pair.1, style: .highlight, action: pair.0.action,
                       detail: pair.0.detail, letter: pair.0.letter)
        })
    }

    /// Colores vivos de resaltador.
    static var resident: PresetProfile {
        make(residentName, ["#FFC94D", "#FFB067", "#FF5A5F", "#B9A6FF", "#2EC4B6", "#6FD49A",
                            "#FF9ECF", "#7CC4FF", "#A1A1AA", "#C9A27A", "#9AD34B", "#5B8DEF"])
    }

    /// Tonos suaves, para páginas más limpias.
    static var pastel: PresetProfile {
        make("Pastel suave", ["#FFE08A", "#FFD1A8", "#FFB3B5", "#D9CCFF", "#A8E6DF", "#BDEBCB",
                              "#FFCCE5", "#BFE0FF", "#D4D4D8", "#E3CDB4", "#CDEB9F", "#A9C2F5"])
    }

    /// Colores intensos que se distinguen con mala luz o en libros con fondo gris.
    static var contrast: PresetProfile {
        make("Alto contraste", ["#FFD400", "#FF8C00", "#E10600", "#8A2BE2", "#00A6A6", "#00B140",
                                "#FF1493", "#0077FF", "#6B7280", "#8B5A2B", "#7FBA00", "#1F3FBF"])
    }

    /// Paleta de Okabe-Ito: se distingue con daltonismo rojo-verde.
    static var colorBlind: PresetProfile {
        make("Apto para daltonismo", ["#F0E442", "#E69F00", "#D55E00", "#CC79A7", "#009E73", "#56B4E9",
                                      "#B07AA1", "#0072B2", "#999999", "#8C6D31", "#BCBD22", "#332288"])
    }

    /// Para leer de noche: tonos brillantes que resaltan sobre fondo oscuro.
    static var night: PresetProfile {
        make("Lectura nocturna", ["#FFE066", "#FFA94D", "#FF6B6B", "#C3A6FF", "#38D9A9", "#8CE99A",
                                  "#F783AC", "#74C0FC", "#ADB5BD", "#E0B98A", "#C0EB75", "#91A7FF"])
    }

    /// Cambia los patrones antiguos por las 5 configuraciones nuevas (una sola vez).
    /// Los patrones que creaste tú se conservan.
    static func migrate(_ profiles: inout [PresetProfile], active: inout UUID?) {
        guard !profiles.contains(where: { $0.name == residentName }) else { return }
        profiles.removeAll { legacyNames.contains($0.name) }
        let fresh = builtIn
        profiles.insert(contentsOf: fresh, at: 0)
        active = fresh[0].id
    }
}

extension MarkPreset {
    /// Colores sugeridos: tonos que funcionan como resaltador sin tapar el texto.
    static let swatches: [String] = [
        "#FFC94D", "#B9A6FF", "#FF5A5F", "#6FD49A", "#A1A1AA", "#7CC4FF",
        "#FFB067", "#FF9ECF", "#2EC4B6", "#9AD34B", "#5B8DEF", "#C9A27A",
    ]
}
