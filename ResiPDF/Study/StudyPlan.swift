import SwiftUI

// MARK: - Modo guardia, meta semanal y plan hasta el examen

/// Ajustes del plan de estudio (se guardan en este dispositivo).
enum StudyPlan {
    static let guardKey = "Bisturi.guardias"
    static let goalKey = "Bisturi.metaSemanal"
    static let examNameKey = "Bisturi.examen.nombre"
    static let examDateKey = "Bisturi.examen.fecha"

    /// En guardia el repaso se corta a este número de tarjetas.
    static let guardCap = 15
    /// Micro-sesión «entre casos».
    static let microSize = 5

    static let exams = ["Examen de residencia (USAC)", "Examen IGSS", "ABSITE", "ENARM", "Examen de promoción", "Otro"]

    // Días de guardia: «2026-11-28,2026-11-30».
    static var guardDays: Set<String> {
        get { Set((UserDefaults.standard.string(forKey: guardKey) ?? "").split(separator: ",").map(String.init)) }
        set {
            // Solo se guardan los últimos ~400 días.
            let cutoff = StudyCards.dayKey(Date().addingTimeInterval(-400 * 86_400))
            UserDefaults.standard.set(newValue.filter { $0 >= cutoff }.sorted().joined(separator: ","), forKey: guardKey)
        }
    }

    static var isGuardToday: Bool { guardDays.contains(StudyCards.dayKey(Date())) }

    static func toggleGuardToday() {
        var days = guardDays
        let today = StudyCards.dayKey(Date())
        if days.contains(today) { days.remove(today) } else { days.insert(today) }
        guardDays = days
    }

    static var weeklyGoal: Int {
        let v = UserDefaults.standard.integer(forKey: goalKey)
        return v > 0 ? v : 150
    }

    /// Tarjetas repasadas desde el lunes.
    static func thisWeek(_ log: [String: Int], now: Date = Date()) -> (done: Int, daysElapsed: Int) {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        let start = cal.dateInterval(of: .weekOfYear, for: now)?.start ?? cal.startOfDay(for: now)
        var done = 0
        var day = start
        var days = 0
        while day <= now {
            done += log[StudyCards.dayKey(day)] ?? 0
            days += 1
            day = cal.date(byAdding: .day, value: 1, to: day) ?? now.addingTimeInterval(86_400)
        }
        return (done, max(days, 1))
    }

    static var examDate: Date? {
        let t = UserDefaults.standard.double(forKey: examDateKey)
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    static var examName: String { UserDefaults.standard.string(forKey: examNameKey) ?? "" }

    static func daysLeft(now: Date = Date()) -> Int? {
        guard let d = examDate else { return nil }
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: d)).day
    }

    /// Tarjetas que aún no has visto nunca, en todos los cuadernos.
    static func unseenCards(_ notebooks: [Notebook]) -> Int {
        notebooks.reduce(0) { sum, nb in
            sum + StudyCards.cards(for: nb).filter { nb.cards[$0.id] == nil }.count
        }
    }
}

/// Tarjeta «Plan»: examen con cuenta regresiva, meta semanal, guardia y estudio rápido.
struct StudyPlanCard: View {
    let items: [NotebookSummary]
    var onMicro: () -> Void
    var onPreCase: () -> Void
    var onErrors: () -> Void

    @State private var editing = false
    @State private var guardToday = StudyPlan.isGuardToday
    @State private var mock = false
    @AppStorage(StudyPlan.examDateKey) private var examTime: Double = 0
    @AppStorage(StudyPlan.examNameKey) private var examName = ""
    @AppStorage(StudyPlan.goalKey) private var goal = 0

    private var notebooks: [Notebook] { items.map(\.notebook) }

    var body: some View {
        let log = StudyCards.mergedLog(notebooks)
        let week = StudyPlan.thisWeek(log)
        let target = StudyPlan.weeklyGoal
        let expected = target * week.daysElapsed / 7
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("TU PLAN")
                    .font(.caption.weight(.bold))
                    .kerning(1)
                    .foregroundStyle(.secondary)
                Spacer()
                Button { editing = true } label: { Label("Ajustar", systemImage: "slider.horizontal.3") }
                    .font(.caption.weight(.semibold))
            }

