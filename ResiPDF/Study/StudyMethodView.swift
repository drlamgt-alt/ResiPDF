import SwiftUI

/// «Cómo estudian los mejores»: las técnicas con más evidencia y dónde están en ResiPDF.
struct StudyMethodView: View {
    @Environment(\.dismiss) private var dismiss

    private struct Technique: Identifiable {
        let id = UUID()
        let symbol: String
        let name: String
        let evidence: String
        let what: String
        let inApp: String
        let color: Color
    }

    private let techniques: [Technique] = [
        Technique(symbol: "brain.head.profile", name: "Recuerdo activo (autoevaluación)",
                  evidence: "Utilidad ALTA",
                  what: "Sacar la información de tu memoria, sin mirar, fija mucho más que releer. Equivocarte y corregir también ayuda.",
                  inApp: "Tarjetas con la frase del libro con un hueco, tapas de autoevaluación, hojas «Preguntas y respuestas» y examen de práctica.",
                  color: .purple),
        Technique(symbol: "calendar.badge.clock", name: "Repaso espaciado",
                  evidence: "Utilidad ALTA",
                  what: "Repasar justo antes de olvidar, con intervalos cada vez más largos (1 día, 3 días, 1 semana…). Rinde mucho más que estudiar todo de golpe.",
                  inApp: "«Hoy te tocan N tarjetas» en Cuadernos. Otra vez / Difícil / Bien / Fácil ajustan cuándo vuelve cada tarjeta.",
                  color: .blue),
        Technique(symbol: "questionmark.bubble", name: "Preguntarte por qué",
                  evidence: "Utilidad MODERADA",
                  what: "Explicar por qué algo es cierto y cómo se conecta con lo que ya sabes (elaboración y autoexplicación).",
                  inApp: "Materias: cada marca trae preguntas guía (¿qué lo irriga?, ¿qué pasa si falla?, ¿con qué lo confundes?). Respóndelas en voz alta.",
                  color: .orange),
        Technique(symbol: "shuffle", name: "Práctica intercalada",
                  evidence: "Utilidad MODERADA",
                  what: "Mezclar temas y materias al practicar te enseña a reconocer qué tipo de problema es, como en el examen real.",
                  inApp: "El examen de práctica mezcla preguntas de todos tus libros y materias.",
                  color: .green),
        Technique(symbol: "person.wave.2", name: "Técnica Feynman",
                  evidence: "Basada en la autoexplicación",
                  what: "Explica el tema como a un estudiante de primer año, sin mirar. Donde te trabes está lo que no entiendes: vuelve al libro solo por eso.",
                  inApp: "Hoja «Técnica Feynman» en el cuaderno.",
                  color: .pink),
        Technique(symbol: "photo.on.rectangle", name: "Palabras + imagen",
                  evidence: "Codificación dual",
                  what: "Combinar texto con esquemas, dibujos y figuras (sobre todo en anatomía e histología) da dos caminos para recordar.",
                  inApp: "Recorta figuras del libro, la «Ficha anatómica» con espacio para dibujar y la hoja de puntos para mapas.",
                  color: .teal),
        Technique(symbol: "doc.text.below.ecg", name: "Resumir para recuperar, no para copiar",
                  evidence: "Subrayar y releer solos: utilidad BAJA",
                  what: "Subrayar y releer por sí solos dan sensación de que sabes, pero se olvida rápido. Por eso cada color de ResiPDF se convierte en algo que te pregunta.",
                  inApp: "Cada color va a la guía de estudio y a las tarjetas. Al final del tema, el «Resumen de 1 página» escrito sin mirar.",
                  color: .indigo),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Lo que mejor funciona según la investigación en psicología del aprendizaje (Dunlosky y cols., 2013; Roediger y Karpicke, 2006; Cepeda y cols., 2006) y lo que hacen los estudiantes de medicina con mejores resultados.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    routine
                    ForEach(techniques) { t in card(t) }
                }
                .padding(24)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Cómo estudian los mejores")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } }
            }
        }
        .tint(Theme.accent)
    }

    /// La rutina recomendada, en 4 pasos.
    private var routine: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("TU RUTINA CON RESIPDF").font(.caption.weight(.bold)).kerning(1).foregroundStyle(.white.opacity(0.85))
            step(1, "Lee y marca con significado", "Amarillo = idea, violeta = pregunta, rojo = memorizar… Poco: una idea por párrafo.")
            step(2, "Cierra el libro y explícalo", "Hoja Feynman o Resumen de 1 página, sin mirar. Lo que no sale, vuelve a buscarlo.")
            step(3, "Repasa tus tarjetas cada día", "10–20 minutos. La app decide qué toca para que no olvides.")
            step(4, "Ponte a prueba mezclando", "Examen de práctica cada semana. Refuerza los temas débiles que te marca la app.")
        }
        .foregroundStyle(.white)
        .padding(20)
        .background(LinearGradient(colors: [Theme.accent, Color(red: 0.45, green: 0.30, blue: 0.80)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func step(_ n: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)")
                .font(.headline)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.white.opacity(0.22)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).opacity(0.88)
            }
        }
    }

    private func card(_ t: Technique) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: t.symbol)
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(t.color.gradient, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.name).font(.headline)
                    Text(t.evidence).font(.caption.weight(.semibold)).foregroundStyle(t.color)
                }
            }
            Text(t.what).font(.subheadline)
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "arrow.turn.down.right").foregroundStyle(.secondary)
                Text(t.inApp).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}
