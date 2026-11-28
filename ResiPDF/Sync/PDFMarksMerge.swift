import PDFKit

/// Si marcaste el mismo libro en dos dispositivos sin conexión, iCloud guarda dos versiones
/// del PDF «en conflicto». Aquí se SUMAN las marcas de todas las versiones: ninguna se pierde.
enum PDFMarksMerge {
    /// Añade a `pdf` las marcas que solo están en las versiones en conflicto de `url`.
    /// Devuelve cuántas añadió y las versiones (para marcarlas resueltas después de guardar).
    static func mergeConflicts(into pdf: PDFDocument, url: URL) -> (added: Int, versions: [NSFileVersion]) {
        let versions = ICloudConflicts.versions(of: url)
        var added = 0
        for v in versions {
            guard let data = ICloudConflicts.data(of: v), let other = PDFDocument(data: data) else { continue }
            added += merge(from: other, into: pdf)
        }
        return (added, versions)
    }

    /// Copia a `target` las anotaciones de `source` que no tenga (misma página).
    @discardableResult
    static func merge(from source: PDFDocument, into target: PDFDocument) -> Int {
        var added = 0
        for i in 0..<min(source.pageCount, target.pageCount) {
            guard let from = source.page(at: i), let to = target.page(at: i) else { continue }
            var known = Set(to.annotations.map(key))
            for a in from.annotations where a.type != "Link" && a.type != "Widget" && a.type != "Popup" {
                let k = key(a)
                guard !known.contains(k), let copy = a.copy() as? PDFAnnotation else { continue }
                to.addAnnotation(copy)
                known.insert(k)
                added += 1
            }
        }
        return added
    }

    /// Identidad de una anotación: su nombre (/NM) si lo tiene; si no, tipo + posición.
    static func key(_ a: PDFAnnotation) -> String {
        if let name = a.value(forAnnotationKey: .name) as? String, !name.isEmpty {
            // Las etiquetas van después de «|»: la misma marca con otras etiquetas es la misma marca.
            return "nm:" + (name.components(separatedBy: "|").first ?? name)
        }
        let b = a.bounds
        return "\(a.type ?? "?")|\(Int(b.minX))|\(Int(b.minY))|\(Int(b.width))|\(Int(b.height))|\(a.contents ?? "")"
    }
}

extension PDFMarksMerge {
    /// Identidades de todas las marcas del PDF (al abrirlo).
    static func keys(of pdf: PDFDocument) -> Set<String> {
        var out = Set<String>()
        for i in 0..<pdf.pageCount { pdf.page(at: i)?.annotations.forEach { out.insert(key($0)) } }
        return out
    }

    /// Antes de guardar: añade las marcas que OTRO dispositivo guardó mientras leías
    /// (están en el archivo pero no estaban cuando lo abriste). Las que borraste tú no vuelven.
    @discardableResult
    static func mergeNew(from disk: PDFDocument, into target: PDFDocument, openedWith base: Set<String>) -> Int {
        var added = 0
        for i in 0..<min(disk.pageCount, target.pageCount) {
            guard let from = disk.page(at: i), let to = target.page(at: i) else { continue }
            var known = Set(to.annotations.map(key))
            for a in from.annotations where a.type != "Link" && a.type != "Widget" && a.type != "Popup" {
                let k = key(a)
                guard !base.contains(k), !known.contains(k), let copy = a.copy() as? PDFAnnotation else { continue }
                to.addAnnotation(copy)
                known.insert(k)
                added += 1
            }
        }
        return added
    }
}
