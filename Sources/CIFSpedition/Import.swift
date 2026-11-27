import Foundation
import SwiftData

/// Liest bestehende Auftragsordner (z. B. "202601001 : Ehrenkirchen 15.01.26") ein
/// und legt daraus Aufträge und Kunden an. Die Ordner selbst werden NICHT verändert.
///
/// Erkannte Unterordner (bisherige CIF-Struktur):
///   1) Kunde : Zielort    2) BC …    3) Z-Nummer    5) Containernummer    6) Auftragsnummer Kunde
struct ImportErgebnis {
    var importiert = 0
    var uebersprungen = 0
    var neueKunden = 0

    var text: String {
        var t = "\(importiert) Aufträge importiert"
        if neueKunden > 0 { t += ", \(neueKunden) Kunden angelegt" }
        if uebersprungen > 0 { t += ", \(uebersprungen) schon vorhanden (übersprungen)" }
        return t + "."
    }
}

enum AuftragsImport {

    /// Platzhalter-Namen, die keinen echten Wert enthalten
    private static let platzhalter: Set<String> = [
        "", "-", "–", "kunde", "bc", "z", "z-nummer", "z nummer", "znummer", "zoll",
        "container", "containernummer", "container-nummer", "cont", "auftragsnummer",
        "auftragsnummer kunde", "dokumente", "docs", "booking"
    ]

    private static let trennzeichen = CharacterSet(charactersIn: " :/-–_")

    @MainActor
    static func importieren(aus basis: URL, in context: ModelContext) -> ImportErgebnis {
        var ergebnis = ImportErgebnis()

        let vorhandeneAuftraege = (try? context.fetch(FetchDescriptor<Auftrag>())) ?? []
        var bekannteNummern = Set(vorhandeneAuftraege.map(\.nummer))

        let vorhandenePartner = (try? context.fetch(FetchDescriptor<Partner>())) ?? []
        var kundenNachName: [String: Partner] = [:]
        for p in vorhandenePartner { kundenNachName[p.name.lowercased()] = p }

        for ordner in auftragsOrdner(unter: basis) {
            let name = ordner.lastPathComponent
            let ziffern = String(name.prefix(while: { $0.isNumber }))
            guard !bekannteNummern.contains(ziffern) else {
                ergebnis.uebersprungen += 1
                continue
            }
            bekannteNummern.insert(ziffern)

            let a = Auftrag(nummer: ziffern)
            context.insert(a)
            a.ordnerPfad = ordner.path
            a.ordnerVerwaltet = false

            // Auftragsdatum aus der Nummer (Jahr + Monat)
            let jahr = Int(ziffern.prefix(4)) ?? 2000
            let monat = Int(ziffern.dropFirst(4).prefix(2)) ?? 1
            let nummernDatum = Calendar.current.date(from: DateComponents(year: jahr, month: monat, day: 1)) ?? Date()
            a.datum = nummernDatum

            // "Ehrenkirchen 15.01.26" → Abholort + Abholdatum
            let rest = String(name.dropFirst(ziffern.count)).trimmingCharacters(in: trennzeichen)
            let (ort, datum) = ortUndDatum(rest)
            a.abholort = ort
            a.abholdatum = datum ?? nummernDatum
            a.zustelldatum = a.abholdatum

            // Unterordner auswerten
            for sub in unterordner(von: ordner) {
                guard let teil = nummerUndWert(sub) else { continue }
                let (nr, wert) = teil
                if platzhalter.contains(wert.lowercased()) { continue }
                switch nr {
                case 1:
                    let (kundenName, ziel) = kundeUndZiel(wert)
                    if !kundenName.isEmpty {
                        let schluessel = kundenName.lowercased()
                        if let k = kundenNachName[schluessel] {
                            a.kunde = k
                        } else {
                            let k = Partner(name: kundenName, rolle: .kunde)
                            context.insert(k)
                            kundenNachName[schluessel] = k
                            a.kunde = k
                            ergebnis.neueKunden += 1
                        }
                    }
                    if !ziel.isEmpty { a.zielort = ziel }
                case 2:
                    // "2) BC 12345" → Booking-Nummer, nur "2) BC" ist ein Platzhalter
                    let ohneBC = wert.hasPrefix("BC") ? String(wert.dropFirst(2)) : wert
                    let b = ohneBC.trimmingCharacters(in: trennzeichen)
                    if !b.isEmpty { a.bookingNummer = b }
                case 3:
                    a.zNummer = wert
                case 5:
                    a.containerNummer = wert
                case 6:
                    a.kundenReferenz = wert
                default:
                    break
                }
            }

            a.transportart = a.containerNummer.isEmpty ? .lkw : .seeFCL
            let dieserMonat = Calendar.current.isDate(nummernDatum, equalTo: Date(), toGranularity: .month)
            a.status = dieserMonat ? .gebucht : .archiviert
            ergebnis.importiert += 1
        }

        try? context.save()
        return ergebnis
    }

