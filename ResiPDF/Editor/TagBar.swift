import SwiftUI

/// Panel que aparece ENCIMA de la marca recién hecha (o al tocar una marca ya hecha):
/// - Arriba, etiquetas: hasta 3 por marca («Pregunta de examen», «Memorizar», «Dosis»…)
///   y «+ Nueva» para crear la que quieras. Con etiqueta, la marca sale también en esa lista.
/// - Abajo, colores con su letra: ¿te equivocaste de color? Un toque y cambia.
/// - Papelera: borra esa marca.
/// Se cierra sola a los pocos segundos o al seguir marcando.
struct TagBar: View {
    let request: TagRequest
    let tags: [String]
    var onInteract: () -> Void = {}
    var onClose: () -> Void

    @EnvironmentObject private var store: SettingsStore
    @State private var selected: [String]
    @State private var presetID: UUID?
    @State private var newTag = ""
    @State private var askingNewTag = false
    @State private var warning: String?

    init(request: TagRequest, tags: [String], onInteract: @escaping () -> Void = {}, onClose: @escaping () -> Void) {
        self.request = request
        self.tags = tags
        self.onInteract = onInteract
        self.onClose = onClose
        _selected = State(initialValue: request.tags)
        _presetID = State(initialValue: request.presetID)
    }

    private var showColors: Bool { store.settings.quickRecolor && request.recolor != nil }
    private var showTags: Bool { store.settings.autoTagBar }

    /// Etiquetas de la lista más las que tenga la marca aunque ya no estén en la lista.
    private var allTags: [String] { tags + selected.filter { !tags.contains($0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showTags {
                HStack(spacing: 6) {
                    Label(selected.isEmpty ? "Etiquetas (hasta 3)" : "Etiquetas \(selected.count)/\(AppSettings.maxTagsPerMark)",
                          systemImage: "tag.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    if let warning {
                        Text(warning).font(.caption2.weight(.semibold)).foregroundStyle(.orange)
                    }
                    if !showColors { closeButton }
                }
                FlowLayout(spacing: 6) {
                    ForEach(allTags, id: \.self) { tag in tagChip(tag) }
                    Button {
                        onInteract()
                        askingNewTag = true
                    } label: {
                        Label("Nueva", systemImage: "plus")
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Capsule().strokeBorder(Color.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                    }
                    .buttonStyle(.plain)
                }
            }
            if showColors {
                if showTags { Divider() }
                HStack(spacing: 6) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(store.settings.presets) { preset in colorButton(preset) }
                        }
                        .padding(.vertical, 3)
                    }
                    if let delete = request.delete {
                        Button {
                            delete()
                            onClose()
                        } label: {
                            Image(systemName: "trash")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.red)
                                .frame(width: 34, height: 34)
                                .background(Circle().fill(Color.red.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Borrar esta marca")
                    }
                    closeButton
                }
            }
        }
        .padding(10)
        .frame(width: 520)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color(.separator).opacity(0.35), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        .alert("Nueva etiqueta", isPresented: $askingNewTag) {
            TextField("Ej. Signos clínicos", text: $newTag)
            Button("Añadir") { addNewTag() }
            Button("Cancelar", role: .cancel) { newTag = "" }
        } message: {
            Text("Se añade a esta marca y queda en tu lista de etiquetas.")
        }
    }

    private func tagChip(_ tag: String) -> some View {
        let on = selected.contains(tag)
        return Button { toggle(tag) } label: {
            HStack(spacing: 4) {
                if on { Image(systemName: "checkmark").font(.caption2.weight(.heavy)) }
                Text(tag).font(.footnote.weight(.semibold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Capsule().fill(on ? Theme.accent : Color(.tertiarySystemFill)))
            .foregroundStyle(on ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    private func toggle(_ tag: String) {
        onInteract()
        warning = nil
        if let i = selected.firstIndex(of: tag) {
            selected.remove(at: i)
        } else {
            if selected.count >= AppSettings.maxTagsPerMark {
                // Máximo 3: se quita la más antigua.
                selected.removeFirst()
                warning = "Máximo \(AppSettings.maxTagsPerMark)"
            }
            selected.append(tag)
        }
        UISelectionFeedbackGenerator().selectionChanged()
        request.apply(selected)
    }

    private func addNewTag() {
        let tag = SettingsStore.sanitizeTag(newTag)
        newTag = ""
        guard !tag.isEmpty else { return }
        if !store.settings.tags.contains(tag) { store.settings.tags.append(tag) }
        if !selected.contains(tag) { toggle(tag) }
    }

    private func colorButton(_ preset: MarkPreset) -> some View {
        let isCurrent = preset.id == presetID
        return Button {
            onInteract()
            guard !isCurrent else { return }
            request.recolor?(preset)
            presetID = preset.id
        } label: {
            PresetBadge(preset: preset, size: 30)
                .overlay(Circle().strokeBorder(Color.primary.opacity(isCurrent ? 0.85 : 0), lineWidth: 2).padding(-3))
                .frame(width: 36, height: 36)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Cambiar a \(preset.name)")
    }

    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "xmark")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Cerrar")
    }
}

/// Coloca los elementos en filas y salta de línea cuando no caben.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? 500, subviews: subviews)
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for i in row.items {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            let extra = rows[rows.count - 1].items.isEmpty ? size.width : size.width + spacing
            if rows[rows.count - 1].width + extra > width, !rows[rows.count - 1].items.isEmpty {
                rows.append(Row())
            }
            let gap: CGFloat = rows[rows.count - 1].items.isEmpty ? 0 : spacing
            rows[rows.count - 1].items.append(i)
            rows[rows.count - 1].width += size.width + gap
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return rows
    }
}
