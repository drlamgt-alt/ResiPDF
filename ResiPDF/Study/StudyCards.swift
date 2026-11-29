import Foundation

/// Una tarjeta de repaso hecha a partir de una marca del libro.
struct Flashcard: Identifiable, Hashable {
    /// El mismo id que la marca (así el repaso se recuerda aunque vuelvas a abrir el libro).
    let id: String
    let action: ReviewAction?
    let topic: String
    let pageIndex: Int
    let hex: String
    let tags: [String]
    /// Lo que ves primero (la frase con un hueco, o la consigna).
    let front: String
    /// Lo que tenías que recordar.
    let answer: String
    /// La frase completa del libro (se muestra al voltear la tarjeta).
    let back: String
    /// Materia (anatomía, fisiología…), para repasar por materia.
    var subjectID: String = Subjects.general.id
    /// Tarjeta de imagen (tapas): figura y rectángulos [x, y, ancho, alto] de 0 a 1; `target` es la tapa a adivinar.
    var imageFile: String? = nil
    var rects: [[Double]] = []
    var target: Int? = nil
}

/// Tarjetas, repaso espaciado (tipo Anki / SM-2) y estadísticas de estudio.
enum StudyCards {
    /// Tu respuesta al voltear la tarjeta.
    enum Grade: Int, CaseIterable, Identifiable {
        case again, hard, good, easy
        var id: Int { rawValue }
        var label: String {
            switch self {
            case .again: return "Otra vez"
            case .hard: return "Difícil"
            case .good: return "Bien"
            case .easy: return "Fácil"
            }
        }
    }

    static let blank = "▁▁▁▁▁"
    /// Tarjetas nuevas que se agregan a cada repaso como máximo.
    static let newPerSession = 20
    /// Con tantas tarjetas atrasadas se pausan las nuevas (plan de rescate).
    static let rescueThreshold = 80

    // MARK: - Crear tarjetas

    /// Acciones que se convierten en tarjeta (las dudas y los sellos no).
    /// Todos los colores, excepto «No entendí».
    static let cardActions: Set<ReviewAction> = [.question, .memorize, .summary, .connect, .research]

    static func cards(for notebook: Notebook) -> [Flashcard] {
        let marks = notebook.studyMarks
        return pairCards(marks, bookDefault: notebook.subject)
            + marks.compactMap { card(from: $0, bookDefault: notebook.subject) }
            + bankCards(notebook.bank)
            + occlusionCards(notebook.occlusions)
    }

    /// Cada tapa sobre una figura es una tarjeta: se tapa esa y se ven las demás («ocultar una, adivinar una»).
    static func occlusionCards(_ images: [OcclusionImage]) -> [Flashcard] {
        images.flatMap { img in
            img.maskIDs.indices.map { i in
                Flashcard(id: "occ-" + img.maskIDs[i], action: .memorize, topic: img.topic,
                          pageIndex: img.pageIndex, hex: "#B8A77A", tags: ["Imagen"],
                          front: "¿Qué hay bajo la tapa marcada?",
                          answer: "Mira la imagen destapada", back: "Mira la imagen destapada",
                          imageFile: img.file, rects: img.rects, target: i)
            }
        }
    }

