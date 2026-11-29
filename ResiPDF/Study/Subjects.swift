import SwiftUI

/// Materias de medicina. Cada marca se clasifica sola (por el tema del índice y sus etiquetas)
/// y en el cuaderno aparece un apartado por materia con lo más importante y preguntas guía.
struct Subject: Identifiable, Hashable {
    let id: String
    let name: String
    let symbol: String
    let hex: String
    /// Qué es lo más importante dominar en esta materia.
    let focus: String
    /// Palabras que identifican la materia en el tema o en las etiquetas.
    let keywords: [String]
    /// Preguntas guía. «%@» se reemplaza por lo que marcaste.
    let questions: [String]

    var color: Color { Color(UIColor(hex: hex)) }

    func questions(for text: String) -> [String] {
        let t = text.count > 70 ? String(text.prefix(70)) + "…" : text
        return questions.map { $0.replacingOccurrences(of: "%@", with: t) }
    }
}

enum Subjects {
    static let all: [Subject] = [
        Subject(id: "anatomia", name: "Anatomía", symbol: "figure.stand", hex: "#E0605E",
                focus: "Ubicación, relaciones, irrigación, inervación, drenaje linfático y correlación clínica (qué pasa si se lesiona).",
                keywords: ["anatom", "irrigaci", "inervaci", "relaciones", "arteria", "vena ", "nervio", "ligamento", "músculo", "triángulo"],
                questions: ["¿Dónde está «%@» y con qué estructuras se relaciona?",
                            "¿Qué lo irriga, lo inerva y dónde drena su linfa?",
                            "¿Qué pasa si se lesiona «%@» en una cirugía?"]),
        Subject(id: "fisiologia", name: "Fisiología", symbol: "waveform.path.ecg", hex: "#3B82F6",
                focus: "El mecanismo paso a paso, qué lo regula, los valores normales y qué pasa cuando falla.",
                keywords: ["fisiolog", "regulaci", "mecanismo normal", "homeost", "secreci", "potencial"],
                questions: ["Explica paso a paso cómo funciona «%@».",
                            "¿Qué lo aumenta y qué lo disminuye?",
                            "¿Qué pasa en el cuerpo si «%@» falla?"]),
        Subject(id: "histologia", name: "Histología", symbol: "circle.hexagongrid", hex: "#C2477E",
                focus: "Tipo de tejido y de epitelio, células que lo forman, cómo se ve al microscopio y cómo su forma explica su función.",
                keywords: ["histolog", "epitelio", "tejido", "célula", "mucosa", "submucosa", "glándula", "microscop"],
                questions: ["¿Qué tejido y epitelio tiene «%@» y qué células lo forman?",
                            "¿Cómo lo reconocerías en una laminilla?",
                            "¿Cómo explica su estructura su función?"]),
        Subject(id: "bioquimica", name: "Bioquímica", symbol: "atom", hex: "#8B5CF6",
                focus: "Vías metabólicas, enzimas clave y su regulación, y enfermedades cuando fallan.",
                keywords: ["bioqu", "enzima", "vía ", "metabol", "síntesis", "glucól", "lípid"],
                questions: ["¿En qué vía participa «%@» y cuál es su paso limitante?",
                            "¿Qué la activa o la inhibe?",
                            "¿Qué enfermedad aparece si falla?"]),
        Subject(id: "farmacologia", name: "Farmacología", symbol: "pills", hex: "#14B8A6",
                focus: "Mecanismo de acción, indicaciones, dosis, efectos adversos, contraindicaciones e interacciones.",
                keywords: ["farmac", "fármaco", "dosis", "antibiót", "mg", "efecto adverso", "contraindica"],
                questions: ["¿Cuál es el mecanismo de acción de «%@»?",
                            "¿Indicaciones y dosis habituales?",
                            "¿Efectos adversos y contraindicaciones principales?"]),
        Subject(id: "fisiopatologia", name: "Fisiopatología", symbol: "bolt.heart", hex: "#F97316",
                focus: "Causa → mecanismo → manifestación: por qué aparece cada signo y síntoma.",
                keywords: ["fisiopat", "patogen", "etiolog", "obstrucci", "isquemia", "inflamaci", "causa"],
                questions: ["¿Cuál es la causa y el mecanismo de «%@»?",
                            "¿Cómo explica ese mecanismo los signos y síntomas?",
                            "¿Qué pasa si no se trata?"]),
        Subject(id: "microbiologia", name: "Microbiología", symbol: "allergens", hex: "#65A30D",
                focus: "Agente, transmisión, factores de virulencia, diagnóstico de laboratorio y tratamiento.",
                keywords: ["microbi", "bacteri", "infecci", "virus", "germen", "cultivo", "gram"],
                questions: ["¿Qué agente causa «%@» y cómo se transmite?",
                            "¿Cómo se confirma en el laboratorio?",
                            "¿Cuál es el tratamiento de elección?"]),
        Subject(id: "epidemiologia", name: "Epidemiología", symbol: "chart.bar.xaxis", hex: "#0EA5E9",
                focus: "Frecuencia (incidencia y prevalencia), grupos y factores de riesgo, y las cifras que hay que saber exactas.",
                keywords: ["epidem", "incidencia", "prevalencia", "frecuen", "riesgo", "mortalidad", "%"],
                questions: ["¿Qué tan frecuente es «%@» y en quién?",
                            "¿Qué factores de riesgo tiene?",
                            "¿Qué cifra exacta hay que memorizar?"]),
        Subject(id: "clinica", name: "Clínica y diagnóstico", symbol: "stethoscope", hex: "#6366F1",
                focus: "Cuadro clínico, signos clave, diagnóstico diferencial, escalas y el estudio que pides primero.",
                keywords: ["clínic", "cuadro", "diagnós", "signo", "síntoma", "exploraci", "escala", "estudio", "ecograf", "tomograf"],
                questions: ["¿Cómo se presenta «%@»?",
                            "¿Con qué lo confundirías (diferenciales)?",
                            "¿Qué estudio pides primero y por qué?"]),
        Subject(id: "cirugia", name: "Cirugía y tratamiento", symbol: "cross.case", hex: "#DC2626",
                focus: "Indicaciones, técnica y pasos clave, complicaciones y cómo prevenirlas, y manejo posoperatorio.",
                keywords: ["cirug", "quirúrg", "técnica", "tratamiento", "apendicectom", "laparosc", "complicaci", "posoperat"],
                questions: ["¿Cuándo está indicada la cirugía en «%@»?",
                            "¿Cuáles son los pasos clave de la técnica?",
                            "¿Qué complicaciones tiene y cómo las evitas?"]),
    ]