    // MARK: - Ordner finden

    /// Alle Ordner, deren Name mit einer Auftragsnummer beginnt (mind. 8 Ziffern, beginnt mit "20").
    /// Sucht bis zu 4 Ebenen tief, damit Jahr/Monat-Ordner egal wie benannt sind.
    static func auftragsOrdner(unter basis: URL) -> [URL] {
        var treffer: [URL] = []
        let fm = FileManager.default
        guard let e = fm.enumerator(at: basis, includingPropertiesForKeys: [.isDirectoryKey],
                                    options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        while let url = e.nextObject() as? URL {
            let istOrdner = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard istOrdner else { continue }
            let name = url.lastPathComponent
            let ziffern = name.prefix(while: { $0.isNumber })
            if ziffern.count >= 8, ziffern.hasPrefix("20") {
                treffer.append(url)
                e.skipDescendants()
            } else if e.level >= 4 {
                e.skipDescendants()
            }
        }
        return treffer.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func unterordner(von ordner: URL) -> [String] {
        let inhalt = (try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: [.isDirectoryKey],
                                                                   options: [.skipsHiddenFiles])) ?? []
        return inhalt
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false }
            .map(\.lastPathComponent)
    }

    // MARK: - Namen zerlegen

    /// "3) Z26100110990" → (3, "Z26100110990")
    static func nummerUndWert(_ name: String) -> (Int, String)? {
        let ziffern = String(name.prefix(while: { $0.isNumber }))
        guard let nr = Int(ziffern), ziffern.count <= 2 else { return nil }
        var rest = name.dropFirst(ziffern.count)
        if rest.first == ")" || rest.first == "." { rest = rest.dropFirst() } else { return nil }
        return (nr, rest.trimmingCharacters(in: .whitespaces))
    }

    /// "Dr.Falk : Yantian" → ("Dr.Falk", "Yantian")
    static func kundeUndZiel(_ text: String) -> (String, String) {
        for trenner in [" : ", ":", " / ", "/", " – ", " - "] {
            if let r = text.range(of: trenner) {
                let links = text[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
                let rechts = text[r.upperBound...].trimmingCharacters(in: .whitespaces)
                return (links, rechts)
            }
        }
        return (text.trimmingCharacters(in: .whitespaces), "")
    }

    /// "Ehrenkirchen 15.01.26" → ("Ehrenkirchen", 15.01.2026)
    static func ortUndDatum(_ text: String) -> (String, Date?) {
        var teile = text.split(separator: " ").map(String.init)
        guard let letztes = teile.last else { return ("", nil) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.isLenient = false
        for format in ["dd.MM.yy", "d.M.yy", "dd.MM.yyyy", "d.M.yyyy"] {
            f.dateFormat = format
            if let d = f.date(from: letztes) {
                teile.removeLast()
                return (teile.joined(separator: " ").trimmingCharacters(in: trennzeichen), d)
            }
        }
        return (text, nil)
    }
}
