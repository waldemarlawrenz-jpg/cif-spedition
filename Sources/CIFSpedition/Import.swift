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
    /// Kundennummer aus sevDesk (0 = keine Angabe)
    var kundennummer = 0
    var telefon = ""
    var ansprechpartner = ""
    /// sevDesk: "Kunde", "Lieferant", "Partner" (leer bei der eigenen Liste)
    var kategorie = ""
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

    /// CSV in Zeilen und Felder zerlegen. Felder dürfen in Anführungszeichen stehen
    /// (dann auch mit Semikolon oder Zeilenumbruch im Text), "" steht für ein Anführungszeichen.
    static func csvZeilen(_ text: String, trenner: Character = ";") -> [[String]] {
        var zeilen: [[String]] = []
        var felder: [String] = []
        var feld = ""
        var inAnfuehrung = false
        let zeichen = Array(text)
        var i = 0
        func zeileFertig() {
            felder.append(feld.trimmingCharacters(in: .whitespaces))
            feld = ""
            if felder.contains(where: { !$0.isEmpty }) { zeilen.append(felder) }
            felder = []
        }
        while i < zeichen.count {
            let c = zeichen[i]
            if inAnfuehrung {
                if c == "\"" {
                    if i + 1 < zeichen.count, zeichen[i + 1] == "\"" {
                        feld.append("\"")
                        i += 1
                    } else {
                        inAnfuehrung = false
                    }
                } else {
                    feld.append(c)
                }
            } else if c == "\"" {
                inAnfuehrung = true
            } else if c == trenner {
                felder.append(feld.trimmingCharacters(in: .whitespaces))
                feld = ""
            } else if c.isNewline {
                zeileFertig()
            } else if c != "\u{FEFF}" {
                // U+FEFF: unsichtbare Markierung am Dateianfang (sevDesk schreibt sie sogar doppelt)
                feld.append(c)
            }
            i += 1
        }
        zeileFertig()
        return zeilen
    }

    /// Liest die eigene Liste (Name;Suchbegriffe;Strasse;PLZ;Ort;Land;USt-IdNr.;E-Mail;Notizen)
    /// und genauso den Kontakte-Export aus sevDesk („Exportieren › CSV (Excel)“).
    /// Erste Zeile = Überschriften, die Reihenfolge der Spalten ist egal.
    static func laden(_ url: URL) -> [KundenEintrag] {
        guard let daten = try? Data(contentsOf: url) else { return [] }
        let text = String(data: daten, encoding: .utf8) ?? String(data: daten, encoding: .isoLatin1) ?? ""
        var zeilen = csvZeilen(text)
        guard !zeilen.isEmpty else { return [] }
        let kopf = zeilen.removeFirst().map { AuftragsImport.schluessel($0) }
        func spalte(_ namen: String...) -> Int? {
            namen.lazy.compactMap { n in kopf.firstIndex(of: AuftragsImport.schluessel(n)) }.first
        }
        let iOrganisation = spalte("Organisation")
        let iName = spalte("Name") ?? iOrganisation ?? 0
        let iVorname = spalte("Vorname")
        let iNachname = spalte("Nachname")
        let iSuch = spalte("Suchbegriffe", "Aliase")
        let iStr = spalte("Strasse", "Straße")
        let iPlz = spalte("PLZ")
        let iOrt = spalte("Ort")
        let iLand = spalte("Land")
        let iUst = spalte("USt-IdNr.", "UStId", "USt-ID", "UmSt.-ID")
        let iMail = spalte("E-Mail", "Email")
        let iNotiz = spalte("Notizen", "Notiz", "Beschreibung")
        let iNummer = spalte("Kunden-Nr.", "Kundennummer", "Kd-Nr.")
        let iTelefon = spalte("Telefon")
        let iMobil = spalte("Mobil")
        let iKategorie = spalte("Kategorie")

        return zeilen.compactMap { f in
            func w(_ i: Int?) -> String { guard let i, i < f.count else { return "" }; return f[i] }
            var e = KundenEintrag()
            let person = [w(iVorname), w(iNachname)].filter { !$0.isEmpty }.joined(separator: " ")
            e.name = w(iName)
            if e.name.isEmpty {
                // Privatperson ohne Firma: der Name der Person ist der Kundenname
                e.name = person
            } else {
                e.ansprechpartner = person
            }
            guard !e.name.isEmpty else { return nil }
            e.suchbegriffe = w(iSuch).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            e.strasse = w(iStr); e.plz = w(iPlz); e.ort = w(iOrt); e.land = w(iLand)
            e.ustId = w(iUst); e.email = w(iMail); e.notizen = w(iNotiz)
            e.kundennummer = Int(w(iNummer)) ?? 0
            e.telefon = w(iTelefon).isEmpty ? w(iMobil) : w(iTelefon)
            e.kategorie = w(iKategorie)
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
        setze(\.telefon, e.telefon)
        setze(\.ansprechpartner, e.ansprechpartner)
        return geaendert
    }

    // MARK: - Kunden aus sevDesk

    /// Rechtsformen und Füllwörter, die beim Vergleich von Firmennamen nicht zählen
    private static let rechtsformen: Set<String> = [
        "gmbh", "mbh", "co", "kg", "ag", "ev", "bv", "nv", "ltd", "ug", "ohg", "gbr", "ek", "inc", "llc",
        "as", "aps", "ab", "sa", "sarl", "srl", "spa", "und"
    ]

    /// Vergleichsschlüssel ohne Rechtsform: „ABP GmbH“ == „ABP“ == „A.B.P. GmbH & Co. KG“
    static func kernSchluessel(_ name: String) -> String {
        let woerter = name.lowercased()
            .components(separatedBy: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "&,/")))
            .map { schluessel($0) }
            .filter { !$0.isEmpty && !rechtsformen.contains($0) }
        return woerter.joined()
    }

    /// Kunden aus dem sevDesk-Export anlegen bzw. ergänzen – mit denselben Kundennummern wie in sevDesk.
    /// Vorhandene Eingaben bleiben stehen, nur leere Felder werden gefüllt. Es wird nichts gelöscht.
    @MainActor
    static func kundenImportieren(aus url: URL, in context: ModelContext) -> String {
        let eintraege = Kundenliste.laden(url)
        guard !eintraege.isEmpty else {
            return "In der Datei wurden keine Kontakte gefunden. Bitte in sevDesk unter „Kontakte“ mit „Exportieren › CSV (Excel)“ exportieren und diese Datei wählen."
        }
        let alle = (try? context.fetch(FetchDescriptor<Partner>())) ?? []
        let kunden = alle.filter { $0.rolle == .kunde }
        var nachName: [String: Partner] = [:]
        var nachKern: [String: Partner] = [:]
        var nachNummer: [Int: Partner] = [:]
        for p in kunden {
            let s = schluessel(p.name)
            if nachName[s] == nil { nachName[s] = p }
            let k = kernSchluessel(p.name)
            if !k.isEmpty, nachKern[k] == nil { nachKern[k] = p }
            if p.kundennummer > 0 { nachNummer[p.kundennummer] = p }
        }

        var neu = 0
        var ergaenzt = 0
        var andere = 0
        var vergeben = Set<ObjectIdentifier>()
        for e in eintraege {
            // Lieferanten und sonstige Kontakte sind keine Kunden
            if !e.kategorie.isEmpty, schluessel(e.kategorie) != "kunde" {
                andere += 1
                continue
            }
            let kern = kernSchluessel(e.name)
            let partner: Partner
            var istNeu = false
            // Jeder sevDesk-Kunde bleibt ein eigener Kunde: ein schon zugeordneter Partner wird nicht noch einmal genommen
            if e.kundennummer > 0, let p = nachNummer[e.kundennummer], !vergeben.contains(ObjectIdentifier(p)),
               schluessel(p.name) == schluessel(e.name) || (!kern.isEmpty && kernSchluessel(p.name) == kern) {
                // gleiche Nummer und gleicher Name: derselbe Kunde (z. B. beim erneuten Import)
                partner = p
            } else if let p = nachName[schluessel(e.name)], !vergeben.contains(ObjectIdentifier(p)) {
                partner = p
            } else if !kern.isEmpty, let p = nachKern[kern], !vergeben.contains(ObjectIdentifier(p)) {
                // gleiche Firma, bisher ohne Rechtsform geschrieben → Name wie in sevDesk
                partner = p
                partner.name = e.name
            } else {
                partner = Partner(name: e.name, rolle: .kunde)
                context.insert(partner)
                istNeu = true
                neu += 1
            }
            vergeben.insert(ObjectIdentifier(partner))

            var geaendert = ergaenzen(partner, mit: e)
            if e.kundennummer > 0, partner.kundennummer != e.kundennummer {
                // Die Nummer aus sevDesk gilt. Hatte sie bisher ein anderer Kunde, bekommt der eine neue.
                if let anderer = nachNummer[e.kundennummer], anderer !== partner { anderer.kundennummer = 0 }
                if partner.kundennummer > 0, nachNummer[partner.kundennummer] === partner {
                    nachNummer[partner.kundennummer] = nil
                }
                partner.kundennummer = e.kundennummer
                nachNummer[e.kundennummer] = partner
                geaendert = true
            }
            if geaendert && !istNeu { ergaenzt += 1 }
        }
        try? context.save()
        // Kunden ohne Nummer (z. B. verdrängte) bekommen die nächste freie
        Kundennummern.vergeben(context)

        var zeilen = ["\(neu) Kunden neu angelegt.", "\(ergaenzt) vorhandene Kunden ergänzt (Nummer, Adresse, USt-IdNr.)."]
        if andere > 0 { zeilen.append("\(andere) Lieferanten und sonstige Kontakte übersprungen.") }
        zeilen.append("Die Kundennummern sind dieselben wie in sevDesk.")
        return zeilen.joined(separator: "\n")
    }

    // MARK: - Gesamtliste: Kunden, Ladestellen, Terminals, Trucker in einer Datei

    /// Eine CSV mit allen Adressen einlesen. Spalte „Kategorie“ (oder „Art“) sagt, was es ist.
    /// Kunden laufen über den sevDesk-Kundenimport (gleiche Kundennummern), alles andere über den Adress-Import.
    @MainActor
    static func gesamtlisteImportieren(aus url: URL, in context: ModelContext) -> String {
        guard let daten = try? Data(contentsOf: url) else { return "Die Datei konnte nicht gelesen werden." }
        let text = String(data: daten, encoding: .utf8) ?? String(data: daten, encoding: .isoLatin1) ?? ""
        let zeilen = Kundenliste.csvZeilen(text)
        let kopf = (zeilen.first ?? []).map { schluessel($0) }
        var teile: [String] = []
        // Kunden nur, wenn die Datei ausdrücklich Kategorie „Kunde“ enthält – eine reine Ladestellenliste bleibt Ladestellenliste
        if let k = kopf.firstIndex(of: schluessel("Kategorie")),
           zeilen.dropFirst().contains(where: { k < $0.count && schluessel($0[k]) == "kunde" }) {
            teile.append(kundenImportieren(aus: url, in: context))
        }
        teile.append(ladestellenImportieren(aus: url, in: context))
        return teile.joined(separator: "\n\n")
    }

    // MARK: - Doppelte Adressen bereinigen

    /// Ladestellen, die dieselbe Firma mit derselben Adresse wie ein Kunde oder ein Partner anderer Rolle sind
    /// (typisch nach einem Import mit der falschen Spalte) und an keinem Auftrag hängen.
    @MainActor
    static func doppelteAdressen(in context: ModelContext) -> [Partner] {
        let alle = (try? context.fetch(FetchDescriptor<Partner>())) ?? []
        let auftraege = (try? context.fetch(FetchDescriptor<Auftrag>())) ?? []
        var benutzt = Set<PersistentIdentifier>()
        for a in auftraege {
            for p in [a.kunde, a.frachtfuehrer, a.trucker, a.trucker2, a.ladestelle, a.leerdepot, a.abgabeTerminal, a.agent] {
                if let p { benutzt.insert(p.persistentModelID) }
            }
        }
        func adresse(_ p: Partner) -> String { kernSchluessel(p.name) + "|" + schluessel(p.plz) + "|" + schluessel(p.strasse) }
        let vorbilder = Set(alle.filter { $0.rolle != .ladestelle && $0.rolle != .schiff }.map(adresse))
        return alle.filter {
            $0.rolle == .ladestelle && !kernSchluessel($0.name).isEmpty
                && vorbilder.contains(adresse($0)) && !benutzt.contains($0.persistentModelID)
        }
    }

    // MARK: - Ladestellen, Depots und Terminals aus einer Liste

    /// Ladestellen, Leerdepots und Terminals aus einer CSV-Liste anlegen (Spalten: Art; Name; Straße; PLZ; Ort; Hinweis).
    /// Vorhandene Einträge mit gleichem Namen bleiben unverändert, nur leere Felder werden gefüllt. Es wird nichts gelöscht.
    @MainActor
    static func ladestellenImportieren(aus url: URL, in context: ModelContext) -> String {
        guard let daten = try? Data(contentsOf: url) else { return "Die Datei konnte nicht gelesen werden." }
        let text = String(data: daten, encoding: .utf8) ?? String(data: daten, encoding: .isoLatin1) ?? ""
        var zeilen = Kundenliste.csvZeilen(text)
        guard !zeilen.isEmpty else { return "In der Datei wurden keine Einträge gefunden." }
        let kopf = zeilen.removeFirst().map { schluessel($0) }
        func spalte(_ namen: String...) -> Int? {
            namen.lazy.compactMap { n in kopf.firstIndex(of: schluessel(n)) }.first
        }
        let iArt = spalte("Art", "Rolle", "Kategorie")
        let iName = spalte("Name") ?? 1
        let iStr = spalte("Strasse", "Straße")
        let iPlz = spalte("PLZ")
        let iOrt = spalte("Ort")
        let iLand = spalte("Land")
        let iUst = spalte("USt-IdNr.", "UmSt.-ID", "USt-ID")
        let iTel = spalte("Telefon")
        let iMail = spalte("E-Mail", "Email")
        let iHinweis = spalte("Hinweis", "Notizen")

        /// nil = gehört nicht hierher (Kunden kommen über den Kundenimport, Kürzel und die eigene Firma gar nicht)
        func rolle(fuer art: String) -> PartnerRolle? {
            let a = schluessel(art)
            if a == "kunde" || a.hasPrefix("eigene") || a.contains("rzel") { return nil }
            if a.hasPrefix("abgabe") || a.contains("terminal") { return .terminal }
            if a.hasPrefix("abholung") || a.contains("depot") { return .leerdepot }
            if a.contains("trucker") || a.contains("spedition") { return .trucker }
            if a.contains("lieferant") || a.contains("partner") || a.contains("sonstig") { return .sonstige }
            return .ladestelle
        }

        let alle = (try? context.fetch(FetchDescriptor<Partner>())) ?? []
        var vorhanden: [String: Partner] = [:]
        for p in alle where p.rolle != .kunde {
            vorhanden[kernSchluessel(p.name) + p.rolleRaw] = p
        }
        var neu = 0
        var ergaenzt = 0
        for f in zeilen {
            func w(_ i: Int?) -> String { guard let i, i < f.count else { return "" }; return f[i] }
            let name = w(iName)
            guard !name.isEmpty else { continue }
            guard let r = rolle(fuer: w(iArt)) else { continue }
            let key = kernSchluessel(name) + r.rawValue
            if let p = vorhanden[key] {
                var geaendert = false
                if p.strasse.isEmpty, !w(iStr).isEmpty { p.strasse = w(iStr); geaendert = true }
                if p.plz.isEmpty, !w(iPlz).isEmpty { p.plz = w(iPlz); geaendert = true }
                if p.ort.isEmpty, !w(iOrt).isEmpty { p.ort = w(iOrt); geaendert = true }
                if p.land.isEmpty || (p.land == "Deutschland" && p.strasse.isEmpty), !w(iLand).isEmpty, p.land != w(iLand) { p.land = w(iLand); geaendert = true }
                if p.ustId.isEmpty, !w(iUst).isEmpty { p.ustId = w(iUst); geaendert = true }
                if p.telefon.isEmpty, !w(iTel).isEmpty { p.telefon = w(iTel); geaendert = true }
                if p.email.isEmpty, !w(iMail).isEmpty { p.email = w(iMail); geaendert = true }
                if geaendert { ergaenzt += 1 }
            } else {
                let p = Partner(name: name, rolle: r)
                p.strasse = w(iStr); p.plz = w(iPlz); p.ort = w(iOrt)
                if !w(iLand).isEmpty { p.land = w(iLand) }
                p.ustId = w(iUst); p.telefon = w(iTel); p.email = w(iMail)
                p.notizen = w(iHinweis)
                context.insert(p)
                vorhanden[key] = p
                neu += 1
            }
        }
        try? context.save()
        return "\(neu) weitere Adressen neu angelegt, \(ergaenzt) vorhandene ergänzt.\nLadestellen, Depots, Terminals, Trucker und Lieferanten findest du unter „Kunden & Partner“."
    }

    @MainActor
    static func bcNummernLesen(in context: ModelContext) async -> String {
        await BuchungsErkennung.nummernLesen(in: context)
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
