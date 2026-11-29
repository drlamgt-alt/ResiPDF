import SwiftUI

/// Una tarjeta dentro de una sesión (puede venir de cualquier cuaderno).
struct StudySessionItem: Identifiable {
    let id = UUID()
    let store: NotebookStore
    let card: Flashcard
}

/// Sesión de repaso (tarjetas que tocan hoy) o examen de práctica (preguntas al azar).
final class StudySession: ObservableObject {
    enum Mode: Hashable, Identifiable {
        case review, exam
        var id: Self { self }
    }

    let mode: Mode
    let stores: [NotebookStore]
    @Published private(set) var queue: [StudySessionItem] = []
    @Published private(set) var index = 0
    @Published var revealed = false
    @Published private(set) var answered = 0
    @Published private(set) var correct = 0
    @Published private(set) var missedTopics: [String: Int] = [:]
    private var requeued: Set<String> = []

    /// Se cortó el repaso por el modo guardia.
    private(set) var cappedForGuard = false

    init(mode: Mode, stores: [NotebookStore], subjectID: String? = nil, examSize: Int = 20, limit: Int? = nil) {
        self.mode = mode
        self.stores = stores
        let keep: (Flashcard) -> Bool = { subjectID == nil || $0.subjectID == subjectID }
        switch mode {
        case .review:
            queue = stores.flatMap { store in
                store.dueCards().filter(keep).map { StudySessionItem(store: store, card: $0) }
            }
            if limit == nil, StudyPlan.isGuardToday, queue.count > StudyPlan.guardCap {
                queue = Array(queue.prefix(StudyPlan.guardCap))
                cappedForGuard = true
            }
        case .exam:
            let all = stores.flatMap { store in
                store.flashcards.filter(keep).map { StudySessionItem(store: store, card: $0) }
            }
            // Prioriza preguntas de examen y lo que más has fallado.
            let weighted = all.shuffled().sorted { a, b in
                weight(a) > weight(b)
            }
            queue = Array(weighted.prefix(examSize)).shuffled()
        }
        if let limit, queue.count > limit { queue = Array(queue.prefix(limit)) }
    }

    private func weight(_ item: StudySessionItem) -> Int {
        let lapses = item.store.cardStates[item.card.id]?.lapses ?? 0
        return (item.card.action == .question ? 2 : 0) + min(lapses, 3) + Int.random(in: 0...2)
    }

    var current: StudySessionItem? { queue.indices.contains(index) ? queue[index] : nil }
    var finished: Bool { index >= queue.count }
    var total: Int { queue.count }

    func reveal() { withAnimation(.snappy) { revealed = true } }

    func grade(_ g: StudyCards.Grade) {
        guard let item = current else { return }
        item.store.grade(item.card.id, g)
        answered += 1
        if g != .again { correct += 1 } else {
            missedTopics[item.card.topic, default: 0] += 1
            // La vuelves a ver al final de esta sesión (una vez).
            if !requeued.contains(item.card.id) {
                requeued.insert(item.card.id)
                queue.append(StudySessionItem(store: item.store, card: item.card))
            }
        }
        advance()
    }

    func exam(correct ok: Bool) {
        guard let item = current else { return }
        item.store.logExamAnswer(item.card.id, correct: ok)
        answered += 1
        topicTotals[item.card.topic, default: 0] += 1
        if ok { correct += 1 } else { missedTopics[item.card.topic, default: 0] += 1 }
        advance()
    }

    /// Preguntas respondidas por tema (informe del simulacro).
    @Published private(set) var topicTotals: [String: Int] = [:]
    let started = Date()
    private(set) var ended: Date?

    /// Se acabó el tiempo del simulacro: lo que no respondiste cuenta como no respondido.
    func finishNow() {
        guard !finished else { return }
        ended = Date()
        withAnimation(.snappy) { index = queue.count }
        saveAll()
    }

    private func advance() {
        withAnimation(.snappy) {
            revealed = false
            index += 1
        }
        if finished { saveAll() }
    }

    func saveAll() { stores.forEach { $0.saveNow() } }
}

/// Pantalla de tarjetas: ves la frase con un hueco, la volteas y dices qué tan bien la sabías.
struct FlashcardsView: View {
    @StateObject private var session: StudySession
    @Environment(\.dismiss) private var dismiss
    /// Solo para las capturas automáticas: muestra la tarjeta ya volteada.
    var startRevealed = false

    private let subjectName: String?

    @AppStorage("Bisturi.voz") private var speakAloud = false
    /// Título propio (ej. «Entre casos»).
    private var customTitle: String?

    /// Simulacro cronometrado: minutos para todo el bloque (nil = sin reloj).
    private var timeLimit: TimeInterval?

