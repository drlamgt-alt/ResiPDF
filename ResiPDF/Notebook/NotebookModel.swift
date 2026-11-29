import UIKit

/// Plantilla de una hoja del cuaderno.
enum PaperStyle: String, Codable, CaseIterable, Identifiable {
    case cornell, onePage, feynman, clinicalCase, anatomy, qa, lined, grid, dotted, blank

    var id: String { rawValue }

    var label: String {
        switch self {
        case .cornell: return "Cornell"
        case .onePage: return "Resumen de 1 página"
        case .feynman: return "Técnica Feynman"
        case .anatomy: return "Ficha anatómica"
        case .clinicalCase: return "Caso clínico"
        case .qa: return "Preguntas y respuestas"
        case .lined: return "Rayado"
        case .grid: return "Cuadrícula"
        case .dotted: return "Puntos"
        case .blank: return "En blanco"
        }
    }

    var symbol: String {
        switch self {
        case .cornell: return "rectangle.split.3x1"
        case .onePage: return "doc.text.below.ecg"
        case .feynman: return "person.wave.2"
        case .anatomy: return "figure.stand"
        case .clinicalCase: return "stethoscope"
        case .qa: return "questionmark.square.dashed"
        case .lined: return "line.3.horizontal"
        case .grid: return "squareshape.split.3x3"
        case .dotted: return "circle.grid.3x3"
        case .blank: return "doc"
        }
    }

    /// Para qué sirve (se muestra al elegir plantilla).
    var hint: String {
        switch self {
        case .cornell: return "Notas, preguntas clave y resumen"
        case .onePage: return "Todo el tema en una hoja para el repaso final"
        case .feynman: return "Explícalo simple y descubre lo que no sabes"
        case .anatomy: return "Ubicación, relaciones, irrigación, inervación"
        case .clinicalCase: return "Paciente, Dx, Tx y complicaciones"
        case .qa: return "Autoevaluación: tapa la respuesta"
        case .lined: return "Apuntes libres"
        case .grid: return "Esquemas y tablas"
        case .dotted: return "Mapas y diagramas"
        case .blank: return "Dibujos y anatomía"
        }
    }
}

/// Color del papel.
enum PaperTint: String, Codable, CaseIterable, Identifiable {
    case white, cream, blue, green, gray, night

    var id: String { rawValue }

    var label: String {
        switch self {
        case .white: return "Blanco"
        case .cream: return "Crema"
        case .blue: return "Azul suave"
        case .green: return "Verde suave"
        case .gray: return "Gris claro"
        case .night: return "Noche"
        }
    }

    var color: UIColor {
        switch self {
        case .white: return .white
        case .cream: return UIColor(red: 0.992, green: 0.972, blue: 0.918, alpha: 1)
        case .blue: return UIColor(red: 0.937, green: 0.957, blue: 0.992, alpha: 1)
        case .green: return UIColor(red: 0.937, green: 0.976, blue: 0.945, alpha: 1)
        case .gray: return UIColor(white: 0.95, alpha: 1)
        case .night: return UIColor(red: 0.11, green: 0.12, blue: 0.15, alpha: 1)
        }
    }

    /// Papel oscuro: la tinta del Pencil se muestra clara (PencilKit la adapta sola).
    var isDark: Bool { self == .night }
}

/// Imagen colocada sobre una hoja (coordenadas de la hoja, en puntos).
struct NotebookImage: Codable, Identifiable, Hashable {
    var id = UUID()
    var file: String
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    var sourcePage: Int?

    var frame: CGRect {
        get { CGRect(x: x, y: y, width: width, height: height) }
        set {
            x = newValue.origin.x
            y = newValue.origin.y
            width = newValue.width
            height = newValue.height
        }
    }
}

