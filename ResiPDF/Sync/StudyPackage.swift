import PDFKit
import UIKit

/// Paquete de estudio «.resipdf»: tus marcas, etiquetas y banco de preguntas de un libro,
/// en un archivo pequeño para mandar por AirDrop, WhatsApp o correo.
/// Tu compañero lo abre en SU copia del mismo PDF y se SUMA a lo suyo (no se borra nada).
struct StudyPackage: Codable {
    var format = "bisturi-paquete-1"
    var bookTitle: String
    var author: String
    var exported = Date()
    var pageCount: Int
    var marks: [PackedMark]
    var bank: [BankQuestion]

    static let fileExtension = "resipdf"
}

/// Una anotación del PDF guardada como datos (para volver a crearla en otro PDF).
struct PackedMark: Codable {
    var page: Int
    var type: String
    var bounds: [Double]
    var color: String
    var alpha: Double
    var name: String?
    var contents: String?
    var userName: String?
    var interior: String?
    var lineWidth: Double?
    var dashed: Bool?
    var quads: [[Double]]?
    var start: [Double]?
    var end: [Double]?
    var startStyle: Int?
    var endStyle: Int?
    var inkPaths: [[[Double]]]?
    var fontSize: Double?
}

enum StudyPackageIO {
    private static let supported: Set<String> = ["Highlight", "Underline", "StrikeOut", "Squiggly", "Square",
                                                  "Circle", "Line", "Ink", "FreeText", "Text"]

    // MARK: Exportar

