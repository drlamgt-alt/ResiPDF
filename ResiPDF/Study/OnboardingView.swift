import SwiftUI

/// Bienvenida de 4 pantallas (solo la primera vez): qué significa B.I.S.T.U.R.Í., colores, Pencil y estudio.
struct OnboardingView: View {
    static let seenKey = "ResiPDF.bienvenidaVista.v2"

    @EnvironmentObject private var store: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                BrandIntroPage().tag(0)
                colors.tag(1)
                pencil.tag(2)
                study.tag(3)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            Button {
                if page < 3 { withAnimation { page += 1 } } else { finish() }
            } label: {
                Text(page == 0 ? "Conocer \(Brand.name)" : page < 3 ? "Siguiente" : "Empezar a estudiar")
                    .font(.headline)
                    .frame(maxWidth: 420)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.horizontal, 32)
            .padding(.bottom, 28)
            .padding(.top, 8)
        }
        .background(Color(.systemGroupedBackground))
        .overlay(alignment: .topTrailing) {
            if page < 3 {
                Button("Saltar") { finish() }
                    .padding(20)
            }
        }
        .tint(Theme.accent)
        .interactiveDismissDisabled()
    }

    private func finish() {
        UserDefaults.standard.set(true, forKey: Self.seenKey)
        dismiss()
    }

    private func pageLayout<Content: View>(symbol: String, title: String, subtitle: String,
                                           @ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: symbol)
                    .font(.system(size: 54, weight: .semibold))
                    .foregroundStyle(Theme.accent.gradient)
                    .padding(.top, 48)
                Text(title)
                    .font(.largeTitle.weight(.bold))
                    .multilineTextAlignment(.center)
                Text(subtitle)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 560)
                content()
                    .frame(maxWidth: 560)
                    .padding(.top, 8)
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 60)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Páginas

    private var colors: some View {
        pageLayout(symbol: "highlighter",
                   title: "Subraya con significado",
                   subtitle: "Cada color dice qué harás con esa información al repasar.") {
            VStack(spacing: 0) {
                ForEach(store.settings.presets.prefix(7)) { preset in
                    HStack(spacing: 12) {
                        Circle().fill(Color(preset.color)).frame(width: 22, height: 22)
                        Text(preset.name).font(.body.weight(.semibold))
                        Spacer()
                        Text(preset.style.label).font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 9)
                    .padding(.horizontal, 14)
                    Divider().padding(.leading, 48)
                }
            }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private var pencil: some View {
        pageLayout(symbol: "applepencil.tip",
                   title: "El Pencil marca, el dedo navega",
                   subtitle: "Puedes apoyar la mano en la pantalla sin miedo.") {
            VStack(alignment: .leading, spacing: 14) {
                tip("hand.tap", "Doble toque en el Pencil", "Cambia entre resaltar y subrayar con el mismo color.")
                tip("circle.dashed", "Mantén el dedo en la página", "Aparece la rueda de colores: desliza hasta el color y suelta.")
                tip("applepencil.and.scribble", "Deja el Pencil quieto", "Aparecen los colores del lado de tu otra mano: elige con ella y sigue marcando.")
                tip("arrow.uturn.backward", "Toque con 2 dedos", "Deshace. Con 3 dedos, rehace.")
            }
        }
    }

    private var study: some View {
        pageLayout(symbol: "brain.head.profile",
                   title: "Tus marcas se vuelven estudio",
                   subtitle: "Sin pasar nada en limpio: todo se arma solo.") {
            VStack(alignment: .leading, spacing: 14) {
                tip("list.star", "Guía de estudio por temas", "Tus marcas ordenadas según el índice del libro, con las preguntas primero.")
                tip("rectangle.on.rectangle.angled", "Tarjetas con repaso espaciado", "La frase del libro con un hueco. La app te dice qué repasar cada día.")
                tip("checklist", "Examen de práctica", "Preguntas al azar de tus libros, con puntaje y temas para reforzar.")
                tip("book.pages", "Cuaderno junto al libro", "Hojas Cornell, caso clínico y más. Recorta figuras del PDF y pégalas.")
            }
        }
    }

    private func tip(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(Theme.accent)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}