/// Una hoja del cuaderno: papel, trazos del Pencil (PencilKit) e imágenes.
struct NotebookPage: Codable, Identifiable {
    var id = UUID()
    var title: String
    var paper: PaperStyle
    var tint: PaperTint = .white
    /// Hoja propia importada (archivo de «Plantillas»). Si está, se dibuja en lugar del papel.
    var template: String?
    var drawing = Data()
    var images: [NotebookImage] = []
    var created = Date()
    /// Cuántas veces la cambió cada dispositivo (reloj vectorial). Sirve para unir sin perder
    /// nada lo que escribiste sin conexión en dos dispositivos a la vez.
    var versions: [String: Int] = [:]

    init(title: String, paper: PaperStyle, tint: PaperTint = .white) {
        self.title = title
        self.paper = paper
        self.tint = tint
    }

    enum CodingKeys: String, CodingKey { case id, title, paper, tint, template, drawing, images, created, versions }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? "Hoja"
        paper = (try? c.decodeIfPresent(PaperStyle.self, forKey: .paper)) ?? .lined
        tint = (try? c.decodeIfPresent(PaperTint.self, forKey: .tint)) ?? .white
        template = try? c.decodeIfPresent(String.self, forKey: .template)
        drawing = try c.decodeIfPresent(Data.self, forKey: .drawing) ?? Data()
        images = (try? c.decodeIfPresent([NotebookImage].self, forKey: .images)) ?? []
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date()
        versions = (try? c.decodeIfPresent([String: Int].self, forKey: .versions)) ?? [:]
    }
}

extension NotebookPage: Equatable {
    /// Mismo contenido (sin contar el reloj de versiones).
    static func == (a: NotebookPage, b: NotebookPage) -> Bool {
        a.id == b.id && a.title == b.title && a.paper == b.paper && a.tint == b.tint &&
            a.template == b.template && a.drawing == b.drawing && a.images == b.images
    }
}

/// Figura recortada del PDF (va al Anexo C).
struct NotebookFigure: Codable, Identifiable, Hashable {
    var id = UUID()
    var file: String
    var sourcePage: Int
    var caption: String
    var created = Date()
}

/// Copia de una marca del libro guardada en el cuaderno. Así la guía de estudio y los anexos
/// se ven también sin abrir el PDF (en «Cuadernos» y en tus otros dispositivos).
struct StudyMark: Codable, Hashable, Identifiable {
    var id: String
    var pageIndex: Int
    var action: ReviewAction?
    var group: String
    var kind: String
    var text: String
    var hex: String
    var tags: [String]
    /// Tema del libro al que pertenece (capítulo o sección del índice).
    var topic: String
    /// Frase completa del libro donde está la marca (para las tarjetas de repaso).
    var context: String = ""
    /// Altura en la página (coordenadas PDF, mayor = más arriba). Ordena las marcas como en el libro.
    var y: Double = 0
    /// Quién la hizo (grupos de estudio). Vacío = tú.
    var author: String = ""
    /// PDF de donde viene (en una carpeta de estudio hay varios). Vacío = el libro del cuaderno.
    var source: String = ""
    /// Capítulo (el que marcaste con el botón «Capítulo» o, si no hay, el del índice del PDF).
    var chapter: String = ""

    /// Nombre del capítulo para agrupar (el marcado a mano o el del índice).
    var chapterName: String {
        if !chapter.isEmpty { return chapter }
        return topic.components(separatedBy: " › ").first ?? topic
    }
    /// Clave del capítulo para elegir qué estudiar (incluye el PDF en las carpetas de estudio).
    var chapterKey: String { StudyScope.chapterKey(source: source, chapter: chapterName) }
    /// Subrayado (el concepto) o resaltado (la pregunta).
    var isUnderline: Bool { kind.lowercased().contains("underline") || kind.lowercased().contains("subray") }

    var color: UIColor { UIColor(hex: hex) }
    var displayText: String { text.isEmpty ? "(\(kind.lowercased()))" : text }
}

extension StudyMark {
    enum CodingKeys: String, CodingKey {
        case id, pageIndex, action, group, kind, text, hex, tags, topic, context, y, author, source, chapter
    }

