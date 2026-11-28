import SwiftUI

/// Círculo de un color con su letra dentro (A = Anatomía, F = Farmacología, ? = Buscar más…).
/// - Resaltar: círculo relleno.
/// - Subrayar: aro del color con la letra subrayada.
struct PresetBadge: View {
    let preset: MarkPreset
    var style: MarkStyle
    var size: CGFloat

    init(preset: MarkPreset, style: MarkStyle? = nil, size: CGFloat) {
        self.preset = preset
        self.style = style ?? preset.style
        self.size = size
    }

    private var filled: Bool { style == .highlight }

    var body: some View {
        let color = Color(preset.color)
        ZStack {
            if filled {
                Circle().fill(color)
            } else {
                Circle().fill(Color(.systemBackground))
                Circle().strokeBorder(color, lineWidth: max(2.5, size * 0.11))
            }
            mark
                .foregroundStyle(filled ? Self.ink(on: preset.color) : color)
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder
    private var mark: some View {
        if let symbol = preset.badgeSymbol {
            VStack(spacing: 0) {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.42, weight: .heavy))
                if style == .underline {
                    Capsule().frame(width: size * 0.4, height: max(1.5, size * 0.06))
                }
            }
        } else {
            let letters = preset.badge
            Text(letters)
                .font(.system(size: size * (letters.count > 1 ? 0.36 : 0.46), weight: .heavy, design: .rounded))
                .underline(style == .underline)
                .strikethrough(style == .strikeOut)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, size * 0.08)
        }
    }

    /// Letra oscura sobre colores claros y blanca sobre colores oscuros.
    static func ink(on color: UIColor) -> Color {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        let luminance = 0.299 * r + 0.587 * g + 0.114 * b
        return luminance > 0.6 ? Color.black.opacity(0.78) : Color.white
    }
}
