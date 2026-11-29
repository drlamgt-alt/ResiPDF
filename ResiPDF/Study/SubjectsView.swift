import SwiftUI

/// «Materias»: tus marcas separadas por materia (anatomía, fisiología, histología…),
/// con lo más importante de cada una, preguntas guía para repasar y dónde investigar más.
struct SubjectsView: View {
    @ObservedObject var store: NotebookStore
    var onGo: (Int) -> Void
    var onReveal: ((StudyMark) -> Void)? = nil

    @State private var expanded: Set<String> = []
    @State private var study: StudyChoice?

    struct StudyChoice: Identifiable {
        let mode: StudySession.Mode
        let subjectID: String
        var id: String { "\(mode)-\(subjectID)" }
    }

    struct SubjectGroup: Identifiable {
        let subject: Subject
        let marks: [StudyMark]
        var id: String { subject.id }
    }

    private var groups: [SubjectGroup] {
        let marks = store.studyMarks
        var by: [String: [StudyMark]] = [:]
        for m in marks {
            let s = Subjects.classify(m, bookDefault: store.subjectID)
            by[s.id, default: []].append(m)
        }
        let order = Subjects.all + [Subjects.general]
        return order.compactMap { s in
            guard let list = by[s.id], !list.isEmpty else { return nil }
            let sorted = list.sorted { ($0.source, $0.pageIndex, -$0.y) < ($1.source, $1.pageIndex, -$1.y) }
            return SubjectGroup(subject: s, marks: sorted)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                let list = groups
                if list.isEmpty {
                    ContentUnavailableView {
                        Label("Aún no hay materias", systemImage: "square.stack.3d.up")
                    } description: {
                        Text("Marca el libro con tus colores. Cada marca se acomoda sola en su materia según el tema del índice (Anatomía, Fisiología, Epidemiología…) o la etiqueta que le pongas.")
                    }
                } else {
                    overview(list)
                    ForEach(list) { g in
                        subjectCard(g.subject, g.marks)
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .fullScreenCover(item: $study) { choice in
            FlashcardsView(mode: choice.mode, stores: [store], subjectID: choice.subjectID)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("MATERIAS")
                .font(.caption.weight(.bold))
                .kerning(1)
                .foregroundStyle(.secondary)
            Text(store.bookName).font(.title2.weight(.bold))
            Text("Tus marcas separadas por materia y, dentro de cada una, por capítulo (y por PDF en las carpetas de estudio), con lo más importante, preguntas guía y dónde investigar más.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            StudyScopeButton(store: store)
            Menu {
                Button { store.setSubject(nil) } label: {
                    Label("Automática (según cada tema)", systemImage: store.subjectID == nil ? "checkmark" : "wand.and.stars")
                }
                Divider()
                ForEach(Subjects.all) { s in
                    Button { store.setSubject(s.id) } label: {
                        Label(s.name, systemImage: store.subjectID == s.id ? "checkmark" : s.symbol)
                    }
                }
            } label: {
                Label("Materia principal del libro: \(Subjects.subject(id: store.subjectID)?.name ?? "automática")",
                      systemImage: "square.stack.3d.up")
                    .font(.subheadline.weight(.semibold))
            }
        }
    }

    /// Fichas pequeñas con cuántas marcas hay por materia.
    private func overview(_ list: [SubjectGroup]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(list) { g in
                    let subject = g.subject
                    let marks = g.marks
                    HStack(spacing: 8) {
                        Image(systemName: subject.symbol).foregroundStyle(subject.color)
                        Text(subject.name).font(.subheadline.weight(.semibold))
                        Text("\(marks.count)")
                            .font(.caption.weight(.bold).monospacedDigit())
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Capsule().fill(subject.color.opacity(0.18)))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                }
            }
        }
    }

    private func subjectCard(_ subject: Subject, _ marks: [StudyMark]) -> some View {
        let isOpen = expanded.contains(subject.id) || marks.count <= 4
        let shown = isOpen ? marks : Array(marks.prefix(4))
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: subject.symbol)
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(subject.color.gradient, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(subject.name).font(.headline)
                    Text("\(marks.count) marcas").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Menu {
                    Button { study = StudyChoice(mode: .review, subjectID: subject.id) } label: {
                        Label("Repasar tarjetas de \(subject.name)", systemImage: "rectangle.on.rectangle.angled")
                    }
                    Button { study = StudyChoice(mode: .exam, subjectID: subject.id) } label: {
                        Label("Examen de \(subject.name)", systemImage: "checklist")
                    }
                } label: {
                    Label("Estudiar", systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(subject.color.opacity(0.15), in: Capsule())
                }
            }
            .padding(16)

            VStack(alignment: .leading, spacing: 4) {
                Text("LO MÁS IMPORTANTE")
                    .font(.caption2.weight(.bold))
                    .kerning(0.8)
                    .foregroundStyle(subject.color)
                Text(subject.focus).font(.subheadline)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()
            // Dentro de cada materia, agrupado por PDF (carpetas de estudio) y por capítulo.
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, mark in
                let header = chapterHeader(mark)
                if i == 0 || chapterHeader(shown[i - 1]) != header {
                    Text(header)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(subject.color)
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .padding(.bottom, 2)
                }
                markRow(mark, subject: subject)
                Divider().padding(.leading, 16)
            }
            if marks.count > 4 {
                Button {
                    withAnimation(.snappy) {
                        if expanded.contains(subject.id) { expanded.remove(subject.id) } else { expanded.insert(subject.id) }
                    }
                } label: {
                    Text(expanded.contains(subject.id) ? "Ver menos" : "Ver las \(marks.count) marcas")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(12)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.accent)
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    /// «PDF › Capítulo» (o solo el capítulo si el cuaderno es de un libro).
    private func chapterHeader(_ m: StudyMark) -> String {
        let ch = m.chapterName.isEmpty ? "Sin capítulo" : m.chapterName
        return m.source.isEmpty ? ch.uppercased() : (m.source + " › " + ch).uppercased()
    }

    private func markRow(_ mark: StudyMark, subject: Subject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: StudyGuide.symbol(for: mark.action))
                    .foregroundStyle(Color(mark.color.darker(0.2)))
                    .frame(width: 20)
                Text(mark.displayText)
                    .font(mark.action == .question ? .body.weight(.medium) : .body)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                SourcesMenu(query: mark.text.isEmpty ? mark.topic : mark.text, onAsk: { engine in
                    store.addResearch(term: mark.text, answer: "", engine: engine.rawValue,
                                      pageIndex: mark.pageIndex, source: mark.source)
                    engine.open(term: mark.text, context: mark.context)
                }) {
                    Image(systemName: "magnifyingglass")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color(.tertiarySystemFill)))
                }
                .accessibilityLabel("Investigar en otras fuentes")
                LocateButton(mark: mark) { if let onReveal { onReveal(mark) } else { onGo(mark.pageIndex) } }
            }
            // Preguntas guía: respóndelas en voz alta sin mirar (recuerdo activo).
            if !mark.text.isEmpty, mark.action != .doubt {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(subject.questions(for: mark.text).prefix(mark.action == .question ? 3 : 2), id: \.self) { q in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("?").font(.caption.weight(.heavy)).foregroundStyle(subject.color)
                            Text(q).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.leading, 28)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}