    /// Tolerante: las marcas guardadas por versiones anteriores siguen leyéndose.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        pageIndex = try c.decodeIfPresent(Int.self, forKey: .pageIndex) ?? 0
        action = try? c.decodeIfPresent(ReviewAction.self, forKey: .action)
        group = try c.decodeIfPresent(String.self, forKey: .group) ?? ""
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? ""
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        hex = try c.decodeIfPresent(String.self, forKey: .hex) ?? "#9B7BEA"
        tags = (try? c.decodeIfPresent([String].self, forKey: .tags)) ?? []
        topic = try c.decodeIfPresent(String.self, forKey: .topic) ?? ""
        context = try c.decodeIfPresent(String.self, forKey: .context) ?? ""
        y = try c.decodeIfPresent(Double.self, forKey: .y) ?? 0
        author = (try? c.decodeIfPresent(String.self, forKey: .author)) ?? ""
        source = (try? c.decodeIfPresent(String.self, forKey: .source)) ?? ""
        chapter = (try? c.decodeIfPresent(String.self, forKey: .chapter)) ?? ""
    }
}

/// Estado de repaso espaciado de una tarjeta (algoritmo tipo Anki / SM-2).
struct CardState: Codable, Hashable {
    var ease: Double = 2.5
    /// Días hasta el próximo repaso.
    var interval: Int = 0
    var reps: Int = 0
    var lapses: Int = 0
    var due: Date = .distantPast
    var last: Date?
    /// FSRS: estabilidad (días hasta bajar al 90 % de recuerdo) y dificultad (1–10).
    var stability: Double?
    var difficulty: Double?
}

/// Cuaderno de un libro.
struct Notebook: Codable {
    var bookTitle: String
    var pages: [NotebookPage]
    var figures: [NotebookFigure] = []
    var marks: [StudyMark] = []
    /// Marcas que ya repasaste (por id).
    var reviewed: Set<String> = []
    /// Repaso espaciado: estado de cada tarjeta (por id de marca).
    var cards: [String: CardState] = [:]
    /// Tarjetas repasadas por día («2026-11-28»: 14). Sirve para la racha y las estadísticas.
    var studyLog: [String: Int] = [:]
    /// Materia principal del libro (id de `Subjects`). Se usa cuando una marca no dice la suya.
    var subject: String?
    var coverHex: String = "#3B6FD9"
    var created = Date()
    var modified = Date()
    /// Hojas borradas (id → versiones que tenía al borrarla). Así un dispositivo que aún no
    /// sabía del borrado no la «revive», pero si la editó después, no se pierde.
    var deletedPages: [String: [String: Int]] = [:]
    /// Figuras borradas (id).
    var deletedFigures: Set<String> = []
    /// Banco de preguntas del grupo (cada uno añade y vota las más probables de examen).
    var bank: [BankQuestion] = []
    /// Enlace al cuaderno de NotebookLM de este libro o carpeta.
    var notebookLMURL: String?
    /// Lo que trajiste de NotebookLM (resúmenes, guías, notas).
    var lmNotes: [LMNote] = []
    /// Papelera: hojas borradas en los últimos 30 días (se pueden recuperar).
    var trash: [TrashedPage] = []
    /// Figuras con tapas (tarjetas de imagen), una por página del libro.
    var occlusions: [OcclusionImage] = []
    /// Videos anclados a una marca (id de la marca → enlace).
    var markVideos: [String: String] = [:]
    /// Inicios de capítulo que marcaste en el libro (botón «Capítulo»).
    var chapters: [ChapterMark] = []
    /// Investigaciones (F): lo que preguntaste a ChatGPT, Gemini o Google y su respuesta.
    var research: [ResearchNote] = []
    /// Qué estudiar: vacío = todo; si no, los capítulos o PDF elegidos (claves de `StudyScope`).
    var studyScope: [String] = []

    /// Tamaño lógico de cada hoja (proporción A4). Es igual en iPad mini y Pro,
    /// así los trazos se ven idénticos en todos los dispositivos.
    static let pageSize = CGSize(width: 820, height: 1160)

