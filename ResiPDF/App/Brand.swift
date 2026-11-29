import SwiftUI

/// Nombre de la app: un acrónimo al estilo de J.A.R.V.I.S. o F.R.I.D.A.Y. de Tony Stark.
/// Para cambiarlo, basta con editar este archivo.
enum Brand {
    static let name = "BISTURÍ"
    static let dotted = "B.I.S.T.U.R.Í."
    static let tagline = "Tu asistente de estudio para la residencia"

    struct Letter: Identifiable {
        let letter: String
        let word: String
        let meaning: String
        let symbol: String
        var id: String { letter + word }
    }

    /// B.I.S.T.U.R.Í. = Biblioteca Inteligente de Subrayado, Tarjetas, Ubicación, Repaso e Investigación.
    static let letters: [Letter] = [
        Letter(letter: "B", word: "Biblioteca", meaning: "Tus libros y capítulos con portada, donde te quedaste.", symbol: "books.vertical.fill"),
        Letter(letter: "I", word: "Inteligente", meaning: "Clasifica tus marcas por materia y arma tu guía sola.", symbol: "brain.head.profile"),
        Letter(letter: "S", word: "Subrayado", meaning: "Resalta la idea, subraya el concepto: cada color con su letra.", symbol: "highlighter"),
        Letter(letter: "T", word: "Tarjetas", meaning: "Tus marcas se vuelven tarjetas con repaso espaciado.", symbol: "rectangle.on.rectangle.angled"),
        Letter(letter: "U", word: "Ubicación", meaning: "De cada duda o pregunta vuelves directo a su lugar en el libro.", symbol: "scope"),
        Letter(letter: "R", word: "Repaso", meaning: "Examen de práctica, racha diaria y banco de preguntas del grupo.", symbol: "arrow.triangle.2.circlepath"),
        Letter(letter: "Í", word: "Investigación", meaning: "Busca más en StatPearls, PubMed, Radiopaedia y otras fuentes.", symbol: "magnifyingglass"),
    ]

    static let meaning = "Biblioteca Inteligente de Subrayado, Tarjetas, Ubicación, Repaso e Investigación"
}

/// Primera pantalla de la bienvenida: qué significa B.I.S.T.U.R.Í.
struct BrandIntroPage: View {
    @State private var shown = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Image(systemName: "staroflife.fill")
                    .font(.system(size: 46, weight: .bold))
                    .foregroundStyle(Theme.accent.gradient)
                    .padding(.top, 40)
                Text("Bienvenido a")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.secondary)
                Text(Brand.dotted)
                    .font(.system(size: 44, weight: .heavy, design: .rounded))
                    .kerning(2)
                    .foregroundStyle(Theme.accent.gradient)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text("Como J.A.R.V.I.S., pero para la residencia. Cada letra es algo que hace por ti:")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 520)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(Brand.letters.enumerated()), id: \.element.id) { i, l in
                        HStack(alignment: .top, spacing: 14) {
                            Text(l.letter)
                                .font(.system(size: 28, weight: .heavy, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(width: 46, height: 46)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.accent.gradient))
                            VStack(alignment: .leading, spacing: 2) {
                                Label(l.word, systemImage: l.symbol)
                                    .font(.headline)
                                Text(l.meaning)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .opacity(i < shown ? 1 : 0)
                        .offset(x: i < shown ? 0 : -24)
                    }
                }
                .frame(maxWidth: 520)
                .padding(.top, 6)
                Text(Brand.tagline)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .padding(.top, 8)
                Text("Versión \(AppVersion.current)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 30)
            }
            .padding(.horizontal, 24)
        }
        .task {
            // Las letras aparecen una a una, como el arranque de un asistente.
            for i in 1...Brand.letters.count {
                try? await Task.sleep(nanoseconds: 180_000_000)
                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { shown = i }
            }
        }
    }
}