            if let left = StudyPlan.daysLeft(), left >= 0 {
                let unseen = StudyPlan.unseenCards(notebooks)
                let perDay = left == 0 ? unseen : Int((Double(unseen) / Double(left)).rounded(.up))
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(left)").font(.system(size: 34, weight: .heavy, design: .rounded).monospacedDigit())
                        .foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(left == 1 ? "día para" : "días para").font(.caption).foregroundStyle(.secondary)
                        Text(examName.isEmpty ? "tu examen" : examName).font(.subheadline.weight(.semibold)).lineLimit(1)
                    }
                }
                Text(unseen == 0
                     ? "Ya viste todas tus tarjetas: sigue con el repaso diario y exámenes de práctica."
                     : "Te faltan \(unseen) tarjetas nuevas: unas \(perDay) por día, además del repaso.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Button { editing = true } label: {
                    Label("Pon la fecha de tu examen y te digo cuánto estudiar por día", systemImage: "calendar.badge.clock")
                        .font(.subheadline)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Meta de la semana").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(week.done) / \(target)").font(.subheadline.monospacedDigit())
                }
                ProgressView(value: min(Double(week.done), Double(target)), total: Double(max(target, 1)))
                    .tint(week.done >= expected ? .green : .orange)
                Text(week.done >= target ? "¡Meta cumplida!"
                     : (week.done >= expected ? "Vas adelantado" : "Vas \(expected - week.done) tarjetas atrasado (se recupera en la semana)"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Toggle(isOn: $guardToday) {
                VStack(alignment: .leading, spacing: 1) {
                    Label("Hoy estoy de guardia", systemImage: "cross.case.fill").font(.subheadline.weight(.semibold))
                    Text("Tu racha no se rompe y el repaso se corta a \(StudyPlan.guardCap) tarjetas.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .onChange(of: guardToday) { _, on in
                if on != StudyPlan.isGuardToday { StudyPlan.toggleGuardToday() }
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { quickButtons }
                VStack(alignment: .leading, spacing: 8) { quickButtons }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .sheet(isPresented: $editing) { StudyPlanSettings() }
        .sheet(isPresented: $mock) { MockExamSetup(notebookTitles: items.map { $0.title }) }
    }

    @ViewBuilder
    private var quickButtons: some View {
        quick("Entre casos · 2 min", "timer", action: onMicro)
        quick("Ficha pre-caso", "cross.case", action: onPreCase)
        quick("Mis errores", "xmark.octagon", action: onErrors)
        quick("Simulacro", "timer.circle", action: { mock = true })
    }

    private func quick(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Capsule().fill(Theme.accent.opacity(0.12)))
                .foregroundStyle(Theme.accent)
        }
        .buttonStyle(.plain)
    }
}

/// Examen, fecha y meta semanal.
struct StudyPlanSettings: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(StudyPlan.examNameKey) private var examName = ""
    @AppStorage(StudyPlan.examDateKey) private var examTime: Double = 0
    @AppStorage(StudyCards.fsrsKey) private var fsrs = true
    @AppStorage(StudyPlan.goalKey) private var goal = 0
    @State private var date = Date().addingTimeInterval(60 * 86_400)
    @State private var hasDate = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Tengo fecha de examen", isOn: $hasDate)
                    if hasDate {
                        Picker("Examen", selection: $examName) {
                            Text("Elegir…").tag("")
                            ForEach(StudyPlan.exams, id: \.self) { Text($0).tag($0) }
                        }
                        DatePicker("Fecha", selection: $date, in: Date()..., displayedComponents: .date)
                    }
                } footer: {
                    Text("Con la fecha, la app reparte las tarjetas que te faltan entre los días que quedan.")
                }
                RemindersSection()
                Section {
                    Toggle("Algoritmo FSRS (recomendado)", isOn: $fsrs)
                } header: {
                    Text("Repaso espaciado")
                } footer: {
                    Text("FSRS es el algoritmo moderno de Anki: la misma memoria con 20–30 % menos repasos. Si lo apagas se usa SM-2, el clásico. Si te atrasas mucho, las tarjetas nuevas se pausan solas hasta ponerte al día.")
                }
                Section {
                    Stepper(value: Binding(get: { StudyPlan.weeklyGoal }, set: { goal = $0 }), in: 20...2000, step: 10) {
                        Text("Meta semanal: \(StudyPlan.weeklyGoal) tarjetas")
                    }
                } footer: {
                    Text("Una meta por semana en vez de por día: si un día no puedes (guardia, quirófano), lo recuperas otro.")
                }
            }
            .navigationTitle("Plan de estudio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") {
                        examTime = hasDate ? date.timeIntervalSince1970 : 0
                        dismiss()
                    }
                }
            }
            .onAppear {
                hasDate = examTime > 0
                if examTime > 0 { date = Date(timeIntervalSince1970: examTime) }
            }
        }
    }
}