    /// Crea el archivo del paquete. `onlyMine`: solo tus marcas (no las de otros del grupo).
    static func export(pdf: PDFDocument, bookName: String, bank: [BankQuestion], onlyMine: Bool = true) throws -> URL {
        var marks: [PackedMark] = []
        for i in 0..<pdf.pageCount {
            guard let page = pdf.page(at: i) else { continue }
            for a in page.annotations {
                guard let type = a.type, supported.contains(type), !MaskStyle.isMask(a) else { continue }
                if onlyMine, !Author.isMine(a.userName) { continue }
                if (a.value(forAnnotationKey: .name) as? String)?.hasPrefix("resiflash:") == true { continue }
                marks.append(pack(a, page: i, type: type))
            }
        }
        let package = StudyPackage(bookTitle: bookName, author: Author.current, pageCount: pdf.pageCount,
                                   marks: marks, bank: bank.filter { !$0.deleted })
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(package)
        let safe = NotebookStore.safeName("\(bookName) — marcas de \(Author.current)")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safe).\(StudyPackage.fileExtension)")
        try data.write(to: url, options: .atomic)
        return url
    }

    private static func pack(_ a: PDFAnnotation, page: Int, type: String) -> PackedMark {
        let b = a.bounds
        var alpha: CGFloat = 1
        a.color.getRed(nil, green: nil, blue: nil, alpha: &alpha)
        var m = PackedMark(page: page, type: type, bounds: [b.minX, b.minY, b.width, b.height].map { Double($0) },
                           color: a.color.withAlphaComponent(1).hexString, alpha: Double(alpha))
        m.name = a.value(forAnnotationKey: .name) as? String
        m.contents = a.contents
        m.userName = a.userName
        m.interior = a.interiorColor.map { $0.withAlphaComponent(1).hexString }
        if let border = a.border {
            m.lineWidth = Double(border.lineWidth)
            m.dashed = border.style == .dashed
        }
        if let q = a.quadrilateralPoints {
            m.quads = q.map { let p = $0.cgPointValue; return [Double(p.x), Double(p.y)] }
        }
        if type == "Line" {
            m.start = [Double(a.startPoint.x), Double(a.startPoint.y)]
            m.end = [Double(a.endPoint.x), Double(a.endPoint.y)]
            m.startStyle = a.startLineStyle.rawValue
            m.endStyle = a.endLineStyle.rawValue
        }
        if type == "Ink" {
            m.inkPaths = (a.paths ?? []).map(points)
        }
        if type == "FreeText" { m.fontSize = Double(a.font?.pointSize ?? 12) }
        return m
    }

    /// Puntos de un trazo (los extremos de cada segmento).
    private static func points(_ path: UIBezierPath) -> [[Double]] {
        var out: [[Double]] = []
        path.cgPath.applyWithBlock { el in
            let e = el.pointee
            let n: Int
            switch e.type {
            case .moveToPoint, .addLineToPoint: n = 1
            case .addQuadCurveToPoint: n = 2
            case .addCurveToPoint: n = 3
            default: n = 0
            }
            if n > 0 {
                let p = e.points[n - 1]
                out.append([Double(p.x), Double(p.y)])
            }
        }
        return out
    }

    // MARK: Importar

    static func read(_ url: URL) throws -> StudyPackage {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let package = try decoder.decode(StudyPackage.self, from: data)
        guard package.format.hasPrefix("bisturi-paquete") else { throw PackageError.notAPackage }
        return package
    }

    /// Suma las marcas del paquete al PDF (las que ya están no se repiten). Devuelve cuántas añadió.
    static func apply(_ package: StudyPackage, to pdf: PDFDocument) -> Int {
        var added = 0
        var known: [Int: Set<String>] = [:]
        for m in package.marks {
            guard m.page < pdf.pageCount, let page = pdf.page(at: m.page), let a = unpack(m) else { continue }
            if known[m.page] == nil { known[m.page] = Set(page.annotations.map(PDFMarksMerge.key)) }
            let k = PDFMarksMerge.key(a)
            guard !(known[m.page]?.contains(k) ?? false) else { continue }
            page.addAnnotation(a)
            known[m.page]?.insert(k)
            added += 1
        }
        return added
    }

    private static func unpack(_ m: PackedMark) -> PDFAnnotation? {
        guard m.bounds.count == 4 else { return nil }
        let r = CGRect(x: m.bounds[0], y: m.bounds[1], width: m.bounds[2], height: m.bounds[3])
        let a = PDFAnnotation(bounds: r, forType: PDFAnnotationSubtype(rawValue: "/" + m.type), withProperties: nil)
        a.color = UIColor(hex: m.color).withAlphaComponent(CGFloat(m.alpha))
        if let name = m.name { a.setValue(name, forAnnotationKey: .name) }
        a.contents = m.contents
        a.userName = m.userName ?? "Compañero"
        if let interior = m.interior { a.interiorColor = UIColor(hex: interior) }
        if let w = m.lineWidth {
            let border = PDFBorder()
            border.lineWidth = CGFloat(w)
            if m.dashed == true {
                border.style = .dashed
                border.dashPattern = [CGFloat(w * 3), CGFloat(w * 2)]
            }
            a.border = border
        }
        if let q = m.quads {
            a.quadrilateralPoints = q.compactMap { $0.count == 2 ? NSValue(cgPoint: CGPoint(x: $0[0], y: $0[1])) : nil }
        }
        if let s = m.start, let e = m.end, s.count == 2, e.count == 2 {
            a.startPoint = CGPoint(x: s[0], y: s[1])
            a.endPoint = CGPoint(x: e[0], y: e[1])
            a.startLineStyle = PDFLineStyle(rawValue: m.startStyle ?? 0) ?? .none
            a.endLineStyle = PDFLineStyle(rawValue: m.endStyle ?? 0) ?? .none
        }
        for pts in m.inkPaths ?? [] where pts.count > 1 {
            let path = UIBezierPath()
            path.move(to: CGPoint(x: pts[0][0], y: pts[0][1]))
            for p in pts.dropFirst() where p.count == 2 { path.addLine(to: CGPoint(x: p[0], y: p[1])) }
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            a.add(path)
        }
        if let size = m.fontSize {
            a.font = UIFont.boldSystemFont(ofSize: CGFloat(size))
            a.fontColor = .black
            a.alignment = .center
        }
        return a
    }
}

enum PackageError: LocalizedError {
    case notAPackage
    var errorDescription: String? { "Ese archivo no es un paquete de estudio de \(Brand.name)." }
}
