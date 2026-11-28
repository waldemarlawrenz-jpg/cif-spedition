import Foundation
import SwiftData

/// Liest bestehende Auftragsordner (z. B. "202601001 : Ehrenkirchen 15.01.26") ein
/// und legt daraus Aufträge und Kunden an. Die Ordner selbst werden NICHT verändert.
///
/// Erkannte Unterordner (bisherige CIF-Struktur):
///   1) Kunde : Zielort    2) BC …    3) Z-Nummer    5) Containernummer    6) Auftragsnummer Kunde
///
/// Liegt im gewählten Ordner (oder eine Ebene darüber) eine Datei "CIF-Kunden.csv",
/// werden die Kunden daraus angelegt bzw. ergänzt (Adresse, USt-IdNr., Notizen). Über die
/// Spalte "Suchbegriffe" werden unterschiedliche Schreibweisen in den Ordnernamen
/// (z. B. "Dr.Falk", "Dr. Falk") demselben Kunden zugeordnet.
struct ImportErgebnis {
    var importiert = 0
    var aktualisiert = 0
    var uebersprungen = 0
    var neueKunden = 0
    var kundenErgaenzt = 0
    var zusammengefuehrt = 0
    var ohneKunde = 0
    var kundenDatei: String?

    var text: String {
        var zeilen = ["\(importiert) Aufträge neu importiert."]
        if aktualisiert > 0 { zeilen.append("\(aktualisiert) bereits importierte Aufträge aktualisiert.") }
        if uebersprungen > 0 { zeilen.append("\(uebersprungen) in der App angelegte Aufträge unverändert gelassen.") }
        if neueKunden > 0 { zeilen.append("\(neueKunden) Kunden angelegt.") }
        if kundenErgaenzt > 0 { zeilen.append("\(kundenErgaenzt) Kunden mit Adressdaten ergänzt.") }
        if zusammengefuehrt > 0 { zeilen.append("\(zusammengefuehrt) doppelte Kunden zusammengeführt.") }
        if ohneKunde > 0 { zeilen.append("\(ohneKunde) Aufträge ohne Kundenangabe im Ordner.") }
        zeilen.append(kundenDatei.map { "Kundenliste: \($0)" } ?? "Keine CIF-Kunden.csv gefunden – Kunden nur aus Ordnernamen.")
        return zeilen.joined(separator: "\n")
    }
}

// MARK: - Kundenliste (CIF-Kunden.csv)

struct KundenEintrag {
    var name = ""
    var suchbegriffe: [String] = []
    var strasse = ""
    var plz = ""
    var ort = ""
    var land = ""
    var ustId = ""
    var email = ""
    var notizen = ""
}

enum Kundenliste {
    static let dateiname = "CIF-Kunden.csv"

    /// Sucht die Datei im Importordner und bis zu zwei Ebenen darüber
    static func finden(ab ordner: URL) -> URL? {
        var dir = ordner
        for _ in 0..<3 {
            let url = dir.appending(path: dateiname)
            if FileManager.default.fileExists(atPath: url.path) { return url }
            dir = dir.deletingLastPathComponent()
        }
        return nil
    }

    /// Semikolon-getrennt, erste Zeile = Überschriften (Name;Suchbegriffe;Strasse;PLZ;Ort;Land;USt-IdNr.;E-Mail;Notizen)
    static func laden(_ url: URL) -> [KundenEintrag] {
        guard let daten = try? Data(contentsOf: url) else { return [] }
        let text = String(data: daten, encoding: .utf8) ?? String(data: daten, encoding: .isoLatin1) ?? ""
        var zeilen = text.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !zeilen.isEmpty else { return [] }
        let kopf = zeilen.removeFirst().split(separator: ";", omittingEmptySubsequences: false)
            .map { AuftragsImport.schluessel(String($0)) }
        func spalte(_ namen: String...) -> Int? {
            namen.lazy.compactMap { n in kopf.firstIndex(of: AuftragsImport.schluessel(n)) }.first
        }
        let iName = spalte("Name") ?? 0
        let iSuch = spalte("Suchbegriffe", "Aliase")
        let iStr = spalte("Strasse", "Straße")
        let iPlz = spalte("PLZ")
        let iOrt = spalte("Ort")
        let iLand = spalte("Land")
        let iUst = spalte("USt-IdNr.", "UStId", "USt-ID")
        let iMail = spalte("E-Mail", "Email")
        let iNotiz = spalte("Notizen", "Notiz")

        return zeilen.compactMap { zeile in
            let f = zeile.split(separator: ";", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\""))) }
            func w(_ i: Int?) -> String { guard let i, i < f.count else { return "" }; return f[i] }
            var e = KundenEintrag()
            e.name = w(iName)
            guard !e.name.isEmpty else { return nil }
            e.suchbegriffe = w(iSuch).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            e.strasse = w(iStr); e.plz = w(iPlz); e.ort = w(iOrt); e.land = w(iLand)
            e.ustId = w(iUst); e.email = w(iMail); e.notizen = w(iNotiz)
            return e
        }
    }
}

