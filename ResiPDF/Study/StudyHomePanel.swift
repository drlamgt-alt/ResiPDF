import SwiftUI

/// «Seguir estudiando»: lo primero que ves en «Cuadernos».
/// Repasos de hoy, racha, actividad de la semana y temas donde más fallas.
struct StudyHomePanel: View {
    let items: [NotebookSummary]
    var onReview: () -> Void
    var onExam: () -> Void
    var onOpen: (NotebookSummary) -> Void

    private var notebooks: [Notebook] { items.map(\.notebook) }
    private var due: Int { items.reduce(0) { $0 + $1.dueCount } }
    private var log: [String: Int] { StudyCards.mergedLog(notebooks) }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 16) {
                todayCard.frame(minWidth: 380)
                statsCard.frame(minWidth: 300)
            }
            VStack(spacing: 16) {
                todayCard
                statsCard
            }
        }
    }

    // MARK: - Hoy

    private var todayCard: some View {
        let last = items.first   // ya vienen ordenados por fecha
        return VStack(alignment: .leading, spacing: 14) {
            Text("SEGUIR ESTUDIANDO")
                .font(.caption.weight(.bold))
                .kerning(1)
                .opacity(0.8)
            VStack(alignment: .leading, spacing: 4) {
                Text(due == 0 ? "Estás al día" : "Hoy te tocan \(due) tarjetas")
                    .font(.title.weight(.bold))
                Text(due == 0
                     ? "Nada pendiente. Puedes hacer un examen de práctica o marcar más del libro."
                     : "Repasar justo antes de olvidar es la forma más rápida de memorizar.")
                    .font(.subheadline)
                    .opacity(0.85)
            }
            HStack(spacing: 10) {
                Button(action: onReview) {
                    Label("Repasar ahora", systemImage: "rectangle.on.rectangle.angled")
                        .font(.headline)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.white, in: Capsule())
                        .foregroundStyle(Theme.accent)
                }
                Button(action: onExam) {
                    Label("Examen", systemImage: "checklist")
                        .font(.headline)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.white.opacity(0.18), in: Capsule())
                }
            }
            .buttonStyle(.plain)
            if let last {
                Divider().overlay(Color.white.opacity(0.3))
                Button { onOpen(last) } label: {
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color(UIColor(hex: last.notebook.coverHex)))
                            .frame(width: 16, height: 22)
                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.white.opacity(0.6), lineWidth: 1))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Continuar").font(.caption).opacity(0.8)
                            Text(last.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.right.circle.fill").font(.title2)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Theme.accent, Color(red: 0.45, green: 0.30, blue: 0.80)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
    }

    // MARK: - Racha y semana

    private var statsCard: some View {
        let streak = StudyCards.streak(log)
        let week = StudyCards.lastWeek(log)
        let maxCount = max(week.map(\.count).max() ?? 0, 1)
        let weak = StudyCards.weakTopics(notebooks)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(streak > 0 ? "🔥 \(streak)" : "🔥 0")
                    .font(.title.weight(.bold).monospacedDigit())
                Text(streak == 1 ? "día seguido" : "días seguidos")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(day.isToday ? Theme.accent : Theme.accent.opacity(day.count > 0 ? 0.45 : 0.12))
                            .frame(height: max(6, 56 * CGFloat(day.count) / CGFloat(maxCount)))
                        Text(day.label)
                            .font(.caption2.weight(day.isToday ? .bold : .regular))
                            .foregroundStyle(day.isToday ? Color.primary : Color.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 76, alignment: .bottom)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Tarjetas por día esta semana: " + week.map { "\($0.count)" }.joined(separator: ", "))

            Divider()
            Text("Temas para reforzar").font(.subheadline.weight(.semibold))
            if weak.isEmpty {
                Text("Aún no hay fallos registrados. Repasa tarjetas y aquí verás tus temas más débiles.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(weak) { t in
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.caption)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(t.topic).font(.subheadline).lineLimit(1)
                            Text(t.book).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Text("\(t.lapses) fallos").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// Casilla «＋ Nuevo cuaderno» al final de la biblioteca.
struct NewNotebookTile: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            // Mismo tamaño que las portadas: el rectángulo manda y el texto va encima.
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Theme.accent.opacity(0.5), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .aspectRatio(0.74, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .overlay {
                    VStack(spacing: 10) {
                        Image(systemName: "plus")
                            .font(.system(size: 34, weight: .medium))
                        Text("Nuevo cuaderno")
                            .font(.headline)
                        Text("Clases, guardias o casos")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.accent)
                    .padding(12)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Nuevo cuaderno")
    }
}
