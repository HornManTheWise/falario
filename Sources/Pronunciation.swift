import Foundation

// A word the user wants spoken differently, e.g. "HSLU" → "H S L U".
struct PronunciationEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var word = ""
    var spoken = ""
}

// Spoken forms of units, abbreviations and the user's own words. Applied
// to the text that goes to the voice only; the highlight shows the
// document's text. Matching is exact and case-sensitive (mN is not MN) and
// stops at letters and digits, so "kN" is not found in "kNm"; a digit may
// precede a unit ("5kN"), then a space is put in.
enum Pronunciation {
    struct Rule {
        let afterDigit: NSRegularExpression
        let standalone: NSRegularExpression
        let template: String
    }

    static func rules(language: String?, builtIn: Bool, custom: [PronunciationEntry]) -> [Rule] {
        var words = custom.filter { !$0.word.isEmpty }.map { ($0.word, $0.spoken) }
        if builtIn {
            let code = String((language ?? "en").prefix(2))
            let table = tables[code] ?? tables["en"] ?? [:]
            let own = Set(words.map(\.0))
            // The user's entry wins over the built-in one.
            words += table.filter { !own.contains($0.key) }.map { ($0.key, $0.value) }
        }
        // Longer words first: "km/h" before "km".
        return words.sorted { $0.0.count > $1.0.count }.compactMap { word, spoken in
            let escaped = NSRegularExpression.escapedPattern(for: word)
            guard let afterDigit = try? NSRegularExpression(pattern: #"(?<=\p{N})"# + escaped + #"(?![\p{L}\p{N}])"#),
                  let standalone = try? NSRegularExpression(pattern: #"(?<![\p{L}\p{N}])"# + escaped + #"(?![\p{L}\p{N}])"#)
            else { return nil }
            return Rule(afterDigit: afterDigit, standalone: standalone,
                        template: NSRegularExpression.escapedTemplate(for: spoken))
        }
    }

    static func apply(_ rules: [Rule], to text: String) -> String {
        guard !rules.isEmpty else { return text }
        var result = text
        for rule in rules {
            var range = NSRange(location: 0, length: (result as NSString).length)
            result = rule.afterDigit.stringByReplacingMatches(in: result, range: range,
                                                              withTemplate: " " + rule.template)
            range = NSRange(location: 0, length: (result as NSString).length)
            result = rule.standalone.stringByReplacingMatches(in: result, range: range,
                                                              withTemplate: rule.template)
        }
        return result
    }

    // MARK: - Built-in list

    private static let languages = ["en", "de", "fr", "it", "es", "pt"]

    // Unit symbols and their names, in the order of `languages`. Plural where
    // a number usually precedes the unit. No single-letter units: "m" or "N"
    // may be a variable.
    private static let units: [(String, [String])] = [
        ("kN", ["kilonewtons", "Kilonewton", "kilonewtons", "kilonewton", "kilonewtons", "quilonewtons"]),
        ("MN", ["meganewtons", "Meganewton", "méganewtons", "meganewton", "meganewtons", "meganewtons"]),
        ("kNm", ["kilonewton metres", "Kilonewtonmeter", "kilonewtons mètres", "kilonewton metro", "kilonewtons metro", "quilonewtons metro"]),
        ("Nm", ["newton metres", "Newtonmeter", "newtons mètres", "newton metro", "newtons metro", "newtons metro"]),
        ("kPa", ["kilopascals", "Kilopascal", "kilopascals", "kilopascal", "kilopascales", "quilopascais"]),
        ("MPa", ["megapascals", "Megapascal", "mégapascals", "megapascal", "megapascales", "megapascais"]),
        ("GPa", ["gigapascals", "Gigapascal", "gigapascals", "gigapascal", "gigapascales", "gigapascais"]),
        ("hPa", ["hectopascals", "Hektopascal", "hectopascals", "ettopascal", "hectopascales", "hectopascais"]),
        ("kJ", ["kilojoules", "Kilojoule", "kilojoules", "kilojoule", "kilojulios", "quilojoules"]),
        ("MJ", ["megajoules", "Megajoule", "mégajoules", "megajoule", "megajulios", "megajoules"]),
        ("kW", ["kilowatts", "Kilowatt", "kilowatts", "kilowatt", "kilovatios", "quilowatts"]),
        ("MW", ["megawatts", "Megawatt", "mégawatts", "megawatt", "megavatios", "megawatts"]),
        ("GW", ["gigawatts", "Gigawatt", "gigawatts", "gigawatt", "gigavatios", "gigawatts"]),
        ("kWh", ["kilowatt hours", "Kilowattstunden", "kilowattheures", "kilowattora", "kilovatios hora", "quilowatts-hora"]),
        ("kHz", ["kilohertz", "Kilohertz", "kilohertz", "kilohertz", "kilohercios", "quilohertz"]),
        ("MHz", ["megahertz", "Megahertz", "mégahertz", "megahertz", "megahercios", "megahertz"]),
        ("GHz", ["gigahertz", "Gigahertz", "gigahertz", "gigahertz", "gigahercios", "gigahertz"]),
        // Micro sign and Greek mu both occur in PDFs.
        ("\u{00B5}m", ["micrometres", "Mikrometer", "micromètres", "micrometri", "micrómetros", "micrómetros"]),
        ("\u{03BC}m", ["micrometres", "Mikrometer", "micromètres", "micrometri", "micrómetros", "micrómetros"]),
        ("nm", ["nanometres", "Nanometer", "nanomètres", "nanometri", "nanómetros", "nanómetros"]),
        ("mm", ["millimetres", "Millimeter", "millimètres", "millimetri", "milímetros", "milímetros"]),
        ("cm", ["centimetres", "Zentimeter", "centimètres", "centimetri", "centímetros", "centímetros"]),
        ("km", ["kilometres", "Kilometer", "kilomètres", "chilometri", "kilómetros", "quilómetros"]),
        ("m²", ["square metres", "Quadratmeter", "mètres carrés", "metri quadrati", "metros cuadrados", "metros quadrados"]),
        ("m³", ["cubic metres", "Kubikmeter", "mètres cubes", "metri cubi", "metros cúbicos", "metros cúbicos"]),
        ("mm²", ["square millimetres", "Quadratmillimeter", "millimètres carrés", "millimetri quadrati", "milímetros cuadrados", "milímetros quadrados"]),
        ("cm²", ["square centimetres", "Quadratzentimeter", "centimètres carrés", "centimetri quadrati", "centímetros cuadrados", "centímetros quadrados"]),
        ("km²", ["square kilometres", "Quadratkilometer", "kilomètres carrés", "chilometri quadrati", "kilómetros cuadrados", "quilómetros quadrados"]),
        ("cm³", ["cubic centimetres", "Kubikzentimeter", "centimètres cubes", "centimetri cubi", "centímetros cúbicos", "centímetros cúbicos"]),
        ("mg", ["milligrams", "Milligramm", "milligrammes", "milligrammi", "miligramos", "miligramas"]),
        ("kg", ["kilograms", "Kilogramm", "kilogrammes", "chilogrammi", "kilogramos", "quilogramas"]),
        ("ms", ["milliseconds", "Millisekunden", "millisecondes", "millisecondi", "milisegundos", "milissegundos"]),
        ("km/h", ["kilometres per hour", "Kilometer pro Stunde", "kilomètres par heure", "chilometri orari", "kilómetros por hora", "quilómetros por hora"]),
        ("m/s", ["metres per second", "Meter pro Sekunde", "mètres par seconde", "metri al secondo", "metros por segundo", "metros por segundo"]),
        ("°C", ["degrees Celsius", "Grad Celsius", "degrés Celsius", "gradi Celsius", "grados Celsius", "graus Celsius"]),
    ]

    // Abbreviations per language. Nothing ambiguous: "min." may be minutes
    // or minimum, "No." ends a sentence.
    private static let abbreviations: [String: [String: String]] = [
        "en": [
            "e.g.": "for example", "i.e.": "that is", "cf.": "compare", "vs.": "versus",
            "approx.": "approximately", "resp.": "respectively", "w.r.t.": "with respect to",
            "incl.": "including", "ca.": "circa",
            "Fig.": "Figure", "Figs.": "Figures", "Eq.": "Equation", "Eqs.": "Equations",
            "Tab.": "Table", "Sec.": "Section", "Ch.": "Chapter",
            "wt.%": "weight percent", "at.%": "atomic percent", "vol.%": "volume percent",
        ],
        "de": [
            "z. B.": "zum Beispiel", "z.B.": "zum Beispiel", "d. h.": "das heisst", "d.h.": "das heisst",
            "bzw.": "beziehungsweise", "ca.": "zirka", "vgl.": "vergleiche", "u. a.": "unter anderem",
            "u.a.": "unter anderem", "usw.": "und so weiter", "evtl.": "eventuell", "ggf.": "gegebenenfalls",
            "inkl.": "inklusive", "bspw.": "beispielsweise", "sog.": "sogenannt", "Nr.": "Nummer",
            "Abb.": "Abbildung", "Gl.": "Gleichung", "Tab.": "Tabelle", "Kap.": "Kapitel",
            "Gew.-%": "Gewichtsprozent", "At.-%": "Atomprozent", "Vol.-%": "Volumenprozent",
        ],
        "fr": [
            "p. ex.": "par exemple", "p.ex.": "par exemple", "c.-à-d.": "c'est-à-dire", "cf.": "confer",
            "env.": "environ", "n°": "numéro", "N°": "numéro",
            "Fig.": "Figure", "Éq.": "Équation", "Tab.": "Tableau", "chap.": "chapitre",
        ],
        "it": [
            "ad es.": "ad esempio", "cfr.": "confronta", "ca.": "circa",
            "Fig.": "Figura", "Eq.": "Equazione", "Tab.": "Tabella", "cap.": "capitolo",
        ],
        "es": [
            "p. ej.": "por ejemplo", "p.ej.": "por ejemplo", "aprox.": "aproximadamente", "n.º": "número",
            "Fig.": "Figura", "Ec.": "Ecuación", "Tab.": "Tabla", "cap.": "capítulo",
        ],
        "pt": [
            "p. ex.": "por exemplo", "p.ex.": "por exemplo", "i.e.": "isto é", "cf.": "confira",
            "aprox.": "aproximadamente", "n.º": "número",
            "Fig.": "Figura", "Eq.": "Equação", "Tab.": "Tabela", "cap.": "capítulo",
        ],
    ]

    // Abbreviations with a full stop or a space inside ("wt.%", "p. ex.",
    // "ad es."), in lower case. The sentence splitter keeps them whole.
    static let compoundAbbreviations: [[Character]] = {
        let words = Set(abbreviations.values.flatMap { $0.keys }.map { $0.lowercased() })
        return words
            .filter { word in word.dropLast().contains { $0 == "." || $0 == " " } }
            .map { Array($0) }
    }()

    private static let tables: [String: [String: String]] = {
        var tables = abbreviations
        for (symbol, names) in units {
            for (code, name) in zip(languages, names) {
                tables[code, default: [:]][symbol] = name
            }
        }
        return tables
    }()
}