// MARK: - Import

enum AuftragsImport {

    /// Platzhalter-Namen (normalisiert), die keinen echten Wert enthalten
    private static let platzhalter: Set<String> = [
        "", "kunde", "bc", "z", "znummer", "zoll", "zbht", "zbhtnummer", "bhtnummer", "bht", "mrn",
        "container", "containernummer", "containernr", "cont", "auftragsnummer", "auftragsnummerkunde",
        "dokumente", "docs", "booking", "bookingnummer"
    ]

    private static let trennzeichen = CharacterSet(charactersIn: " :/-–_")

    /// Vergleichsschlüssel: klein, nur Buchstaben und Ziffern ("Dr. Falk" == "Dr.Falk" == "DR FALK")
    /// Wörter hinter "Kunde :" im Ordner "1)", die kein Zielhafen sind, sondern die Art des Auftrags
    static let auftragsArten = ["truck", "lkw", "handling", "handlings", "import", "charter", "rückholer", "rueckholer"]

    /// Zielort bereinigen: "Truck", "Handlings", "Import" … sind keine Häfen
    static func zielBereinigen(_ a: Auftrag) {
        let s = schluessel(a.zielort)
        guard auftragsArten.contains(s) else { return }
        switch s {
        case "import":
            a.richtung = .einfuhr
        case "truck", "lkw":
            break
        default:
            let hinweis = "Auftragsart: \(a.zielort)"
            if !a.notizen.contains(hinweis) {
                a.notizen = a.notizen.isEmpty ? hinweis : a.notizen + "\n" + hinweis
            }
        }
        a.zielort = ""
    }