    static let general = Subject(id: "general", name: "General", symbol: "book", hex: "#64748B",
                                 focus: "Ideas principales y lo que te preguntarían en el examen.",
                                 keywords: [],
                                 questions: ["Explica «%@» con tus palabras, como a un compañero.",
                                             "¿Por qué es importante «%@»?"])

    static func subject(id: String?) -> Subject? {
        guard let id else { return nil }
        return all.first { $0.id == id } ?? (id == general.id ? general : nil)
    }

    /// Materia de una marca: primero sus etiquetas, luego el tema del índice,
    /// luego la materia del libro, y si no, «General».
    static func classify(_ mark: StudyMark, bookDefault: String? = nil) -> Subject {
        // El color manda (Anatomía, Farmacología, Epidemiología…); luego etiquetas y tema.
        if let s = match(mark.group.lowercased()) { return s }
        let tags = mark.tags.joined(separator: " ").lowercased()
        if let s = match(tags) { return s }
        if let s = match(mark.topic.lowercased()) { return s }
        if let s = subject(id: bookDefault) { return s }
        return general
    }

    private static func match(_ text: String) -> Subject? {
        guard !text.isEmpty else { return nil }
        // Gana la palabra que aparece primero («Anatomía quirúrgica» = Anatomía).
        var best: (Subject, String.Index)?
        for s in all {
            for k in s.keywords {
                if let r = text.range(of: k, options: [.diacriticInsensitive]),
                   best == nil || r.lowerBound < best!.1 {
                    best = (s, r.lowerBound)
                }
            }
        }
        return best?.0
    }
}

