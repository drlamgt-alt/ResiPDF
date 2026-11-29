import Foundation

/// Búsqueda bilingüe: «colecistectomía» también encuentra «cholecystectomy» (y al revés).
/// Sin internet: reglas de sufijos médicos + un glosario de términos de cirugía.
enum Bilingual {
    /// Pares español → inglés (sin tildes, en minúsculas).
    static let glossary: [String: String] = [
        "apendice": "appendix", "apendicitis": "appendicitis", "vesicula": "gallbladder",
        "higado": "liver", "bazo": "spleen", "pancreas": "pancreas", "estomago": "stomach",
        "intestino delgado": "small bowel", "intestino": "bowel", "colon": "colon", "recto": "rectum",
        "esofago": "esophagus", "duodeno": "duodenum", "riñon": "kidney", "rinon": "kidney",
        "tiroides": "thyroid", "mama": "breast", "hernia": "hernia", "ingle": "groin",
        "pared abdominal": "abdominal wall", "peritoneo": "peritoneum", "epiplon": "omentum",
        "arteria": "artery", "vena": "vein", "nervio": "nerve", "ganglio": "lymph node",
        "sangrado": "bleeding", "hemorragia": "hemorrhage", "choque": "shock", "infeccion": "infection",
        "absceso": "abscess", "fistula": "fistula", "obstruccion": "obstruction", "perforacion": "perforation",
        "isquemia": "ischemia", "trombosis": "thrombosis", "embolia": "embolism", "quemadura": "burn",
        "herida": "wound", "sutura": "suture", "cicatrizacion": "healing", "dehiscencia": "dehiscence",
        "calculo": "stone", "litiasis": "lithiasis", "colelitiasis": "cholelithiasis", "coledoco": "common bile duct",
        "via biliar": "bile duct", "ictericia": "jaundice", "dolor": "pain", "fiebre": "fever",
        "nausea": "nausea", "vomito": "vomiting", "diagnostico": "diagnosis", "tratamiento": "treatment",
        "complicacion": "complication", "complicaciones": "complications", "dosis": "dose",
        "antibiotico": "antibiotic", "anestesia": "anesthesia", "cirugia": "surgery", "trauma": "trauma",
        "politraumatizado": "polytrauma", "torax": "chest", "abdomen": "abdomen", "cuello": "neck",
        "craneo": "skull", "hueso": "bone", "fractura": "fracture", "piel": "skin", "tumor": "tumor",
        "cancer": "cancer", "metastasis": "metastasis", "estadificacion": "staging", "clasificacion": "classification",
        "laparoscopia": "laparoscopy", "laparotomia": "laparotomy", "drenaje": "drainage", "sonda": "tube",
        "transfusion": "transfusion", "liquidos": "fluids", "electrolitos": "electrolytes", "nutricion": "nutrition",
    ]

    /// Sufijos médicos (español → inglés).
    static let suffixes: [(String, String)] = [
        ("ectomia", "ectomy"), ("otomia", "otomy"), ("ostomia", "ostomy"), ("plastia", "plasty"),
        ("rrafia", "rrhaphy"), ("scopia", "scopy"), ("grafia", "graphy"), ("itis", "itis"),
        ("osis", "osis"), ("emia", "emia"), ("algia", "algia"), ("oma", "oma"),
    ]

    static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es"))
    }

    /// La búsqueda y sus equivalentes en el otro idioma.
    static func variants(_ query: String) -> [String] {
        let q = fold(query.trimmingCharacters(in: .whitespaces))
        guard q.count >= 3 else { return [q] }
        var out: Set<String> = [q]
        if let en = glossary[q] { out.insert(en) }
        for (es, en) in glossary where en == q { out.insert(es) }
        for (es, en) in suffixes {
            if q.hasSuffix(es) {
                var stem = String(q.dropLast(es.count))
                // colecist → cholecyst, laparo → laparo, histero → hystero
                stem = stem.replacingOccurrences(of: "c", with: "ch", options: .anchored)
                    .replacingOccurrences(of: "chi", with: "cy")
                out.insert(stem + en)
                out.insert(String(q.dropLast(es.count)) + en)
            } else if q.hasSuffix(en) {
                let stem = String(q.dropLast(en.count))
                out.insert(stem + es)
                out.insert(stem.replacingOccurrences(of: "ch", with: "c").replacingOccurrences(of: "y", with: "i") + es)
            }
        }
        return Array(out)
    }

    /// ¿El texto contiene la búsqueda (en español o en inglés)?
    static func matches(_ text: String, _ variants: [String]) -> Bool {
        let t = fold(text)
        return variants.contains { t.contains($0) }
    }
}
