import SwiftUI
import UIKit

/// Dónde investigar algo que no entendiste: ChatGPT, Gemini o Google.
/// La pregunta se copia al portapapeles (Gemini no deja recibirla en el enlace) y se abre el sitio.
/// La respuesta se pega después en el anexo F «Investigaciones», junto con la página del libro.
enum ResearchEngine: String, CaseIterable, Identifiable {
    case chatGPT = "ChatGPT"
    case gemini = "Gemini"
    case google = "Google"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .chatGPT: return "bubble.left.and.text.bubble.right"
        case .gemini: return "sparkles"
        case .google: return "magnifyingglass"
        }
    }

    static func prompt(for term: String, context: String = "") -> String {
        var p = "Soy residente de cirugía. Explícame de forma clara, breve y con fuentes confiables: «\(term)»."
        let c = context.trimmingCharacters(in: .whitespacesAndNewlines)
        if !c.isEmpty, c != term { p += " Contexto del libro: «\(c.prefix(400))»." }
        p += " Incluye lo que preguntarían en un examen."
        return p
    }

    func url(for term: String, context: String = "") -> URL? {
        let q = { (s: String) in s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s }
        switch self {
        case .chatGPT: return URL(string: "https://chatgpt.com/?q=" + q(Self.prompt(for: term, context: context)))
        case .gemini: return URL(string: "https://gemini.google.com/app")
        case .google: return URL(string: "https://www.google.com/search?q=" + q(term))
        }
    }

    /// Copia la pregunta y abre el sitio.
    func open(term: String, context: String = "") {
        UIPasteboard.general.string = self == .google ? term : Self.prompt(for: term, context: context)
        if let url = url(for: term, context: context) { UIApplication.shared.open(url) }
    }
}

/// Anexo F · Investigaciones: lo que buscaste y lo que te respondieron, con su página.
struct ResearchAnnex: View {
    @ObservedObject var store: NotebookStore
    /// Página del libro abierta ahora (nil si el cuaderno está sin el libro).
    var currentPage: Int?
    var source: String
    let onGo: (Int) -> Void

    @State private var term = ""
    @State private var editing: ResearchNote?
    @State private var answerText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                TextField("¿Qué no entendiste? Escribe la palabra o la pregunta", text: $term, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                HStack(spacing: 8) {
                    ForEach(ResearchEngine.allCases) { engine in
                        Button { ask(engine) } label: {
                            Label(engine.rawValue, systemImage: engine.symbol)
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .disabled(term.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                Text("También puedes seleccionar una palabra en el libro (mantén el dedo sobre ella) y elegir «Preguntar a ChatGPT» o «Preguntar a Gemini». La pregunta se copia sola: en Gemini solo pégala. Después vuelve aquí y toca «Pegar respuesta».")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Divider()
            let list = store.research.sorted { $0.created > $1.created }
            if list.isEmpty {
                Text("Todavía no has investigado nada.")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 24)
            } else {
                ForEach(list) { note in row(note) }
            }
        }
        .alert("Respuesta", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField("Pega o escribe la respuesta", text: $answerText, axis: .vertical)
            Button("Guardar") {
                if let n = editing { store.updateResearch(n.id, answer: answerText) }
                editing = nil
            }
            Button("Cancelar", role: .cancel) { editing = nil }
        } message: {
            Text(editing.map { "«\($0.term.prefix(80))»" } ?? "")
        }
    }

    private func ask(_ engine: ResearchEngine) {
        let t = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        store.addResearch(term: t, answer: "", engine: engine.rawValue, pageIndex: currentPage, source: source)
        engine.open(term: t)
        term = ""
    }

    private func row(_ note: ResearchNote) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "sparkle.magnifyingglass").foregroundStyle(Theme.accent)
                Text(note.term).font(.body.weight(.semibold)).textSelection(.enabled)
                Spacer(minLength: 6)
                if let page = note.pageIndex {
                    Button { onGo(page) } label: {
                        Label("p. \(page + 1)", systemImage: "scope").font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
            HStack(spacing: 6) {
                if !note.engine.isEmpty {
                    Text(note.engine)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color(.tertiarySystemFill)))
                }
                if !note.source.isEmpty {
                    Text(note.source).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(note.created.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if note.answer.isEmpty {
                Text("Aún sin respuesta").font(.callout).foregroundStyle(.secondary).italic()
            } else {
                Text(note.answer).font(.callout).textSelection(.enabled)
            }
            HStack(spacing: 10) {
                Button {
                    if let pasted = UIPasteboard.general.string, !pasted.isEmpty,
                       pasted != ResearchEngine.prompt(for: note.term) {
                        store.updateResearch(note.id, answer: note.answer.isEmpty ? pasted : note.answer + "\n\n" + pasted)
                    } else {
                        answerText = note.answer
                        editing = note
                    }
                } label: { Label("Pegar respuesta", systemImage: "doc.on.clipboard") }
                Button {
                    answerText = note.answer
                    editing = note
                } label: { Label("Editar", systemImage: "pencil") }
                Menu {
                    ForEach(ResearchEngine.allCases) { e in
                        Button { e.open(term: note.term) } label: { Label("Preguntar a \(e.rawValue)", systemImage: e.symbol) }
                    }
                } label: { Label("Volver a preguntar", systemImage: "arrow.clockwise") }
                Spacer()
                Button(role: .destructive) { store.deleteResearch(note.id) } label: { Image(systemName: "trash") }
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.borderless)
            Divider().opacity(0.5)
        }
    }
}