/// Fuentes para investigar más sobre lo que marcaste.
enum Sources {
    struct Source: Identifiable {
        let id: String
        let name: String
        let symbol: String
        let detail: String
        let url: (String) -> URL?
    }

    private static func q(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s
    }

    static let all: [Source] = [
        Source(id: "statpearls", name: "StatPearls (NCBI)", symbol: "books.vertical",
               detail: "Revisiones médicas gratis y actualizadas") {
            URL(string: "https://www.ncbi.nlm.nih.gov/books/?term=\(q($0))+StatPearls")
        },
        Source(id: "pubmed", name: "PubMed", symbol: "doc.text.magnifyingglass",
               detail: "Artículos científicos") {
            URL(string: "https://pubmed.ncbi.nlm.nih.gov/?term=\(q($0))")
        },
        Source(id: "scholar", name: "Google Académico", symbol: "graduationcap",
               detail: "Artículos y guías en español e inglés") {
            URL(string: "https://scholar.google.com/scholar?q=\(q($0))")
        },
        Source(id: "radiopaedia", name: "Radiopaedia", symbol: "rays",
               detail: "Imagen: radiografía, TAC y ecografía") {
            URL(string: "https://radiopaedia.org/search?q=\(q($0))")
        },
        Source(id: "kenhub", name: "Kenhub / TeachMeAnatomy", symbol: "figure.stand",
               detail: "Anatomía con ilustraciones") {
            URL(string: "https://www.google.com/search?q=\(q($0))+site%3Akenhub.com+OR+site%3Ateachmeanatomy.info")
        },
        Source(id: "wikipedia", name: "Wikipedia", symbol: "globe",
               detail: "Repaso rápido de un concepto") {
            URL(string: "https://es.wikipedia.org/w/index.php?search=\(q($0))")
        },
        Source(id: "youtube", name: "YouTube", symbol: "play.rectangle",
               detail: "Videos y técnicas quirúrgicas") {
            URL(string: "https://www.youtube.com/results?search_query=\(q($0))")
        },
        Source(id: "websurg", name: "WebSurg (IRCAD)", symbol: "video.badge.checkmark",
               detail: "Videos de cirugía revisados por expertos") {
            URL(string: "https://www.google.com/search?q=\(q($0))+site%3Awebsurg.com")
        },
    ]
}

/// Menú «Investigar en…» para cualquier texto marcado.
struct SourcesMenu<Label: View>: View {
    let query: String
    /// Preguntar a ChatGPT / Gemini / Google (la investigación queda en el anexo F).
    var onAsk: ((ResearchEngine) -> Void)? = nil
    @ViewBuilder var label: () -> Label

    var body: some View {
        Menu {
            if let onAsk {
                Section("Preguntar (queda en el anexo F · Investigaciones)") {
                    ForEach(ResearchEngine.allCases) { engine in
                        Button { onAsk(engine) } label: {
                            SwiftUI.Label(engine == .google ? "Buscar en Google" : "Preguntar a \(engine.rawValue)",
                                          systemImage: engine.symbol)
                        }
                    }
                }
            }
            Section("Investigar «\(query.count > 40 ? String(query.prefix(40)) + "…" : query)» en") {
                ForEach(Sources.all) { source in
                    if let url = source.url(query) {
                        Link(destination: url) {
                            SwiftUI.Label {
                                Text(source.name)
                                Text(source.detail)
                            } icon: {
                                Image(systemName: source.symbol)
                            }
                        }
                    }
                }
            }
        } label: {
            label()
        }
    }
}