    /// Las preguntas del banco (y los errores) que tienen respuesta también son tarjetas.
    static func bankCards(_ bank: [BankQuestion]) -> [Flashcard] {
        bank.filter { !$0.deleted && !$0.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .map { q in
                var back = q.answer
                if q.isError, !q.reason.isEmpty { back += "\n\nMotivo del error: \(q.reason)" }
                if !q.citation.isEmpty { back += "\nFuente: \(q.citation)" }
                let topic = q.topic.isEmpty ? (q.isError ? "Mis errores" : "Banco de preguntas") : q.topic
                return Flashcard(id: "banco-" + q.id, action: .question, topic: topic,
                                 pageIndex: q.pageIndex ?? 0, hex: q.isError ? "#E5484D" : "#7C5CFC",
                                 tags: q.isError ? ["Error"] : [], front: q.question,
                                 answer: q.answer, back: back)
            }
    }

    /// Acción con la que se hace la tarjeta: la del color, o la de una etiqueta
    /// («Pregunta de examen», «Memorizar»…) si el color no da tarjeta.
    static func cardAction(of mark: StudyMark) -> ReviewAction? {
        let fromTags = mark.tags.compactMap(ReviewAction.fromTag)
        if let q = fromTags.first(where: { $0 == .question || $0 == .memorize }) { return q }
        if let a = mark.action, cardActions.contains(a) { return a }
        return fromTags.first { cardActions.contains($0) }
    }

    /// Tarjetas «pregunta → concepto»: lo RESALTADO es la pregunta y lo SUBRAYADO cerca es el concepto.
    /// Frente: lo resaltado. Respuesta: el concepto subrayado más cercano (misma página).
    static func pairCards(_ marks: [StudyMark], bookDefault: String? = nil) -> [Flashcard] {
        let byPage = Dictionary(grouping: marks, by: \.pageIndex)
        var out: [Flashcard] = []
        for (_, pageMarks) in byPage {
            let concepts = pageMarks.filter { $0.kind == "Subrayado" && $0.text.count >= 2 }
            let ideas = pageMarks.filter { $0.kind == "Resaltado" && $0.text.count >= 8 }
            for concept in concepts {
                // La idea más cercana por debajo (o en el mismo renglón), a menos de ~10 renglones.
                let candidates = ideas.filter { concept.y - $0.y > -14 && concept.y - $0.y < 160 }
                guard let idea = candidates.min(by: { abs(concept.y - $0.y) < abs(concept.y - $1.y) }) else { continue }
                let term = concept.text.trimmingCharacters(in: .whitespacesAndNewlines)
                var answer = idea.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if answer.count > 420 { answer = String(answer.prefix(420)) + "…" }
                out.append(Flashcard(id: "par-" + concept.id, action: .question, topic: concept.topic,
                                     pageIndex: concept.pageIndex, hex: idea.hex,
                                     tags: Array(Set(concept.tags + idea.tags)).sorted(),
                                     front: "«\(answer)»\n¿A qué concepto corresponde?",
                                     answer: term,
                                     back: idea.context.isEmpty ? answer : idea.context,
                                     subjectID: Subjects.classify(concept, bookDefault: bookDefault).id))
            }
        }
        return out.sorted { $0.pageIndex < $1.pageIndex }
    }

    static func card(from mark: StudyMark, bookDefault: String? = nil) -> Flashcard? {
        guard let action = cardAction(of: mark) else { return nil }
        let text = mark.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2 else { return nil }
        let context = mark.context.trimmingCharacters(in: .whitespacesAndNewlines)

        var front: String
        var answer = text
        let back = context.isEmpty ? text : context

        if context.count >= text.count + 12,
           let r = context.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) {
            // Frase del libro con un hueco donde estaba lo que marcaste.
            front = context.replacingCharacters(in: r, with: blank)
        } else if let r = text.range(of: #"\d+([.,]\d+)?\s*(%|mg|g|ml|cm|mm|h|años|días)?"#, options: .regularExpression) {
            // Cifra, dosis o criterio: se esconde el número.
            answer = String(text[r])
            front = text.replacingCharacters(in: r, with: blank)
        } else {
            front = action == .question
                ? "Pregunta de examen: ¿qué sabes de «\(text)»?"
                : "Explica con tus palabras: «\(text)»"
        }
        if front.count > 420 { front = String(front.prefix(420)) + "…" }
        return Flashcard(id: mark.id, action: action, topic: mark.topic, pageIndex: mark.pageIndex,
                         hex: mark.hex, tags: mark.tags, front: front, answer: answer, back: back,
                         subjectID: Subjects.classify(mark, bookDefault: bookDefault).id)
    }

    // MARK: - Qué toca hoy

    static func due(in notebook: Notebook, now: Date = Date()) -> [Flashcard] {
        let all = cards(for: notebook)
        var due: [(Flashcard, Date)] = []
        var fresh: [Flashcard] = []
        for c in all {
            if let s = notebook.cards[c.id] {
                if s.due <= now { due.append((c, s.due)) }
            } else {
                fresh.append(c)
            }
        }
        // Primero lo atrasado; de lo nuevo, primero las preguntas de examen.
        let rank: (Flashcard) -> Int = { $0.action == .question ? 0 : ($0.action == .memorize ? 1 : 2) }
        let newOnes = fresh.sorted { rank($0) == rank($1) ? $0.pageIndex < $1.pageIndex : rank($0) < rank($1) }
        // Plan de rescate: si tienes muchas atrasadas, no se agregan nuevas hasta ponerte al día.
        let newLimit = due.count >= rescueThreshold ? 0 : (due.count >= rescueThreshold / 2 ? newPerSession / 4 : newPerSession)
        return due.sorted { $0.1 < $1.1 }.map(\.0) + newOnes.prefix(newLimit)
    }

    static func dueCount(in notebook: Notebook, now: Date = Date()) -> Int {
        due(in: notebook, now: now).count
    }

    // MARK: - Repaso espaciado