// MARK: - Ficha pre-caso

/// Ficha para leer en 2 minutos antes de operar: técnica, anatomía y complicaciones de todos tus libros,
/// más tu checklist de pasos y el video del procedimiento. Se guarda en la carpeta sincronizada.
struct PreCase: Codable, Identifiable, Hashable {
    struct Step: Codable, Identifiable, Hashable {
        var id = UUID().uuidString
        var text: String
        var done = false
    }
    var id = UUID().uuidString
    var name: String
    /// Palabras extra para buscar (ej. «vesícula, Calot, cístico»).
    var keywords: String = ""
    var steps: [Step] = []
    var video: String = ""
    var notes: String = ""
    var edited = Date()
    var deleted = false
}

final class PreCaseStore: ObservableObject {
    @Published private(set) var cases: [PreCase] = []

    private var url: URL { SyncFolder.shared.root.appendingPathComponent("Fichas pre-caso.json") }

    init() { load() }

    func load() {
        cases = Self.decode(CoordinatedFile.read(url)).filter { !$0.deleted }.sorted { $0.name < $1.name }
    }

    private static func decode(_ data: Data?) -> [PreCase] {
        guard let data else { return [] }
        return (try? JSONDecoder().decode([PreCase].self, from: data)) ?? []
    }

    /// Une con lo que haya en el archivo (otro dispositivo) y guarda: gana la edición más reciente de cada ficha.
    func save(_ item: PreCase) {
        var item = item
        item.edited = Date()
        var all = Self.decode(CoordinatedFile.read(url))
        if let i = all.firstIndex(where: { $0.id == item.id }) {
            if all[i].edited <= item.edited { all[i] = item }
        } else {
            all.append(item)
        }
        if let data = try? JSONEncoder().encode(all) { try? CoordinatedFile.write(data, to: url) }
        load()
    }

    func delete(_ item: PreCase) {
        var gone = item
        gone.deleted = true
        save(gone)
    }
}

/// Lista de fichas pre-caso.
struct PreCaseListView: View {
    let notebooks: [Notebook]
    @StateObject private var store = PreCaseStore()
    @Environment(\.dismiss) private var dismiss
    @State private var creating = false
    @State private var newName = ""
    @State private var opened: PreCase?

    static let suggestions = ["Apendicectomía", "Colecistectomía", "Hernioplastía inguinal", "Laparotomía exploradora",
                              "Tiroidectomía", "Gastrostomía", "Colostomía", "Drenaje de absceso"]