    static let coverColors = ["#3B6FD9", "#C2413A", "#2E8B57", "#7B4FC9", "#D98A1F", "#2F3B4C", "#C2477E", "#1F8A8A"]

    init(bookTitle: String, pages: [NotebookPage]) {
        self.bookTitle = bookTitle
        self.pages = pages
        let sum = bookTitle.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        coverHex = Self.coverColors[sum % Self.coverColors.count]
    }

    enum CodingKeys: String, CodingKey {
        case bookTitle, pages, figures, marks, reviewed, cards, studyLog, subject, coverHex, created, modified,
             deletedPages, deletedFigures, bank, notebookLMURL, lmNotes, trash, occlusions, markVideos,
             chapters, research, studyScope
    }

    /// Tolerante: los cuadernos guardados con versiones anteriores siguen abriéndose.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bookTitle = try c.decode(String.self, forKey: .bookTitle)
        pages = try c.decode([NotebookPage].self, forKey: .pages)
        figures = (try? c.decodeIfPresent([NotebookFigure].self, forKey: .figures)) ?? []
        marks = (try? c.decodeIfPresent([StudyMark].self, forKey: .marks)) ?? []
        reviewed = (try? c.decodeIfPresent(Set<String>.self, forKey: .reviewed)) ?? []
        cards = (try? c.decodeIfPresent([String: CardState].self, forKey: .cards)) ?? [:]
        studyLog = (try? c.decodeIfPresent([String: Int].self, forKey: .studyLog)) ?? [:]
        subject = try? c.decodeIfPresent(String.self, forKey: .subject)
        coverHex = (try? c.decodeIfPresent(String.self, forKey: .coverHex)) ?? "#3B6FD9"
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date()
        modified = try c.decodeIfPresent(Date.self, forKey: .modified) ?? Date()
        deletedPages = (try? c.decodeIfPresent([String: [String: Int]].self, forKey: .deletedPages)) ?? [:]
        deletedFigures = (try? c.decodeIfPresent(Set<String>.self, forKey: .deletedFigures)) ?? []
        bank = (try? c.decodeIfPresent([BankQuestion].self, forKey: .bank)) ?? []
        notebookLMURL = try? c.decodeIfPresent(String.self, forKey: .notebookLMURL)
        lmNotes = (try? c.decodeIfPresent([LMNote].self, forKey: .lmNotes)) ?? []
        trash = (try? c.decodeIfPresent([TrashedPage].self, forKey: .trash)) ?? []
        occlusions = (try? c.decodeIfPresent([OcclusionImage].self, forKey: .occlusions)) ?? []
        markVideos = (try? c.decodeIfPresent([String: String].self, forKey: .markVideos)) ?? [:]
        chapters = (try? c.decodeIfPresent([ChapterMark].self, forKey: .chapters)) ?? []
        research = (try? c.decodeIfPresent([ResearchNote].self, forKey: .research)) ?? []
        studyScope = (try? c.decodeIfPresent([String].self, forKey: .studyScope)) ?? []
    }

    /// Todas las marcas de estudio (sin sellos ni comentarios sueltos), sin importar el alcance.
    var allStudyMarks: [StudyMark] {
        marks.filter { $0.action != nil && $0.action != ReviewAction.none && !$0.group.hasPrefix("Sello") }
    }

    /// Marcas que van a la guía, materias y tarjetas: solo las de los capítulos o PDF elegidos.
    var studyMarks: [StudyMark] {
        let all = allStudyMarks
        guard !studyScope.isEmpty else { return all }
        let scope = Set(studyScope)
        return all.filter { StudyScope.contains(scope, $0) }
    }

    /// Capítulos marcados que siguen vivos, en el orden del libro.
    var liveChapters: [ChapterMark] {
        chapters.filter { !$0.deleted }
            .sorted { ($0.source, $0.pageIndex, -$0.y) < ($1.source, $1.pageIndex, -$1.y) }
    }

    /// Capítulo al que pertenece un punto del libro (el último que empieza antes).
    func chapter(source: String, page: Int, y: Double) -> ChapterMark? {
        liveChapters.last { $0.source == source && ($0.pageIndex < page || ($0.pageIndex == page && $0.y >= y - 4)) }
    }
}

