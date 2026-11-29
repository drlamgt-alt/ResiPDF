import Foundation
import PencilKit

/// Identificador de ESTE dispositivo (para el reloj de versiones de cada hoja).
enum DeviceID {
    static let current: String = {
        let key = "ResiPDF.dispositivo"
        if let id = UserDefaults.standard.string(forKey: key) { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: key)
        return id
    }()
}

/// Reloj vectorial: «cuántos cambios de cada dispositivo conozco».
enum VersionClock {
    /// true si `a` ya incluye todo lo que sabe `b`.
    static func dominates(_ a: [String: Int], _ b: [String: Int]) -> Bool {
        b.allSatisfy { a[$0.key, default: 0] >= $0.value }
    }

    static func max(_ a: [String: Int], _ b: [String: Int]) -> [String: Int] {
        a.merging(b) { Swift.max($0, $1) }
    }
}

/// Une dos versiones de un cuaderno SIN PERDER NADA:
/// - Hojas: si solo un dispositivo cambió una hoja, gana ese. Si los dos la cambiaron sin
///   conexión, se juntan los trazos de ambos y las imágenes de ambos.
/// - Hojas nuevas de cualquiera de los dos se conservan, en su sitio.
/// - Hojas borradas: se borran, salvo que el otro dispositivo las haya editado después.
/// - Tarjetas: gana el repaso más reciente de cada tarjeta; la racha suma lo de ambos.
/// - Lo repasado, las figuras y las etiquetas se suman.
enum NotebookMerge {
    static func merge(_ local: Notebook, _ remote: Notebook) -> Notebook {
        let newer = local.modified >= remote.modified ? local : remote
        var out = newer

        // Borrados conocidos por cualquiera de los dos.
        var tombstones = local.deletedPages
        for (id, v) in remote.deletedPages { tombstones[id] = VersionClock.max(tombstones[id] ?? [:], v) }
        out.deletedPages = tombstones

        // Hojas: unión por id, conservando el orden.
        let localByID = Dictionary(local.pages.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let remoteByID = Dictionary(remote.pages.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var order = newer.pages.map(\.id)
        let other = newer.modified == local.modified ? remote.pages : local.pages
        for (i, page) in other.enumerated() where !order.contains(page.id) {
            // Va detrás de la hoja que tenía antes en el otro dispositivo.
            let previous = other[..<i].last { order.contains($0.id) }
            if let previous, let j = order.firstIndex(of: previous.id) {
                order.insert(page.id, at: j + 1)
            } else {
                order.insert(page.id, at: Swift.min(i, order.count))
            }
        }
        out.pages = order.compactMap { id -> NotebookPage? in
            let page: NotebookPage
            switch (localByID[id], remoteByID[id]) {
            case let (l?, r?): page = mergePage(l, r)
            case let (l?, nil): page = l
            case let (nil, r?): page = r
            default: return nil
            }
            // Borrada, y nadie la editó después de saber que se borraba.
            if let dead = tombstones[id.uuidString], VersionClock.dominates(dead, page.versions) { return nil }
            return page
        }
        if out.pages.isEmpty, let first = newer.pages.first ?? local.pages.first { out.pages = [first] }

        // Figuras: unión menos las borradas.
        out.deletedFigures = local.deletedFigures.union(remote.deletedFigures)
        var figures = newer.figures
        for f in (local.figures + remote.figures) where !figures.contains(where: { $0.id == f.id }) {
            figures.append(f)
        }
        out.figures = figures.filter { !out.deletedFigures.contains($0.id.uuidString) }

        // Estudio.
        out.reviewed = local.reviewed.union(remote.reviewed)
        out.cards = local.cards.merging(remote.cards) { a, b in
            let ta = a.last ?? .distantPast, tb = b.last ?? .distantPast
            if ta != tb { return ta > tb ? a : b }
            return a.reps + a.lapses >= b.reps + b.lapses ? a : b
        }
        out.studyLog = local.studyLog.merging(remote.studyLog) { Swift.max($0, $1) }
        out.bank = mergeBank(local.bank, remote.bank)
        var notes = newer.lmNotes
        for n in local.lmNotes + remote.lmNotes where !notes.contains(where: { $0.id == n.id }) { notes.append(n) }
        let gone = Set((local.lmNotes + remote.lmNotes).filter { $0.deleted }.map { $0.id })
        out.lmNotes = notes.map { n in var n = n; if gone.contains(n.id) { n.deleted = true }; return n }
        var bin: [UUID: TrashedPage] = [:]
        for t in local.trash + remote.trash where !t.expired {
            if var old = bin[t.id] { old.restored = old.restored || t.restored; bin[t.id] = old } else { bin[t.id] = t }
        }
        out.trash = Array(bin.values).sorted { $0.deleted < $1.deleted }
        var occ: [String: OcclusionImage] = [:]
        for o in (newer.modified == local.modified ? remote : local).occlusions + newer.occlusions { occ[o.id] = o }
        out.occlusions = Array(occ.values).sorted { $0.pageIndex < $1.pageIndex }
        out.markVideos = (newer.modified == local.modified ? remote : local).markVideos.merging(newer.markVideos) { _, n in n }
        out.notebookLMURL = newer.notebookLMURL ?? local.notebookLMURL ?? remote.notebookLMURL
        // Capítulos e investigaciones: se suman; gana la edición más reciente y el borrado se respeta.
        var chapters: [String: ChapterMark] = [:]
        for c in local.chapters + remote.chapters {
            if let old = chapters[c.id] {
                var pick = c.edited > old.edited ? c : old
                pick.deleted = c.deleted || old.deleted
                chapters[c.id] = pick
            } else { chapters[c.id] = c }
        }
        out.chapters = Array(chapters.values)
        var research: [String: ResearchNote] = [:]
        for r in local.research + remote.research {
            if let old = research[r.id] {
                var pick = r.edited > old.edited ? r : old
                pick.deleted = r.deleted || old.deleted
                research[r.id] = pick
            } else { research[r.id] = r }
        }
        out.research = research.values.sorted { $0.created < $1.created }
        out.studyScope = newer.studyScope
        // Las marcas del libro: las más completas (las del dispositivo que tiene el PDF al día).
        // En carpetas de estudio: las marcas de cada PDF vienen del dispositivo que lo abrió último;
        // las de PDFs que el otro no tocó se conservan.
        let older = newer.modified == local.modified ? remote : local
        let newerSources = Set(newer.marks.map { $0.source })
        out.marks = newer.marks + older.marks.filter { !newerSources.contains($0.source) }

        out.created = Swift.min(local.created, remote.created)
        out.modified = Swift.max(local.modified, remote.modified)
        return out
    }

    /// Banco de preguntas: unión por id; el texto más reciente gana; los votos se suman; borrada si alguien la borró.
    static func mergeBank(_ a: [BankQuestion], _ b: [BankQuestion]) -> [BankQuestion] {
        var byID: [String: BankQuestion] = [:]
        var order: [String] = []
        for q in a + b {
            if var old = byID[q.id] {
                let newer = q.edited > old.edited ? q : old
                old.question = newer.question
                old.answer = newer.answer
                old.reason = newer.reason
                old.topic = newer.topic
                old.citation = newer.citation
                old.videoURL = newer.videoURL
                old.flagNote = newer.flagNote
                old.edited = newer.edited
                old.votes.formUnion(q.votes)
                // «Dato dudoso» y «verificado»: gana el último cambio (se pueden quitar).
                old.flags = newer.flags
                old.verified = newer.verified
                old.kind = newer.kind
                old.pageIndex = newer.pageIndex
                old.deleted = old.deleted || q.deleted
                byID[q.id] = old
            } else {
                byID[q.id] = q
                order.append(q.id)
            }
        }
        return order.compactMap { byID[$0] }
    }

    static func mergePage(_ l: NotebookPage, _ r: NotebookPage) -> NotebookPage {
        if l == r {
            var p = l
            p.versions = VersionClock.max(l.versions, r.versions)
            return p
        }
        if VersionClock.dominates(l.versions, r.versions) { return l }
        if VersionClock.dominates(r.versions, l.versions) { return r }
        // Los dos la cambiaron sin conexión: se junta todo.
        let newerL = l.versions.values.reduce(0, +) >= r.versions.values.reduce(0, +)
        var p = newerL ? l : r
        p.drawing = unionDrawings(l.drawing, r.drawing)
        var images = p.images
        for img in (newerL ? r.images : l.images) where !images.contains(where: { $0.id == img.id }) {
            images.append(img)
        }
        p.images = images
        p.versions = VersionClock.max(l.versions, r.versions)
        return p
    }

    /// Trazos de ambos dibujos, sin repetir los que ya estaban en los dos.
    static func unionDrawings(_ a: Data, _ b: Data) -> Data {
        guard let da = try? PKDrawing(data: a) else { return b }
        guard let db = try? PKDrawing(data: b) else { return a }
        var seen = Set(da.strokes.map(key))
        var strokes = da.strokes
        for s in db.strokes where !seen.contains(key(s)) {
            strokes.append(s)
            seen.insert(key(s))
        }
        return PKDrawing(strokes: strokes).dataRepresentation()
    }

    private static func key(_ s: PKStroke) -> String {
        let p = s.path
        let first = p.first?.location ?? .zero
        let last = p.last?.location ?? .zero
        return "\(p.creationDate.timeIntervalSince1970)|\(p.count)|\(Int(first.x * 10)),\(Int(first.y * 10))|\(Int(last.x * 10)),\(Int(last.y * 10))"
    }
}

/// Conflictos de iCloud: si dos dispositivos guardaron el mismo archivo sin conexión,
/// iCloud deja «versiones en conflicto». Se leen todas para unirlas y luego se marcan resueltas.
enum ICloudConflicts {
    static func versions(of url: URL) -> [NSFileVersion] {
        NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? []
    }

    static func data(of version: NSFileVersion) -> Data? {
        try? Data(contentsOf: version.url)
    }

    /// Se llama DESPUÉS de haber guardado la versión unida.
    static func resolve(_ list: [NSFileVersion], at url: URL) {
        guard !list.isEmpty else { return }
        for v in list { v.isResolved = true }
        try? NSFileVersion.removeOtherVersionsOfItem(at: url)
    }
}
