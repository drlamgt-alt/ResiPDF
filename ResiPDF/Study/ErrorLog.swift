import SwiftUI
import PhotosUI
import Vision

/// Cuaderno de errores: las preguntas que fallaste en un banco externo (TrueLearn, ENARM, SCORE, simulacros…).
/// Cada error lleva su tema y el motivo; con la respuesta correcta se vuelve tarjeta de repaso.
enum ErrorReasons {
    static let all = ["No lo sabía", "Lo olvidé", "Confundí conceptos", "Leí mal la pregunta",
                      "Dudé y cambié la respuesta", "Error de cálculo"]
    static let banks = ["TrueLearn", "ENARM", "SCORE", "ABSITE", "Examen USAC", "Examen IGSS", "Simulacro", "Otro"]
}

/// Texto de una foto (pregunta de un banco, pantalla, hoja impresa). Sin internet.
enum ImageOCR {
    static func text(from image: UIImage) async -> String {
        guard let cg = image.cgImage else { return "" }
        let orientation = image.cgOrientation
        return await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["es-ES", "en-US"]
            request.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: cg, orientation: orientation)
            guard (try? handler.perform([request])) != nil else { return "" }
            return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        }.value
    }
}

private extension UIImage {
    var cgOrientation: CGImagePropertyOrientation {
        switch imageOrientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }
}

/// Formulario para anotar (o editar) un error.
struct ErrorEditor: View {
    let initial: BankQuestion
    let onSave: (BankQuestion) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var question = ""
    @State private var answer = ""
    @State private var reason = ErrorReasons.all[0]
    @State private var topic = ""
    @State private var bank = ErrorReasons.banks[0]
    @State private var page = ""
    @State private var photo: PhotosPickerItem?
    @State private var reading = false
    @State private var showCamera = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label("Leer la pregunta de una foto o captura", systemImage: "text.viewfinder")
                    }
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { showCamera = true } label: {
                            Label("Tomar foto", systemImage: "camera")
                        }
                    }
                    if reading { ProgressView("Leyendo el texto…") }
                } footer: {
                    Text("Captura de pantalla de TrueLearn o foto del simulacro: el texto se lee en el iPad, sin internet.")
                }
                Section("Pregunta que fallaste") {
                    TextField("Pega o escribe la pregunta", text: $question, axis: .vertical)
                        .lineLimit(3...10)
                }
                Section("Respuesta correcta (y por qué)") {
                    TextField("Con la respuesta se vuelve tarjeta de repaso", text: $answer, axis: .vertical)
                        .lineLimit(2...8)
                }
                Section("¿Por qué la fallaste?") {
                    Picker("Motivo", selection: $reason) {
                        ForEach(ErrorReasons.all, id: \.self) { Text($0) }
                    }
                    .pickerStyle(.menu)
                }
                Section("Tema y origen") {
                    TextField("Tema (ej. Apendicitis, Hernias, Trauma)", text: $topic)
                    Picker("Banco", selection: $bank) {
                        ForEach(ErrorReasons.banks, id: \.self) { Text($0) }
                    }
                    TextField("Página del libro donde se estudia (opcional)", text: $page).keyboardType(.numberPad)
                }
            }
            .navigationTitle(initial.question.isEmpty ? "Anotar error" : "Editar error")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        var q = initial
                        q.kind = "error"
                        q.question = question
                        q.answer = answer
                        q.reason = reason
                        q.topic = topic.trimmingCharacters(in: .whitespaces)
                        q.citation = bank
                        q.pageIndex = Int(page).flatMap { $0 > 0 ? $0 - 1 : nil }
                        onSave(q)
                        dismiss()
                    }
                    .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                question = initial.question
                answer = initial.answer
                if !initial.reason.isEmpty { reason = initial.reason }
                topic = initial.topic
                if !initial.citation.isEmpty { bank = initial.citation }
                page = initial.pageIndex.map { String($0 + 1) } ?? ""
            }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                reading = true
                Task {
                    defer { reading = false; photo = nil }
                    guard let data = try? await item.loadTransferable(type: Data.self),
                          let image = UIImage(data: data) else { return }
                    await read(image)
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { image in
                    showCamera = false
                    guard let image else { return }
                    reading = true
                    Task { await read(image); reading = false }
                }
                .ignoresSafeArea()
            }
        }
    }

    private func read(_ image: UIImage) async {
        let text = await ImageOCR.text(from: image)
        guard !text.isEmpty else { return }
        question = question.isEmpty ? text : question + "\n" + text
    }
}

/// Cámara del sistema (para fotografiar la pregunta).
struct CameraPicker: UIViewControllerRepresentable {
    var onPick: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onPick: (UIImage?) -> Void
        init(onPick: @escaping (UIImage?) -> Void) { self.onPick = onPick }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onPick(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onPick(nil) }
    }
}

/// Cuaderno «Mis errores»: junta los errores que anotas desde el inicio (sin abrir un libro).
enum ErrorsNotebook {
    static let name = "Mis errores"
    static func store() -> NotebookStore { NotebookStore(bookName: name) }
}

extension NotebookStore: Identifiable {
    var id: ObjectIdentifier { ObjectIdentifier(self) }
}
