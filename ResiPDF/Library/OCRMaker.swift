import SwiftUI
import PDFKit
import Vision
import CoreText

/// OCR para libros escaneados: crea una COPIA del PDF con el texto reconocido (capa invisible)
/// debajo de cada página. El original no se toca. En la copia ya se puede resaltar, subrayar
/// ajustado al texto, buscar y hacer tarjetas. Todo ocurre en el iPad (sin internet).
enum OCRMaker {
    static let suffix = " (OCR)"

    /// true si las primeras páginas casi no tienen texto (libro escaneado o fotografiado).
    static func looksScanned(_ pdf: PDFDocument) -> Bool {
        let n = min(pdf.pageCount, 8)
        guard n > 0 else { return false }
        var empty = 0
        for i in 0..<n {
            let text = pdf.page(at: i)?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if text.count < 20 { empty += 1 }
        }
        return empty * 2 > n
    }

    /// Dónde se guarda la copia: carpeta «Libros con OCR» dentro de la carpeta ResiPDF (iCloud si la conectaste).
    static func destination(for bookName: String) -> URL {
        SyncFolder.shared.root
            .appendingPathComponent("Libros con OCR", isDirectory: true)
            .appendingPathComponent(bookName + suffix + ".pdf")
    }

    /// Reconoce el texto de todas las páginas y escribe la copia. Llama a `progress` con (hechas, total).
    /// Devuelve la URL de la copia.
    static func run(pdfData: Data, bookName: String,
                    isCancelled: @escaping () -> Bool,
                    progress: @escaping (Int, Int) -> Void) throws -> URL {
        guard let source = PDFDocument(data: pdfData) else { throw OCRError.unreadable }
        // Las marcas se copian aparte (como anotaciones editables), no se «pintan» en la página.
        var savedAnnotations: [[PDFAnnotation]] = []
        for i in 0..<source.pageCount {
            guard let page = source.page(at: i) else { savedAnnotations.append([]); continue }
            let anns = page.annotations
            savedAnnotations.append(anns)
            anns.forEach { page.removeAnnotation($0) }
        }

        let total = source.pageCount
        let out = NSMutableData()
        UIGraphicsBeginPDFContextToData(out, .zero, [kCGPDFContextCreator as String: "ResiPDF (OCR)"])
        for i in 0..<total {
            if isCancelled() { UIGraphicsEndPDFContext(); throw OCRError.cancelled }
            autoreleasepool {
                guard let page = source.page(at: i) else { return }
                let box = page.bounds(for: .mediaBox)
                UIGraphicsBeginPDFPageWithInfo(CGRect(origin: .zero, size: box.size), nil)
                guard let ctx = UIGraphicsGetCurrentContext() else { return }
                // 1) La página original tal cual (vectorial, sin perder calidad).
                ctx.saveGState()
                ctx.translateBy(x: 0, y: box.height)
                ctx.scaleBy(x: 1, y: -1)
                page.draw(with: .mediaBox, to: ctx)
                ctx.restoreGState()
                // 2) El texto reconocido, invisible, en su sitio.
                for line in recognize(page, box: box) {
                    drawInvisible(line.text, in: line.rect, ctx: ctx)
                }
            }
            DispatchQueue.main.async { progress(i + 1, total) }
        }
        UIGraphicsEndPDFContext()

        guard let result = PDFDocument(data: out as Data) else { throw OCRError.unreadable }
        // 3) Las marcas que ya tenías vuelven como anotaciones (mismo sitio).
        for i in 0..<min(total, result.pageCount) {
            guard let page = result.page(at: i), let original = source.page(at: i) else { continue }
            let origin = original.bounds(for: .mediaBox).origin
            for a in savedAnnotations[i] {
                guard let copy = a.copy() as? PDFAnnotation else { continue }
                copy.bounds = copy.bounds.offsetBy(dx: -origin.x, dy: -origin.y)
                page.addAnnotation(copy)
            }
        }
        guard let data = result.dataRepresentation() else { throw OCRError.unreadable }
        let url = destination(for: bookName)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try CoordinatedFile.write(data, to: url)
        return url
    }

    private struct Line {
        let text: String
        /// En coordenadas de la página nueva (origen arriba a la izquierda).
        let rect: CGRect
    }