/// Anexos que se llenan solos con las marcas del libro.
enum AnnexKind: String, CaseIterable, Identifiable {
    case questions, memorize, figures, doubts, searchMore, investigations

    var id: String { rawValue }

    var letter: String {
        switch self {
        case .questions: return "A"
        case .memorize: return "B"
        case .figures: return "C"
        case .doubts: return "D"
        case .searchMore: return "E"
        case .investigations: return "F"
        }
    }

    var title: String {
        switch self {
        case .questions: return "Preguntas de examen"
        case .memorize: return "Para memorizar"
        case .figures: return "Figuras"
        case .doubts: return "No entendí"
        case .searchMore: return "Buscar más"
        case .investigations: return "Investigaciones"
        }
    }

    var shortTitle: String {
        switch self {
        case .questions: return "Preguntas"
        case .memorize: return "Memorizar"
        case .figures: return "Figuras"
        case .doubts: return "No entendí"
        case .searchMore: return "Buscar más"
        case .investigations: return "Investigaciones"
        }
    }

    var symbol: String {
        switch self {
        case .questions: return "questionmark.bubble"
        case .memorize: return "brain.head.profile"
        case .figures: return "photo.on.rectangle"
        case .doubts: return "exclamationmark.bubble"
        case .searchMore: return "magnifyingglass"
        case .investigations: return "sparkle.magnifyingglass"
        }
    }

    /// Acción de repaso cuyo color identifica este anexo (para el punto de color del botón).
    var action: ReviewAction? {
        switch self {
        case .questions: return .question
        case .memorize: return .memorize
        case .figures, .investigations: return nil
        case .doubts: return .doubt
        case .searchMore: return .research
        }
    }
}

/// Pregunta del banco del grupo.
struct BankQuestion: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var question: String
    var answer: String = ""
    var pageIndex: Int?
    var author: String
    var created = Date()
    /// Última edición del texto (gana la más reciente al unir).
    var edited = Date()
    /// Quiénes votaron «esta sí viene en el examen».
    var votes: Set<String> = []
    /// Borrada (se guarda para que no reaparezca al unir con otro dispositivo).
    var deleted = false
    /// Marca del libro de la que salió (para ubicarla).
    var markID: String?
    var markText: String?
    var markY: Double?
    /// «pregunta» (banco) o «error» (pregunta que fallaste en un banco externo: TrueLearn, ENARM…).
    var kind: String = "pregunta"
    /// Por qué la fallaste: no lo sabía, leí mal, confundí, lo olvidé.
    var reason: String = ""
    var topic: String = ""
    /// Cita: libro, edición y página (para no estudiar errores).
    var citation: String = ""
    /// Quiénes la marcaron como «dato dudoso».
    var flags: Set<String> = []
    var flagNote: String = ""
    var verified = false
    /// Video del procedimiento (YouTube, WebSurg…).
    var videoURL: String = ""

    var isError: Bool { kind == "error" }
    var isDoubtful: Bool { !flags.isEmpty && !verified }

    init(question: String, answer: String = "", pageIndex: Int? = nil, author: String) {
        self.question = question
        self.answer = answer
        self.pageIndex = pageIndex
        self.author = author
    }

    enum CodingKeys: String, CodingKey {
        case id, question, answer, pageIndex, author, created, edited, votes, deleted, markID, markText, markY,
             kind, reason, topic, citation, flags, flagNote, verified, videoURL
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        question = (try? c.decode(String.self, forKey: .question)) ?? ""
        answer = (try? c.decode(String.self, forKey: .answer)) ?? ""
        pageIndex = try? c.decodeIfPresent(Int.self, forKey: .pageIndex)
        author = (try? c.decode(String.self, forKey: .author)) ?? ""
        created = (try? c.decode(Date.self, forKey: .created)) ?? Date()
        edited = (try? c.decode(Date.self, forKey: .edited)) ?? created
        votes = (try? c.decode(Set<String>.self, forKey: .votes)) ?? []
        deleted = (try? c.decode(Bool.self, forKey: .deleted)) ?? false
        markID = try? c.decodeIfPresent(String.self, forKey: .markID)
        markText = try? c.decodeIfPresent(String.self, forKey: .markText)
        markY = try? c.decodeIfPresent(Double.self, forKey: .markY)
        kind = (try? c.decode(String.self, forKey: .kind)) ?? "pregunta"
        reason = (try? c.decode(String.self, forKey: .reason)) ?? ""
        topic = (try? c.decode(String.self, forKey: .topic)) ?? ""
        citation = (try? c.decode(String.self, forKey: .citation)) ?? ""
        flags = (try? c.decode(Set<String>.self, forKey: .flags)) ?? []
        flagNote = (try? c.decode(String.self, forKey: .flagNote)) ?? ""
        verified = (try? c.decode(Bool.self, forKey: .verified)) ?? false
        videoURL = (try? c.decode(String.self, forKey: .videoURL)) ?? ""
    }
}

