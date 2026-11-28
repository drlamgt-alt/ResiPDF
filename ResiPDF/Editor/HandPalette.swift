import SwiftUI

/// Columna grande de colores en el lado de la mano libre.
/// Aparece al dejar el Pencil quieto sobre la página: eliges con la otra mano y sigues marcando.
struct HandPalette: View {
    @ObservedObject var editor: EditorState
    @EnvironmentObject private var store: SettingsStore
    /// Espacio extra si el dock está en ese mismo borde.
    var edgeInset: CGFloat = 0

    @State private var lastTouch = Date()

    private var onLeft: Bool { store.settings.writingHand.freeEdge == .left }

    var body: some View {
        HStack(spacing: 0) {
            if !onLeft { Spacer(minLength: 0) }
            column
                .padding(onLeft ? .leading : .trailing, 14 + edgeInset)
                .transition(.move(edge: onLeft ? .leading : .trailing).combined(with: .opacity))
            if onLeft { Spacer(minLength: 0) }
        }
        .frame(maxHeight: .infinity)
        // Se cierra sola si no la usas.
        .task(id: lastTouch) {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if Date().timeIntervalSince(lastTouch) >= 3.9, !ProcessInfo.processInfo.arguments.contains("-demo") {
                withAnimation(.spring(response: 0.3)) { editor.handPaletteVisible = false }
            }
        }
    }

    private var column: some View {
        VStack(alignment: onLeft ? .leading : .trailing, spacing: 8) {
            Text("Elige con esta mano")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
            ForEach(store.settings.presets) { preset in
                colorButton(preset)
            }
            Divider().padding(.vertical, 2)
            Button {
                lastTouch = Date()
                withAnimation(.spring(response: 0.25)) { editor.toggleStyle(store: store) }
            } label: {
                row(symbol: editor.styleSwap ? "underline" : "highlighter",
                    title: editor.styleSwap ? "Subrayando" : "Resaltando",
                    detail: "Toca para cambiar",
                    tint: Theme.accent, selected: false)
            }
            .buttonStyle(.plain)
            Button {
                withAnimation(.spring(response: 0.3)) { editor.handPaletteVisible = false }
            } label: {
                Label("Cerrar", systemImage: "xmark")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .frame(width: 250)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color(.separator).opacity(0.4), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.2), radius: 20, y: 8)
    }

    private func colorButton(_ preset: MarkPreset) -> some View {
        let selected = editor.tool == .preset(preset.id)
        let style = editor.effectiveStyle(of: preset)
        return Button {
            editor.select(.preset(preset.id), store: store)
            UISelectionFeedbackGenerator().selectionChanged()
            // Si el Pencil ya no está apoyado, se cierra al elegir; si sigue apoyado,
            // se cierra en cuanto empiezas a marcar.
            withAnimation(.spring(response: 0.3).delay(0.15)) { editor.handPaletteVisible = false }
        } label: {
            HStack(spacing: 12) {
                PresetBadge(preset: preset, style: style, size: 40)
                    .overlay(Circle().strokeBorder(Color.primary.opacity(selected ? 0.9 : 0), lineWidth: 3).padding(-4))
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 1) {
                    Text(preset.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(style.label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(preset.name), \(preset.style.label)")
    }

    private func row(symbol: String, title: String, detail: String, tint: Color, selected: Bool) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(tint)
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.25), radius: 1)
            }
            .frame(width: 44, height: 44)
            .overlay(Circle().strokeBorder(Color.primary.opacity(selected ? 0.9 : 0), lineWidth: 3).padding(-4))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .frame(minHeight: 52)
        .background(RoundedRectangle(cornerRadius: 14).fill(selected ? tint.opacity(0.18) : Color.clear))
        .contentShape(Rectangle())
    }
}