    /// Vision: texto en español e inglés, con corrección de idioma.
    private static func recognize(_ page: PDFPage, box: CGRect) -> [Line] {
        let longest: CGFloat = 2400
        let scale = longest / max(box.width, box.height)
        let size = CGSize(width: box.width * scale, height: box.height * scale)
        guard let image = page.thumbnail(of: size, for: .mediaBox).cgImage else { return [] }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["es-ES", "en-US"]
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        } catch {
            return []
        }
        let results = request.results ?? []
        return results.compactMap { obs in
            guard let text = obs.topCandidates(1).first?.string, !text.isEmpty else { return nil }
            let b = obs.boundingBox   // normalizado, origen abajo a la izquierda
            let rect = CGRect(x: b.minX * box.width, y: (1 - b.maxY) * box.height,
                              width: b.width * box.width, height: b.height * box.height)
            return Line(text: text, rect: rect)
        }
    }

    /// Escribe el texto sin que se vea, estirado para ocupar exactamente el renglón.
    private static func drawInvisible(_ text: String, in rect: CGRect, ctx: CGContext) {
        guard rect.width > 1, rect.height > 1 else { return }
        let fontSize = rect.height * 0.85
        let font = CTFontCreateWithName("Helvetica" as CFString, fontSize, nil)
        let attributed = NSAttributedString(string: text, attributes: [.font: font])
        let line = CTLineCreateWithAttributedString(attributed)
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
        guard width > 0 else { return }
        ctx.saveGState()
        ctx.setTextDrawingMode(.invisible)
        ctx.textMatrix = .identity
        // El contexto de UIKit está invertido: se voltea solo para el texto.
        ctx.translateBy(x: rect.minX, y: rect.maxY - descent)
        ctx.scaleBy(x: rect.width / width, y: -1)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
}

enum OCRError: LocalizedError {
    case unreadable, cancelled
    var errorDescription: String? {
        switch self {
        case .unreadable: return "No se pudo leer el PDF."
        case .cancelled: return "Cancelado."
        }
    }
}

/// Ventana del OCR: explica qué hace, muestra el avance y abre la copia al terminar.
struct OCRSheet: View {
    let pdf: PDFDocument
    let bookName: String
    var onDone: (URL) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var running = false
    @State private var done = 0
    @State private var total = 0
    @State private var error: String?
    @State private var cancelFlag = CancelFlag()

    final class CancelFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        var isSet: Bool { lock.lock(); defer { lock.unlock() }; return value }
        func set() { lock.lock(); value = true; lock.unlock() }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: "text.viewfinder")
                    .font(.system(size: 54))
                    .foregroundStyle(Theme.accent)
                Text("Reconocer el texto (OCR)").font(.title2.weight(.bold))
                Text("Se crea una COPIA de «\(bookName)» con el texto reconocido. En la copia podrás resaltar y subrayar ajustado al texto, buscar y hacer tarjetas. El libro original no se modifica y tus marcas pasan a la copia.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 480)
                if running {
                    ProgressView(value: Double(done), total: Double(max(total, 1)))
                        .frame(maxWidth: 420)
                    Text("Página \(done) de \(total)…  Puedes dejar el iPad conectado; los libros grandes tardan varios minutos.")
                        .font(.footnote).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                } else {
                    Label("Se guardará en ResiPDF › Libros con OCR", systemImage: "folder")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button {
                        start()
                    } label: {
                        Label("Crear copia con texto (\(pdf.pageCount) páginas)", systemImage: "wand.and.stars")
                            .frame(maxWidth: 360)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                if let error {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }
            }
            .padding(28)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(running ? "Detener" : "Cerrar") {
                        cancelFlag.set()
                        dismiss()
                    }
                }
            }
        }
        .interactiveDismissDisabled(running)
        .tint(Theme.accent)
    }

    private func start() {
        guard let data = pdf.dataRepresentation() else { error = "No se pudo leer el PDF."; return }
        running = true
        total = pdf.pageCount
        done = 0
        error = nil
        UIApplication.shared.isIdleTimerDisabled = true
        let flag = cancelFlag
        let name = bookName
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result<URL, Error>(catching: {
                try OCRMaker.run(pdfData: data, bookName: name,
                                 isCancelled: { flag.isSet },
                                 progress: { d, t in done = d; total = t })
            })
            DispatchQueue.main.async {
                UIApplication.shared.isIdleTimerDisabled = false
                running = false
                switch result {
                case .success(let url): onDone(url)
                case .failure(let e):
                    if case OCRError.cancelled = e { return }
                    error = "No se pudo crear la copia: \(e.localizedDescription)"
                }
            }
        }
    }
}