    init(mode: StudySession.Mode, stores: [NotebookStore], subjectID: String? = nil, startRevealed: Bool = false,
         limit: Int? = nil, title: String? = nil, timeLimit: TimeInterval? = nil) {
        _session = StateObject(wrappedValue: StudySession(mode: mode, stores: stores, subjectID: subjectID,
                                                          examSize: limit ?? 20, limit: limit))
        customTitle = title
        self.timeLimit = timeLimit
        self.startRevealed = startRevealed
        subjectName = Subjects.subject(id: subjectID)?.name
    }

    private var title: String {
        if let customTitle { return customTitle }
        if session.cappedForGuard { return "Repaso de guardia · \(StudyPlan.guardCap) tarjetas" }
        let base = session.mode == .review ? "Repaso de hoy" : "Examen de práctica"
        return subjectName.map { "\(base) · \($0)" } ?? base
    }

    var body: some View {
        NavigationStack {
            Group {
                if session.queue.isEmpty {
                    emptyState
                } else if session.finished {
                    summary
                } else if let item = session.current {
                    cardScreen(item)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { session.saveAll(); dismiss() }
                }
                if let timeLimit, !session.finished, !session.queue.isEmpty {
                    ToolbarItem(placement: .principal) {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            let left = max(0, timeLimit - context.date.timeIntervalSince(session.started))
                            Label(String(format: "%d:%02d", Int(left) / 60, Int(left) % 60), systemImage: "timer")
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(left < 60 ? Color.red : Color.primary)
                                .onChange(of: left == 0) { _, over in if over { session.finishNow() } }
                        }
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        speakAloud.toggle()
                        if speakAloud { speakCurrent() } else { Speaker.shared.stop() }
                    } label: {
                        Image(systemName: speakAloud ? "speaker.wave.2.fill" : "speaker.slash")
                    }
                    .accessibilityLabel(speakAloud ? "Dejar de leer en voz alta" : "Leer en voz alta")
                }
            }
        }
        .tint(Theme.accent)
        .onAppear {
            if startRevealed { session.revealed = true }
            if speakAloud { speakCurrent() }
        }
        .onChange(of: session.index) { _, _ in if speakAloud { speakCurrent() } }
        .onChange(of: session.revealed) { _, shown in if speakAloud, shown { speakCurrent() } }
        .onDisappear { Speaker.shared.stop() }
    }

    /// Lee la pregunta; si ya está volteada, la respuesta.
    private func speakCurrent() {
        guard let card = session.current?.card else { Speaker.shared.stop(); return }
        if session.revealed {
            Speaker.shared.say("Respuesta: " + card.answer + (card.back != card.answer ? ". " + card.back : ""))
        } else {
            Speaker.shared.say(card.front)
        }
    }

    // MARK: - Tarjeta

    private func cardScreen(_ item: StudySessionItem) -> some View {
        VStack(spacing: 20) {
            VStack(spacing: 6) {
                ProgressView(value: Double(session.index), total: Double(max(session.total, 1)))
                    .tint(Theme.accent)
                HStack {
                    Text("\(session.index + 1) de \(session.total)")
                    Spacer()
                    if session.mode == .exam, session.answered > 0 {
                        Text("Aciertos: \(session.correct) de \(session.answered)")
                    }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }

            ScrollView {
                card(item)
                    .padding(.vertical, 4)
            }
            .scrollBounceBehavior(.basedOnSize)

            controls(item)
        }
        .padding(24)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .id(item.id)
        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                removal: .move(edge: .leading).combined(with: .opacity)))
    }

    private func card(_ item: StudySessionItem) -> some View {
        let color = Color(UIColor(hex: item.card.hex))
        return VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 8) {
                Label(StudyGuide.label(for: item.card.action), systemImage: StudyGuide.symbol(for: item.card.action))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color(UIColor(hex: item.card.hex).darker()))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(color.opacity(0.25)))
                Text(item.card.topic)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }

            Text(item.card.front)
                .font(.title2.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)

            if let file = item.card.imageFile {
                OcclusionCardImage(image: item.store.image(named: file), rects: item.card.rects,
                                   target: item.card.target, revealed: session.revealed)
            } else if session.revealed {
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    Text("RESPUESTA")
                        .font(.caption.weight(.bold))
                        .kerning(1)
                        .foregroundStyle(.secondary)
                    Text(item.card.answer)
                        .font(.title3.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 6).fill(color.opacity(0.3)))
                    if item.card.back != item.card.answer {
                        Text(highlighted(item.card.back, answer: item.card.answer, color: color))
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    SourcesMenu(query: item.card.answer) {
                        Label("Investigar más en otras fuentes", systemImage: "magnifyingglass")
                            .font(.caption.weight(.semibold))
                    }
                    .padding(.top, 4)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            HStack(spacing: 6) {
                Image(systemName: "book.closed")
                Text("\(item.store.bookName) · p. \(item.card.pageIndex + 1)")
                    .lineLimit(1)
            }
            .font(.caption)
            .foregroundStyle(.tertiary)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: 20)
                .fill(color)
                .frame(width: 6)
        }
        .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
        .contentShape(Rectangle())
        .onTapGesture { if !session.revealed { session.reveal() } }
    }

    private func highlighted(_ text: String, answer: String, color: Color) -> AttributedString {
        var s = AttributedString(text)
        if let r = s.range(of: answer, options: [.caseInsensitive, .diacriticInsensitive]) {
            s[r].backgroundColor = color.opacity(0.35)
            s[r].foregroundColor = .primary
            s[r].inlinePresentationIntent = .stronglyEmphasized
        }
        return s
    }

    @ViewBuilder
    private func controls(_ item: StudySessionItem) -> some View {
        if !session.revealed {
            Button { session.reveal() } label: {
                Text("Mostrar respuesta")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.space, modifiers: [])
        } else if session.mode == .review {
            let state = item.store.cardStates[item.card.id] ?? CardState()
            HStack(spacing: 10) {
                ForEach(StudyCards.Grade.allCases) { g in
                    Button { session.grade(g) } label: {
                        VStack(spacing: 2) {
                            Text(g.label).font(.headline)
                            Text(StudyCards.preview(state, g)).font(.caption.monospacedDigit())
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(gradeColor(g))
                    .controlSize(.large)
                    .keyboardShortcut(KeyEquivalent(Character("\(g.rawValue + 1)")), modifiers: [])
                }
            }
        } else {
            HStack(spacing: 12) {
                Button { session.exam(correct: false) } label: {
                    Label("Fallé", systemImage: "xmark").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent).tint(.red).controlSize(.large)
                .keyboardShortcut("1", modifiers: [])
                Button { session.exam(correct: true) } label: {
                    Label("Acerté", systemImage: "checkmark").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent).tint(.green).controlSize(.large)
                .keyboardShortcut("2", modifiers: [])
            }
        }
    }

    private func gradeColor(_ g: StudyCards.Grade) -> Color {
        switch g {
        case .again: return .red
        case .hard: return .orange
        case .good: return .green
        case .easy: return .blue
        }
    }

    // MARK: - Fin y vacío

    private var summary: some View {
        let pct = session.answered == 0 ? 0 : Int(Double(session.correct) / Double(session.answered) * 100)
        let missed: [String] = session.missedTopics.sorted { $0.value > $1.value }.prefix(4).map(\.key)
        return VStack(spacing: 18) {
            Image(systemName: session.mode == .exam ? "rosette" : "checkmark.seal.fill")
                .font(.system(size: 64))
                .foregroundStyle(session.mode == .exam ? Color.orange : Color.green)
            if session.mode == .exam {
                Text("\(pct) %").font(.system(size: 56, weight: .bold).monospacedDigit())
                Text("Acertaste \(session.correct) de \(session.answered)")
                    .font(.title3).foregroundStyle(.secondary)
            } else {
                Text("¡Repaso terminado!").font(.largeTitle.weight(.bold))
                Text("Repasaste \(session.answered) tarjetas. Las que fallaste volverán pronto; las que sabías, en unos días.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
            if timeLimit != nil {
                let used = (session.ended ?? Date()).timeIntervalSince(session.started)
                let unanswered = session.total - session.answered
                Text("Tiempo: \(Int(used) / 60) min \(Int(used) % 60) s"
                     + (unanswered > 0 ? " · \(unanswered) sin responder" : ""))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if !session.topicTotals.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Informe por tema").font(.headline)
                        ForEach(session.topicTotals.sorted { $0.value > $1.value }.prefix(10), id: \.key) { topic, n in
                            let ok = n - (session.missedTopics[topic] ?? 0)
                            HStack {
                                Text(topic).lineLimit(1)
                                Spacer()
                                Text("\(ok)/\(n) · \(ok * 100 / max(n, 1)) %")
                                    .monospacedDigit()
                                    .foregroundStyle(ok * 100 / max(n, 1) >= 70 ? Color.green : Color.orange)
                            }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: 480)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                }
            }
            if !missed.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Para reforzar").font(.headline)
                    ForEach(missed, id: \.self) { topic in
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            Text(topic)
                            Spacer()
                            Text("\(session.missedTopics[topic] ?? 0)").foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: 480)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
            }
            Button("Listo") { dismiss() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
        .padding(32)
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label(session.mode == .review ? "Nada pendiente hoy" : "Aún no hay preguntas",
                  systemImage: session.mode == .review ? "checkmark.circle" : "questionmark.square.dashed")
        } description: {
            Text(session.mode == .review
                 ? "Ya repasaste todo lo que tocaba. Vuelve mañana: la app te avisará qué repasar."
                 : "Marca el libro con tus colores (pregunta de examen, memorizar, idea principal…) y aquí se arman las preguntas.")
        } actions: {
            Button("Cerrar") { dismiss() }.buttonStyle(.bordered)
        }
    }
}