    /// FSRS (por defecto) o SM-2 (el clásico de Anki), según Preferencias.
    static let fsrsKey = "Bisturi.fsrs"
    static var useFSRS: Bool { UserDefaults.standard.object(forKey: fsrsKey) as? Bool ?? true }

    static func schedule(_ old: CardState, _ grade: Grade, now: Date = Date()) -> CardState {
        useFSRS ? FSRS.schedule(old, grade, now: now) : scheduleSM2(old, grade, now: now)
    }

    static func scheduleSM2(_ old: CardState, _ grade: Grade, now: Date = Date()) -> CardState {
        var s = old
        s.last = now
        let cal = Calendar.current
        switch grade {
        case .again:
            s.lapses += 1
            s.reps = 0
            s.interval = 0
            s.ease = max(1.3, s.ease - 0.2)
            s.due = now.addingTimeInterval(10 * 60)
            return s
        case .hard:
            s.interval = max(1, Int((Double(max(s.interval, 1)) * 1.2).rounded()))
            s.ease = max(1.3, s.ease - 0.15)
        case .good:
            s.interval = s.reps == 0 ? 1 : (s.reps == 1 ? 3 : Int((Double(s.interval) * s.ease).rounded()))
            s.reps += 1
        case .easy:
            s.interval = s.reps == 0 ? 4 : Int((Double(max(s.interval, 1)) * s.ease * 1.3).rounded())
            s.ease += 0.15
            s.reps += 1
        }
        s.interval = min(s.interval, 365)
        let today = cal.startOfDay(for: now)
        s.due = cal.date(byAdding: .day, value: s.interval, to: today) ?? now
        return s
    }

    /// «10 min», «1 d», «2 sem», «3 m»: cuándo volverás a ver la tarjeta.
    static func preview(_ old: CardState, _ grade: Grade, now: Date = Date()) -> String {
        let next = schedule(old, grade, now: now)
        if grade == .again { return "10 min" }
        let d = next.interval
        if d < 14 { return "\(d) d" }
        if d < 60 { return "\(d / 7) sem" }
        return "\(d / 30) m"
    }

    // MARK: - Estadísticas

    static func dayKey(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func mergedLog(_ notebooks: [Notebook]) -> [String: Int] {
        var all: [String: Int] = [:]
        for nb in notebooks { for (k, v) in nb.studyLog { all[k, default: 0] += v } }
        return all
    }

    /// Días seguidos estudiando (si hoy aún no estudias, cuenta hasta ayer).
    /// Los días de guardia sin estudio no rompen la racha (tampoco suman).
    static func streak(_ log: [String: Int], now: Date = Date(), guardDays: Set<String> = StudyPlan.guardDays) -> Int {
        let cal = Calendar.current
        var day = cal.startOfDay(for: now)
        if (log[dayKey(day)] ?? 0) == 0 {
            day = cal.date(byAdding: .day, value: -1, to: day) ?? day
        }
        var n = 0
        var steps = 0
        while steps < 3650 {
            let key = dayKey(day)
            if (log[key] ?? 0) > 0 {
                n += 1
            } else if !guardDays.contains(key) {
                break
            }
            day = cal.date(byAdding: .day, value: -1, to: day) ?? day
            steps += 1
        }
        return n
    }

    /// Tarjetas repasadas en los últimos 7 días (de más antiguo a hoy).
    static func lastWeek(_ log: [String: Int], now: Date = Date()) -> [(label: String, count: Int, isToday: Bool)] {
        let cal = Calendar.current
        let letters = ["D", "L", "M", "M", "J", "V", "S"]
        return (0..<7).reversed().map { back in
            let day = cal.date(byAdding: .day, value: -back, to: cal.startOfDay(for: now)) ?? now
            let weekday = cal.component(.weekday, from: day)
            return (letters[(weekday - 1) % 7], log[dayKey(day)] ?? 0, back == 0)
        }
    }

    struct WeakTopic: Identifiable {
        let topic: String
        let book: String
        let lapses: Int
        var id: String { book + "|" + topic }
    }

    /// Temas donde más fallas (más «Otra vez»).
    static func weakTopics(_ notebooks: [Notebook], limit: Int = 3) -> [WeakTopic] {
        var result: [WeakTopic] = []
        for nb in notebooks {
            var byTopic: [String: Int] = [:]
            for m in nb.studyMarks {
                if let s = nb.cards[m.id], s.lapses > 0 { byTopic[m.topic, default: 0] += s.lapses }
            }
            for (t, n) in byTopic { result.append(WeakTopic(topic: t, book: nb.bookTitle, lapses: n)) }
        }
        return Array(result.sorted { $0.lapses > $1.lapses }.prefix(limit))
    }
}