    static func schluessel(_ text: String) -> String {
        // NFC: Finder speichert Umlaute zerlegt ("u" + "¨"), die CSV meist zusammengesetzt ("ü")
        String(text.precomposedStringWithCanonicalMapping.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    static func istPlatzhalter(_ text: String) -> Bool {
        platzhalter.contains(schluessel(text))
    }

    @MainActor
    static func importieren(aus basis: URL, in context: ModelContext) -> ImportErgebnis {
        var ergebnis = ImportErgebnis()

        let vorhandeneAuftraege = (try? context.fetch(FetchDescriptor<Auftrag>())) ?? []
        var auftragNachNummer: [String: Auftrag] = [:]
        for a in vorhandeneAuftraege { auftragNachNummer[a.nummer] = a }

        // --- Kunden: vorhandene Partner + Kundenliste ---
        let vorhandenePartner = (try? context.fetch(FetchDescriptor<Partner>())) ?? []
        var kundeNachSchluessel: [String: Partner] = [:]
        for p in vorhandenePartner where p.rolle == .kunde {
            kundeNachSchluessel[schluessel(p.name)] = kundeNachSchluessel[schluessel(p.name)] ?? p
        }

        if let datei = Kundenliste.finden(ab: basis) {
            ergebnis.kundenDatei = datei.path
            for e in Kundenliste.laden(datei) {
                let alleSchluessel = ([e.name] + e.suchbegriffe).map(schluessel)
                // Haupt-Partner: exakt der Name, sonst ein vorhandener Partner mit einem der Suchbegriffe
                let haupt: Partner
                if let p = kundeNachSchluessel[schluessel(e.name)] {
                    haupt = p
                } else if let p = alleSchluessel.lazy.compactMap({ kundeNachSchluessel[$0] }).first {
                    haupt = p
                    haupt.name = e.name
                } else {
                    haupt = Partner(name: e.name, rolle: .kunde)
                    context.insert(haupt)
                    ergebnis.neueKunden += 1
                }
                if ergaenzen(haupt, mit: e) { ergebnis.kundenErgaenzt += 1 }

                // Doppelte Partner (andere Schreibweise aus früherem Import) zusammenführen
                for s in alleSchluessel {
                    if let doppelt = kundeNachSchluessel[s], doppelt !== haupt {
                        for a in doppelt.auftraegeAlsKunde ?? [] { a.kunde = haupt }
                        if doppelt.notizen.isEmpty, doppelt.strasse.isEmpty, doppelt.email.isEmpty,
                           (doppelt.auftraegeAlsFrachtfuehrer ?? []).isEmpty {
                            context.delete(doppelt)
                        }
                        ergebnis.zusammengefuehrt += 1
                    }
                    kundeNachSchluessel[s] = haupt
                }
            }
        }

        // --- Auftragsordner ---
        for ordner in auftragsOrdner(unter: basis) {
            let name = ordner.lastPathComponent
            let ziffern = String(name.prefix(while: { $0.isNumber }))

            let a: Auftrag
            var istNeu = false
            if let vorhanden = auftragNachNummer[ziffern] {
                // in der App angelegte Aufträge nie überschreiben
                guard !vorhanden.ordnerVerwaltet else {
                    ergebnis.uebersprungen += 1
                    continue
                }
                a = vorhanden
                ergebnis.aktualisiert += 1
            } else {
                a = Auftrag(nummer: ziffern)
                context.insert(a)
                auftragNachNummer[ziffern] = a
                istNeu = true
                ergebnis.importiert += 1
            }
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
            var lkwHinweis = false
            var hatKunde = false
            for sub in unterordner(von: ordner) {
                guard let teil = nummerUndWert(sub) else { continue }
                let (nr, wert) = teil
                if istPlatzhalter(wert) { continue }
                switch nr {
                case 1:
                    let (kundenName, ziel) = kundeUndZiel(wert)
                    if !kundenName.isEmpty, !istPlatzhalter(kundenName) {
                        let s = schluessel(kundenName)
                        if let k = kundeNachSchluessel[s] {
                            a.kunde = k
                        } else {
                            let k = Partner(name: kundenName, rolle: .kunde)
                            context.insert(k)
                            kundeNachSchluessel[s] = k
                            a.kunde = k
                            ergebnis.neueKunden += 1
                        }
                        hatKunde = true
                    }
                    if !ziel.isEmpty, !istPlatzhalter(ziel) {
                        a.zielort = ziel
                        if ["truck", "lkw"].contains(schluessel(ziel)) { lkwHinweis = true }
                    }
                case 2:
                    // "2) BC 12345" → Booking-Nummer, nur "2) BC" ist ein Platzhalter
                    let ohneBC = wert.uppercased().hasPrefix("BC") ? String(wert.dropFirst(2)) : wert
                    let b = ohneBC.trimmingCharacters(in: trennzeichen)
                    if !b.isEmpty { a.bookingNummer = b }
                case 3:
                    a.zNummer = wert
                case 5:
                    a.containerNummer = wert
                case 6:
                    a.kundenReferenz = wert
                    if wert.uppercased().contains("LKW") { lkwHinweis = true }
                default:
                    break
                }
            }
            if !hatKunde { ergebnis.ohneKunde += 1 }
            zielBereinigen(a)

            // Transportart und Status nur bei neuen Aufträgen setzen – Änderungen in der App bleiben erhalten
            if istNeu {
                a.transportart = lkwHinweis ? .lkw : .seeFCL
                // laufender oder künftiger Monat = noch in Arbeit, ältere Aufträge archivieren
                let monatsBeginn = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
                a.status = nummernDatum >= monatsBeginn ? .angelegt : .archiviert
            }
            // BC bzw. Z-Nummer im Ordner → entsprechende Schritte abhaken
            a.automatischeSchritte(von: "Import")
        }

        try? context.save()
        return ergebnis
    }

    /// Leere Felder des Partners aus der Kundenliste füllen (vorhandene Eingaben bleiben)
    private static func ergaenzen(_ p: Partner, mit e: KundenEintrag) -> Bool {
        var geaendert = false
        func setze(_ feld: ReferenceWritableKeyPath<Partner, String>, _ wert: String) {
            guard !wert.isEmpty else { return }
            let alt = p[keyPath: feld]
            if alt.isEmpty || (feld == \Partner.land && alt == "Deutschland" && wert != alt && p.strasse.isEmpty) {
                if alt != wert { p[keyPath: feld] = wert; geaendert = true }
            }
        }
        setze(\.land, e.land)
        setze(\.strasse, e.strasse)
        setze(\.plz, e.plz)
        setze(\.ort, e.ort)
        setze(\.ustId, e.ustId)
        setze(\.email, e.email)
        setze(\.notizen, e.notizen)
        return geaendert
    }

    // MARK: - Ordner finden

    /// Alle Ordner, deren Name mit einer Auftragsnummer beginnt (mind. 8 Ziffern, beginnt mit "20").
    /// Sucht bis zu 4 Ebenen tief, damit Jahr/Monat-Ordner egal wie benannt sind.
    static func auftragsOrdner(unter basis: URL) -> [URL] {
        var treffer: [URL] = []
        let fm = FileManager.default
        // Der gewählte Ordner kann selbst ein Auftragsordner sein
        let eigene = basis.lastPathComponent.prefix(while: { $0.isNumber })
        if eigene.count >= 8, eigene.hasPrefix("20") { return [basis] }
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
    /// (Im Finder als "/" angezeigt, im Dateisystem als ":" gespeichert)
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
