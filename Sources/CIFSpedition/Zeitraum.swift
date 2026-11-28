import Foundation

// MARK: - Aufträge nach Monat oder Kalenderwoche gruppieren
//
// Maßgeblich ist das Abholdatum (Ladetermin), denn danach wird bei CIF geplant.
// Kalenderwochen nach ISO 8601 (Woche beginnt Montag, KW 1 enthält den ersten Donnerstag).

enum Gruppierung: String, CaseIterable, Identifiable {
    case keine = "Keine Gruppierung"
    case monat = "Nach Monat"
    case kw = "Nach Kalenderwoche"
    var id: Self { self }
}

/// Ein Monat oder eine KW mit den zugehörigen Aufträgen
struct Zeitraum: Identifiable {
    let id: String        // z. B. "2026-11" oder "2026-W48"
    let titel: String     // z. B. "November 2026" oder "KW 48 · 23.11.–29.11.2026"
    let beginn: Date
    var auftraege: [Auftrag]
}

enum Zeitraeume {
    static let kalender: Calendar = {
        var c = Calendar(identifier: .iso8601)
        c.locale = deLocale
        c.timeZone = .current
        return c
    }()

    private static let monatsFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = deLocale
        f.dateFormat = "LLLL yyyy"
        return f
    }()

    private static let tagFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = deLocale
        f.dateFormat = "dd.MM."
        return f
    }()

    private static let tagJahrFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = deLocale
        f.dateFormat = "dd.MM.yyyy"
        return f
    }()

    /// Schlüssel, Titel und Beginn des Zeitraums, in den ein Datum fällt
    static func zeitraum(fuer datum: Date, nach g: Gruppierung) -> (id: String, titel: String, beginn: Date) {
        switch g {
        case .keine:
            return ("alle", "Alle Aufträge", .distantPast)
        case .monat:
            let k = kalender.dateComponents([.year, .month], from: datum)
            let beginn = kalender.date(from: k) ?? datum
            let id = String(format: "%04ld-%02ld", k.year ?? 0, k.month ?? 0)
            return (id, monatsFormat.string(from: beginn), beginn)
        case .kw:
            let k = kalender.dateComponents([.yearForWeekOfYear, .weekOfYear], from: datum)
            let beginn = kalender.date(from: k) ?? datum
            let ende = kalender.date(byAdding: .day, value: 6, to: beginn) ?? beginn
            let id = String(format: "%04ld-W%02ld", k.yearForWeekOfYear ?? 0, k.weekOfYear ?? 0)
            let titel = "KW \(k.weekOfYear ?? 0) · \(tagFormat.string(from: beginn))–\(tagJahrFormat.string(from: ende))"
            return (id, titel, beginn)
        }
    }

    /// Aufträge in Zeiträume aufteilen; neueste Zeiträume oben, innerhalb nach Abholdatum (neueste zuerst)
    static func gruppieren(_ auftraege: [Auftrag], nach g: Gruppierung) -> [Zeitraum] {
        var nachId: [String: Zeitraum] = [:]
        for a in auftraege {
            let z = zeitraum(fuer: a.abholdatum, nach: g)
            nachId[z.id, default: Zeitraum(id: z.id, titel: z.titel, beginn: z.beginn, auftraege: [])].auftraege.append(a)
        }
        return nachId.values
            .map { z in
                var z = z
                if g != .keine {
                    z.auftraege.sort { ($0.abholdatum, $0.nummer) > ($1.abholdatum, $1.nummer) }
                }
                return z
            }
            .sorted { $0.beginn > $1.beginn }
    }

    /// Aktuelle KW bzw. aktueller Monat (für "Heute"-Auswahl)
    static func aktuell(nach g: Gruppierung) -> String {
        zeitraum(fuer: Date(), nach: g).id
    }
}
