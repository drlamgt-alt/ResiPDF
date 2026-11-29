import SwiftUI

/// Guía de estudio: tus marcas del libro ordenadas por tema (capítulo / sección del índice),
/// con las preguntas primero y una casilla para ir marcando lo que ya repasaste.
struct StudyGuideView: View {
    @ObservedObject var store: NotebookStore
    var standalone: Bool
    var onGo: (Int) -> Void
    /// Lleva al PDF y deja la marca iluminada.
    var onReveal: ((StudyMark) -> Void)? = nil

    enum Filter: String, CaseIterable, Identifiable {
        case all, questions, pending
        var id: String { rawValue }
        var label: String {
            switch self {
            case .all: return "Todo"
            case .questions: return "Solo preguntas"
            case .pending: return "Por repasar"
            }
        }
    }

    @State private var filter: Filter = .all
    /// Agrupar por capítulo (o tema del índice) o por PDF (carpetas de estudio).
    @State private var groupByPDF = false
    @State private var collapsed: Set<String> = []
    @State private var studyMode: StudySession.Mode?
    @State private var showMethod = false
    @State private var showBank = false
    /// 0 = de todos, 1 = solo mías, 2 = de mis compañeros.
    @State private var authorFilter = 0
    @State private var listening = false
    @State private var videoMark: StudyMark?
    @State private var videoText = ""

    /// Texto para escuchar la guía: por tema, primero las preguntas.
    private var guideScript: String {
        let byTopic = Dictionary(grouping: marks.filter { !$0.text.isEmpty }) { $0.topic.isEmpty ? "Sin tema" : $0.topic }
        var parts: [String] = ["Guía de \(store.bookName)."]
        for topic in byTopic.keys.sorted() {
            parts.append("Tema: \(topic).")
            let list = byTopic[topic]!.sorted { ($0.action == .question ? 0 : 1, $0.pageIndex) < ($1.action == .question ? 0 : 1, $1.pageIndex) }
            for m in list.prefix(60) { parts.append(m.text.hasSuffix(".") ? m.text : m.text + ".") }
        }
        return parts.joined(separator: " ")
    }

    private var hasOthers: Bool { store.studyMarks.contains { !Author.isMine($0.author) } }

    private var marks: [StudyMark] {
        let reviewed = store.reviewed
        return store.studyMarks.filter { m in
            switch authorFilter {
            case 1: if !Author.isMine(m.author) { return false }
            case 2: if Author.isMine(m.author) { return false }
            default: break
            }
            switch filter {
            case .all: return true
            case .questions: return m.action == .question || m.tags.contains { ReviewAction.fromTag($0) == .question }
            case .pending: return !reviewed.contains(m.id)
            }
        }
    }

    /// PDF distintos del cuaderno (en una carpeta de estudio hay varios).
    private var sourceCount: Int { Set(store.allStudyMarks.map(\.source)).count }

    private func pdfName(_ m: StudyMark) -> String { m.source.isEmpty ? store.bookName : m.source }

