import Foundation

/// FSRS-4.5 (Free Spaced Repetition Scheduler): el algoritmo moderno de Anki.
/// Con la misma retención (90 %) pide 20–30 % menos repasos que SM-2 y no cae en el «ease hell».
/// Usa los pesos por defecto publicados; las tarjetas que venían de SM-2 se convierten solas.
enum FSRS {
    static let w: [Double] = [0.4872, 1.4003, 3.7145, 13.8206, 5.1618, 1.2298, 0.8975, 0.031, 1.6474,
                              0.1367, 1.0461, 2.1072, 0.0793, 0.3246, 1.587, 0.2272, 2.8755]
    static let decay = -0.5
    static let factor = 19.0 / 81.0
    /// Recuerdo buscado al momento del repaso.
    static let retention = 0.9

    private static func g(_ grade: StudyCards.Grade) -> Double { Double(grade.rawValue + 1) }   // 1…4

    static func initialStability(_ grade: StudyCards.Grade) -> Double { w[grade.rawValue] }

    static func initialDifficulty(_ grade: StudyCards.Grade) -> Double {
        clampD(w[4] - (g(grade) - 3) * w[5])
    }

    private static func clampD(_ d: Double) -> Double { min(10, max(1, d)) }

    static func retrievability(elapsed t: Double, stability s: Double) -> Double {
        pow(1 + factor * t / max(s, 0.01), decay)
    }

    static func interval(for s: Double) -> Int {
        let i = s / factor * (pow(retention, 1 / decay) - 1)
        return min(365, max(1, Int(i.rounded())))
    }

    static func schedule(_ old: CardState, _ grade: StudyCards.Grade, now: Date = Date()) -> CardState {
        var c = old
        let cal = Calendar.current
        let isNew = old.reps == 0 && old.lapses == 0 && old.last == nil
        var s: Double
        var d: Double
        if isNew {
            s = initialStability(grade)
            d = initialDifficulty(grade)
        } else {
            // Tarjeta de SM-2 sin datos FSRS: se estima a partir de su intervalo y su facilidad.
            let s0 = old.stability ?? Double(max(old.interval, 1))
            let d0 = old.difficulty ?? clampD(11 - (old.ease - 1.3) * 5)
            let elapsed = max(0, now.timeIntervalSince(old.last ?? now) / 86_400)
            let r = retrievability(elapsed: elapsed, stability: s0)
            // Dificultad nueva con reversión a la media.
            let dPrime = d0 - w[6] * (g(grade) - 3)
            d = clampD(w[7] * initialDifficulty(.good) + (1 - w[7]) * dPrime)
            if grade == .again {
                s = w[11] * pow(d, -w[12]) * (pow(s0 + 1, w[13]) - 1) * exp(w[14] * (1 - r))
                s = min(s, s0)
            } else {
                let hard = grade == .hard ? w[15] : 1
                let easy = grade == .easy ? w[16] : 1
                s = s0 * (exp(w[8]) * (11 - d) * pow(s0, -w[9]) * (exp(w[10] * (1 - r)) - 1) * hard * easy + 1)
            }
        }
        c.stability = s
        c.difficulty = d
        c.last = now
        c.ease = max(1.3, 3.0 - (d - 1) * 0.15)   // solo informativo (y por si vuelves a SM-2)
        if grade == .again {
            c.lapses += isNew ? 0 : 1
            c.reps = 0
            c.interval = 0
            c.due = now.addingTimeInterval(10 * 60)
            return c
        }
        c.reps += 1
        c.interval = interval(for: s)
        c.due = cal.date(byAdding: .day, value: c.interval, to: cal.startOfDay(for: now)) ?? now
        return c
    }
}