    var body: some View {
        NavigationStack {
            List {
                if store.cases.isEmpty {
                    Section {
                        Text("Antes de entrar a sala, lee en 2 minutos lo que marcaste de la técnica, la anatomía y las complicaciones en todos tus libros, con tu checklist y el video.")
                            .foregroundStyle(.secondary)
                    }
                }
                Section("Mis fichas") {
                    ForEach(store.cases) { c in
                        Button { opened = c } label: {
                            HStack {
                                Label(c.name, systemImage: "cross.case")
                                Spacer()
                                Text("\(PreCaseView.matches(for: c, in: notebooks).count) datos")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions { Button("Borrar", role: .destructive) { store.delete(c) } }
                    }
                    Button { creating = true } label: { Label("Nueva ficha", systemImage: "plus") }
                }
                let unused = Self.suggestions.filter { s in !store.cases.contains { $0.name == s } }
                if !unused.isEmpty {
                    Section("Sugerencias") {
                        ForEach(unused, id: \.self) { s in
                            Button { create(s) } label: { Label(s, systemImage: "plus.circle") }
                        }
                    }
                }
            }
            .navigationTitle("Fichas pre-caso")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
            .alert("Nueva ficha", isPresented: $creating) {
                TextField("Procedimiento (ej. Colecistectomía)", text: $newName)
                Button("Crear") { create(newName); newName = "" }
                Button("Cancelar", role: .cancel) { newName = "" }
            }
            .sheet(item: $opened, onDismiss: { store.load() }) { c in
                PreCaseView(item: c, notebooks: notebooks, store: store)
            }
        }
        .tint(Theme.accent)
    }

    private func create(_ name: String) {
        let clean = name.trimmingCharacters(in: .whitespaces)
        guard !clean.isEmpty else { return }
        let item = PreCase(name: clean)
        store.save(item)
        opened = item
    }
}

/// Una ficha: lo que marcaste en tus libros + checklist + video.
struct PreCaseView: View {
    @State var item: PreCase
    let notebooks: [Notebook]
    @ObservedObject var store: PreCaseStore
    @Environment(\.dismiss) private var dismiss
    @State private var newStep = ""

    struct Match: Identifiable {
        let mark: StudyMark
        let book: String
        var id: String { book + mark.id }
    }

    /// Palabras de búsqueda: el nombre sin terminaciones (colecistectomía → colecist) y las palabras extra.
    static func terms(for item: PreCase) -> [String] {
        let words = (item.name + "," + item.keywords)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .components(separatedBy: CharacterSet(charactersIn: ", ;"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.count >= 4 }
        return words.map { w in
            for suffix in ["ectomia", "otomia", "ostomia", "plastia", "rrafia", "scopia"] where w.hasSuffix(suffix) && w.count > suffix.count + 3 {
                return String(w.dropLast(suffix.count))
            }
            return w
        }
    }

    static func matches(for item: PreCase, in notebooks: [Notebook]) -> [Match] {
        let terms = terms(for: item)
        guard !terms.isEmpty else { return [] }
        var out: [Match] = []
        for nb in notebooks {
            for m in nb.marks where !m.text.isEmpty {
                let hay = (m.text + " " + m.context + " " + m.topic + " " + m.tags.joined(separator: " "))
                    .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                if terms.contains(where: { hay.contains($0) }) { out.append(Match(mark: m, book: nb.bookTitle)) }
            }
        }
        return out
    }

    static func category(_ m: StudyMark) -> String {
        let g = m.group.lowercased()
        let all = (m.tags.joined(separator: " ") + " " + m.text).lowercased()
        if all.contains("complicac") { return "Complicaciones" }
        if g.contains("técnica") || g.contains("tecnica") { return "Técnica" }
        if g.contains("anatom") { return "Anatomía" }
        if g.contains("clasific") { return "Clasificaciones" }
        if g.contains("farmac") || all.contains("dosis") { return "Fármacos y dosis" }
        return "Otros datos"
    }

    private static let order = ["Técnica", "Anatomía", "Complicaciones", "Clasificaciones", "Fármacos y dosis", "Otros datos"]

    var body: some View {
        let found = Self.matches(for: item, in: notebooks)
        let byCat = Dictionary(grouping: found) { Self.category($0.mark) }
        return NavigationStack {
            List {
                Section {
                    TextField("Palabras extra para buscar (ej. Calot, cístico)", text: $item.keywords)
                        .textInputAutocapitalization(.never)
                } footer: {
                    Text("Se juntan tus marcas de todos los libros que mencionan el procedimiento o estas palabras.")
                }

                Section("Checklist de pasos") {
                    ForEach($item.steps) { $step in
                        Button { step.done.toggle() } label: {
                            Label(step.text, systemImage: step.done ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(step.done ? Color.secondary : Color.primary)
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { item.steps.remove(atOffsets: $0) }
                    .onMove { item.steps.move(fromOffsets: $0, toOffset: $1) }
                    HStack {
                        TextField("Nuevo paso", text: $newStep)
                            .onSubmit(addStep)
                        Button("Añadir", action: addStep).disabled(newStep.isEmpty)
                    }
                    if item.steps.contains(where: \.done) {
                        Button("Desmarcar todo") { for i in item.steps.indices { item.steps[i].done = false } }
                    }
                }

                Section("Video del procedimiento") {
                    TextField("Enlace (YouTube, WebSurg…)", text: $item.video)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                    if let url = URL(string: item.video), !item.video.isEmpty {
                        Link(destination: url) { Label("Ver video", systemImage: "play.rectangle.fill") }
                    } else {
                        let q = (item.name + " técnica quirúrgica").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                        if let url = URL(string: "https://www.youtube.com/results?search_query=\(q)") {
                            Link(destination: url) { Label("Buscar en YouTube", systemImage: "magnifyingglass") }
                        }
                    }
                }

                if found.isEmpty {
                    Section {
                        Text("Aún no hay marcas sobre «\(item.name)». Marca la técnica, la anatomía y las complicaciones en tus libros y aparecerán aquí.")
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(Self.order.filter { byCat[$0] != nil }, id: \.self) { cat in
                    Section("\(cat) (\(byCat[cat]!.count))") {
                        ForEach(byCat[cat]!.prefix(40)) { m in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(alignment: .top, spacing: 8) {
                                    Circle().fill(Color(m.mark.color)).frame(width: 8, height: 8).padding(.top, 6)
                                    Text(m.mark.text)
                                }
                                Text("\(m.book) · p. \(m.mark.pageIndex + 1)")
                                    .font(.caption2).foregroundStyle(.secondary)
                                    .padding(.leading, 16)
                            }
                        }
                    }
                }

                Section("Notas") {
                    TextField("Lo que no quieres olvidar en sala", text: $item.notes, axis: .vertical)
                        .lineLimit(2...8)
                }
            }
            .navigationTitle(item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { store.save(item); dismiss() }
                }
            }
        }
        .tint(Theme.accent)
    }

    private func addStep() {
        let t = newStep.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        item.steps.append(.init(text: t))
        newStep = ""
    }
}

// MARK: - Simulacro cronometrado

/// Simulacro fiel al examen: bloque de N preguntas al azar con reloj y, al final, informe por tema.
struct MockExamSetup: View {
    let notebookTitles: [String]
    @Environment(\.dismiss) private var dismiss
    @State private var size = 50
    @State private var minutes = 60
    @State private var running = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Preguntas", selection: $size) {
                        ForEach([25, 50, 100, 200], id: \.self) { Text("\($0)").tag($0) }
                    }
                    Stepper("Tiempo: \(minutes) min", value: $minutes, in: 5...300, step: 5)
                    Text("Ritmo: \(String(format: "%.1f", Double(minutes) / Double(size))) min por pregunta")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } footer: {
                    Text("Preguntas de todos tus cuadernos (marcas, banco y errores), priorizando las de examen y las que más fallas. Al acabarse el tiempo se cierra y ves tu informe por tema.")
                }
                Section {
                    Button { running = true } label: {
                        Label("Empezar simulacro", systemImage: "timer").font(.headline)
                    }
                }
            }
            .navigationTitle("Simulacro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
            .fullScreenCover(isPresented: $running) {
                FlashcardsView(mode: .exam, stores: notebookTitles.map { NotebookStore(bookName: $0) },
                               limit: size, title: "Simulacro · \(size) preguntas",
                               timeLimit: TimeInterval(minutes * 60))
            }
        }
    }
}