    var body: some View {
        let sections = groupByPDF && sourceCount > 1
            ? StudyGuide.sections(marks, key: pdfName)
            : StudyGuide.sections(marks, key: { m in
                let ch = m.chapterName
                return m.source.isEmpty || sourceCount < 2 ? ch : m.source + " › " + ch
            })
        let total = store.studyMarks.count
        let done = store.studyMarks.filter { store.reviewed.contains($0.id) }.count

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("GUÍA DE ESTUDIO")
                        .font(.caption.weight(.bold))
                        .kerning(1)
                        .foregroundStyle(.secondary)
                    Text(store.bookName)
                        .font(.title2.weight(.bold))
                    Text("Se arma sola con lo que marcas en el libro, por capítulos (los que marcas con el botón 🔖 «Capítulo» o, si no, los del índice). Primero las preguntas de examen. Marca ✓ lo que ya repasaste.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button { showMethod = true } label: {
                        Label("Cómo estudian los mejores (y cómo hacerlo aquí)", systemImage: "graduationcap")
                            .font(.subheadline.weight(.semibold))
                    }
                    Button { showBank = true } label: {
                        Label("Banco de preguntas \(store.isShared ? "del grupo" : "")  ·  \(store.bank.count)",
                              systemImage: "tray.full")
                            .font(.subheadline.weight(.semibold))
                    }
                    Button {
                        if listening { Speaker.shared.stop() } else { Speaker.shared.say(guideScript) }
                        listening.toggle()
                    } label: {
                        Label(listening ? "Dejar de escuchar" : "Escuchar la guía en voz alta",
                              systemImage: listening ? "stop.circle" : "headphones")
                            .font(.subheadline.weight(.semibold))
                    }
                }
                StudyScopeButton(store: store)
                if sourceCount > 1 {
                    Picker("Agrupar", selection: $groupByPDF) {
                        Label("Por capítulo", systemImage: "bookmark").tag(false)
                        Label("Por PDF", systemImage: "doc.on.doc").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                if total > 0 {
                    studyButtons
                    progress(done: done, total: total)
                    Picker("Mostrar", selection: $filter) {
                        ForEach(Filter.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if hasOthers {
                        Picker("Autor", selection: $authorFilter) {
                            Text("De todos").tag(0)
                            Text("Solo mías").tag(1)
                            Text("De mis compañeros").tag(2)
                        }
                        .pickerStyle(.segmented)
                    }
                }
                if sections.isEmpty {
                    emptyState(total: total)
                } else {
                    ForEach(Array(sections.enumerated()), id: \.element.id) { n, section in
                        topicCard(section, number: n + 1)
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .fullScreenCover(item: $studyMode) { mode in
            FlashcardsView(mode: mode, stores: [store])
        }
        .sheet(isPresented: $showMethod) { StudyMethodView() }
        .sheet(isPresented: $showBank) { QuestionBankView(store: store) }
        .alert("Video de esta marca", isPresented: Binding(get: { videoMark != nil }, set: { if !$0 { videoMark = nil } })) {
            TextField("Enlace (YouTube, WebSurg…)", text: $videoText)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
            Button("Guardar") {
                if let m = videoMark { store.setVideo(videoText, for: m.id) }
                videoMark = nil
            }
            if let m = videoMark, store.video(for: m.id) != nil {
                Button("Quitar video", role: .destructive) {
                    store.setVideo("", for: m.id)
                    videoMark = nil
                }
            }
            Button("Cancelar", role: .cancel) { videoMark = nil }
        } message: {
            Text(videoMark.map { "«\($0.text.prefix(60))»" } ?? "")
        }
    }

    /// Repasar con tarjetas (lo que toca hoy) o hacer un examen de práctica.
    private var studyButtons: some View {
        let due = store.dueCards().count
        return HStack(spacing: 12) {
            Button { studyMode = .review } label: {
                HStack(spacing: 10) {
                    Image(systemName: "rectangle.on.rectangle.angled").font(.title3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Repasar tarjetas").font(.subheadline.weight(.semibold))
                        Text(due == 0 ? "Al día ✓" : "Hoy te tocan \(due)").font(.caption).opacity(0.85)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .frame(maxWidth: .infinity)
                .foregroundStyle(.white)
                .background(Theme.accent.gradient, in: RoundedRectangle(cornerRadius: 14))
            }
            Button { studyMode = .exam } label: {
                HStack(spacing: 10) {
                    Image(systemName: "checklist").font(.title3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Examen de práctica").font(.subheadline.weight(.semibold))
                        Text("20 preguntas al azar").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .frame(maxWidth: .infinity)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .buttonStyle(.plain)
    }

    private func progress(done: Int, total: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Repasado: \(done) de \(total)")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(Int(Double(done) / Double(max(total, 1)) * 100)) %")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: Double(done), total: Double(max(total, 1)))
                .tint(.green)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private func emptyState(total: Int) -> some View {
        if total == 0 {
            ContentUnavailableView {
                Label("Aún no hay temas", systemImage: "list.star")
            } description: {
                Text(standalone
                     ? "Abre el libro y marca con tus colores: las preguntas, lo que hay que memorizar y las ideas aparecerán aquí ordenadas por tema."
                     : "Marca el libro con tus colores (por ejemplo, morado = pregunta de examen) y aparecerán aquí ordenadas por tema.")
            }
        } else {
            Text("¡Nada pendiente con este filtro! 🎉")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
        }
    }

    private func topicCard(_ section: StudyGuide.Section, number: Int) -> some View {
        let isCollapsed = collapsed.contains(section.id)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.snappy) {
                    if isCollapsed { collapsed.remove(section.id) } else { collapsed.insert(section.id) }
                }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(number)")
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Color.accentColor))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(section.topic)
                            .font(.headline)
                            .multilineTextAlignment(.leading)
                        HStack(spacing: 10) {
                            Text(section.firstPage == section.lastPage
                                 ? "p. \(section.firstPage + 1)"
                                 : "pp. \(section.firstPage + 1)–\(section.lastPage + 1)")
                            ForEach(StudyGuide.actionOrder, id: \.self) { action in
                                let c = section.count(action)
                                if c > 0 {
                                    Label("\(c)", systemImage: StudyGuide.symbol(for: action))
                                }
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(isCollapsed ? -90 : 0))
                        .foregroundStyle(.secondary)
                }
                .padding(16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !isCollapsed {
                Divider()
                ForEach(section.marks) { mark in
                    row(mark)
                    Divider().padding(.leading, 52)
                }
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private func row(_ mark: StudyMark) -> some View {
        let done = store.reviewed.contains(mark.id)
        return HStack(alignment: .top, spacing: 12) {
            Button { store.toggleReviewed(mark.id) } label: {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(done ? Color.green : Color.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(done ? "Marcar como pendiente" : "Marcar como repasada")

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Label(StudyGuide.label(for: mark.action), systemImage: StudyGuide.symbol(for: mark.action))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color(mark.color.darker()))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color(mark.color).opacity(0.22)))
                    if !Author.isMine(mark.author) {
                        Label(mark.author, systemImage: "person.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                    }
                    ForEach(mark.tags, id: \.self) { tag in
                        Text(tag)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color(.tertiarySystemFill)))
                    }
                    Spacer(minLength: 0)
                    SourcesMenu(query: mark.text.isEmpty ? mark.topic : mark.text, onAsk: { engine in
                        store.addResearch(term: mark.text, answer: "", engine: engine.rawValue,
                                          pageIndex: mark.pageIndex, source: mark.source)
                        engine.open(term: mark.text, context: mark.context)
                    }) {
                        Image(systemName: "magnifyingglass")
                            .font(.caption.weight(.semibold))
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(Color(.tertiarySystemFill)))
                    }
                    .accessibilityLabel("Investigar en otras fuentes")
                    if let video = store.video(for: mark.id), let url = URL(string: video) {
                        Link(destination: url) {
                            Image(systemName: "play.fill")
                                .font(.caption.weight(.semibold))
                                .frame(width: 26, height: 26)
                                .background(Circle().fill(Color.red.opacity(0.15)))
                                .foregroundStyle(.red)
                        }
                        .accessibilityLabel("Ver video")
                    }
                    Button {
                        videoText = store.video(for: mark.id) ?? ""
                        videoMark = mark
                    } label: {
                        Image(systemName: "video.badge.plus")
                            .font(.caption.weight(.semibold))
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(Color(.tertiarySystemFill)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Enlazar un video a esta marca")
                    LocateButton(mark: mark) { if let onReveal { onReveal(mark) } else { onGo(mark.pageIndex) } }
                }
                Text(mark.displayText)
                    .font(mark.action == .question ? .body.weight(.medium) : .body)
                    .foregroundStyle(done ? Color.secondary : Color.primary)
                    .strikethrough(done, color: .secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

extension UIColor {
    /// Versión más oscura (para texto sobre un fondo del mismo color).
    func darker(_ amount: CGFloat = 0.45) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard getHue(&h, saturation: &s, brightness: &b, alpha: &a) else { return self }
        return UIColor(hue: h, saturation: min(1, s + 0.15), brightness: b * (1 - amount), alpha: 1)
    }
}

/// Botón «p. 12 ◎»: abre el libro en esa página y deja la marca iluminada para ubicarla rápido.
struct LocateButton: View {
    let mark: StudyMark
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("p. \(mark.pageIndex + 1)", systemImage: "scope")
                .font(.caption.weight(.semibold))
        }
        .buttonStyle(.bordered)
        .controlSize(.mini)
        .tint(Color(mark.color.withAlphaComponent(1).darker()))
        .accessibilityLabel("Ubicar en el libro, página \(mark.pageIndex + 1)")
    }
}