/// Algo que trajiste de NotebookLM (resumen, guía, preguntas…), guardado en el cuaderno.
struct LMNote: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var title: String
    var text: String
    var author: String
    var created = Date()
    /// Borrada (se guarda para que no reaparezca al unir con otro dispositivo).
    var deleted = false
}

/// Inicio de un capítulo, marcado a mano en el libro.
struct ChapterMark: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var title: String
    /// PDF (en carpetas de estudio). Vacío = el libro del cuaderno.
    var source: String = ""
    var pageIndex: Int
    /// Altura del título en la página (coordenadas PDF, mayor = más arriba).
    var y: Double
    var created = Date()
    var edited = Date()
    var deleted = false
}

/// Una investigación (anexo F): qué buscaste, dónde y qué respondió.
struct ResearchNote: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var term: String
    var answer: String = ""
    /// ChatGPT, Gemini, Google…
    var engine: String = ""
    var pageIndex: Int?
    var source: String = ""
    var created = Date()
    var edited = Date()
    var deleted = false
}

/// Qué parte del libro estudiar: todo, PDF completos o capítulos sueltos.
enum StudyScope {
    static func chapterKey(source: String, chapter: String) -> String { "cap:" + source + "|" + chapter }
    static func pdfKey(_ source: String) -> String { "pdf:" + source }

    static func contains(_ scope: Set<String>, _ m: StudyMark) -> Bool {
        scope.contains(m.chapterKey) || scope.contains(pdfKey(m.source))
    }
}

/// Hoja en la papelera (30 días).
struct TrashedPage: Codable, Identifiable, Equatable {
    var page: NotebookPage
    var deleted = Date()
    /// Ya se recuperó (se guarda para que otro dispositivo no la vuelva a poner en la papelera).
    var restored = false
    var id: UUID { page.id }

    static let days = 30
    var expired: Bool { deleted < Date().addingTimeInterval(-Double(Self.days) * 86_400) }
}

/// Imagen de una página con sus tapas (para tarjetas de imagen / oclusión).
struct OcclusionImage: Codable, Identifiable, Hashable {
    /// «occ-<página>-<fuente>».
    var id: String
    /// Imagen sin tapas, en la carpeta de figuras del cuaderno.
    var file: String
    var pageIndex: Int
    /// Rectángulos de cada tapa: [x, y, ancho, alto], de 0 a 1, origen arriba a la izquierda.
    var rects: [[Double]]
    /// Nombre de cada tapa en el PDF (id de su tarjeta).
    var maskIDs: [String]
    var topic: String
    var source: String = ""
}
