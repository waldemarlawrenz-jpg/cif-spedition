import SwiftUI
import SwiftData

// MARK: - Bearbeitungsstand je Auftrag
//
// Jeder Auftrag hat eine Checkliste mit den Arbeitsschritten (bei der Reederei gebucht,
// Trucker gebucht, BL geschickt, Rechnung geschrieben …). Beim Abhaken werden der
// Mitarbeiter und die Uhrzeit eingetragen, und der Auftragsstatus zieht automatisch mit.

/// Gespeicherter Stand eines Schritts (nur erledigte Schritte bzw. Schritte mit Notiz werden gespeichert)
struct Arbeitsschritt: Codable, Hashable, Identifiable {
    var id: String
    var erledigtAm: Date?
    var erledigtVon: String = ""
    var notiz: String = ""
    /// true = von der App gesetzt (z. B. weil eine Buchungsnummer eingetragen wurde)
    var automatisch: Bool?
    /// true = Schritt bewusst übersprungen (zählt als erledigt)
    var uebersprungen: Bool?

    /// Für die Anzeige: Haken aus der Übernahme der alten Aufträge oder von der App heißen "automatisch"
    var anzeigeName: String {
        if erledigtVon == "Import" || (erledigtVon.isEmpty && automatisch == true) { return "automatisch" }
        return erledigtVon
    }
}

/// Wofür ein Schritt steht – bestimmt die Farbe in Liste und Wochenplan
enum SchrittKategorie: String, CaseIterable, Identifiable, Hashable {
    case buchung = "Buchung & Verladung"
    case zoll = "Zoll & SI"
    case bl = "BL"
    case rechnung = "Rechnung"
    case fertig = "Fertig"
    var id: Self { self }

    static let filterbar: [SchrittKategorie] = [.buchung, .zoll, .bl, .rechnung]

    var kurz: String {
        switch self {
        case .buchung: "Buchung"
        case .zoll: "Zoll"
        case .bl: "BL"
        case .rechnung: "Rechnung"
        case .fertig: "Fertig"
        }
    }

    var farbe: Color {
        switch self {
        case .buchung: .blue
        case .zoll: .purple
        case .bl: .teal
        case .rechnung: .indigo
        case .fertig: .gray
        }
    }
}

/// Vorlage eines Schritts im Ablauf
struct SchrittVorlage: Identifiable, Hashable {
    let id: String
    let titel: String
    let symbol: String
    var hinweis: String = "Notiz"
    /// Status, auf den der Auftrag gesetzt wird, sobald dieser Schritt erledigt ist
    var status: AuftragStatus? = nil
    /// Kleinere Punkte, die zu diesem Schritt gehören (als Häkchen in der Karte)
    var unterpunkte: [Unterpunkt] = []

    var kategorie: SchrittKategorie {
        switch id {
        case "zoll", "si": .zoll
        case "blEntwurf", "bl", "awb": .bl
        case "rechnung", "bezahlt": .rechnung
        default: .buchung
        }
    }
}

/// Kleiner Punkt innerhalb eines Schritts (z. B. „BC an Kunden geschickt“)
struct Unterpunkt: Identifiable, Hashable {
    let id: String
    let titel: String
}

enum Ablauf {
    // Ein Schritt je Status – Kleinigkeiten sind Unterpunkte (gleiche IDs wie früher, alte Haken bleiben erhalten)
    static let see: [SchrittVorlage] = [
        .init(id: "auftrag", titel: "Auftrag erfasst", symbol: "tray.and.arrow.down"),
        .init(id: "reederei", titel: "Bei Reederei gebucht", symbol: "ferry",
              hinweis: "Reederei / BC-Nr.", status: .gebuchtReeder,
              unterpunkte: [.init(id: "bcKunde", titel: "BC an Kunden geschickt")]),
        .init(id: "trucker", titel: "Vorlauf gebucht", symbol: "truck.box", hinweis: "Trucker / Ladetermin",
              status: .gebuchtTrucker),
        .init(id: "verladung", titel: "Container geladen", symbol: "shippingbox", status: .geladen,
              unterpunkte: [.init(id: "verschifft", titel: "Container verschifft")]),
        .init(id: "zoll", titel: "Zolldocs erledigt", symbol: "checkmark.seal", hinweis: "MRN / Z-Nr.",
              status: .zolldocs,
              unterpunkte: [.init(id: "si", titel: "SI & VGM an Reederei geschickt")]),
        .init(id: "bl", titel: "BL versendet", symbol: "envelope", hinweis: "Original / Seaway / Telex",
              status: .blVersendet,
              unterpunkte: [.init(id: "entwurfGesendet", titel: "Entwurf an Kunden zur Prüfung geschickt"),
                            .init(id: "blEntwurf", titel: "Entwurf vom Kunden freigegeben")]),
        .init(id: "rechnung", titel: "Abgerechnet", symbol: "eurosign.circle",
              hinweis: "Rechnungsnr.", status: .abgerechnet,
              unterpunkte: [.init(id: "bezahlt", titel: "Zahlung eingegangen")])
    ]

    static let lkw: [SchrittVorlage] = [
        .init(id: "auftrag", titel: "Auftrag erfasst", symbol: "tray.and.arrow.down",
              unterpunkte: [.init(id: "bcKunde", titel: "Auftragsbestätigung an Kunden geschickt")]),
        .init(id: "trucker", titel: "Trucker gebucht", symbol: "truck.box",
              hinweis: "Trucker / Ladetermin", status: .gebuchtTrucker),
        .init(id: "zoll", titel: "Zolldocs erledigt", symbol: "checkmark.seal", hinweis: "MRN / T1",
              status: .zolldocs),
        .init(id: "abgeholt", titel: "Ware geladen", symbol: "shippingbox", status: .geladen,
              unterpunkte: [.init(id: "zugestellt", titel: "Zugestellt / CMR zurück")]),
        .init(id: "rechnung", titel: "Abgerechnet", symbol: "eurosign.circle",
              hinweis: "Rechnungsnr.", status: .abgerechnet,
              unterpunkte: [.init(id: "bezahlt", titel: "Zahlung eingegangen")])
    ]

    static let luft: [SchrittVorlage] = [
        .init(id: "auftrag", titel: "Auftrag erfasst", symbol: "tray.and.arrow.down"),
        .init(id: "airline", titel: "Bei Airline gebucht", symbol: "airplane", hinweis: "Airline / Flug",
              status: .gebuchtReeder,
              unterpunkte: [.init(id: "bcKunde", titel: "Buchung an Kunden geschickt")]),
        .init(id: "trucker", titel: "Vorlauf gebucht", symbol: "truck.box", hinweis: "Trucker / Termin",
              status: .gebuchtTrucker),
        .init(id: "zoll", titel: "Zolldocs erledigt", symbol: "checkmark.seal", hinweis: "MRN", status: .zolldocs),
        .init(id: "awb", titel: "AWB versendet", symbol: "envelope", status: .blVersendet,
              unterpunkte: [.init(id: "abgeflogen", titel: "Abgeflogen")]),
        .init(id: "rechnung", titel: "Abgerechnet", symbol: "eurosign.circle",
              hinweis: "Rechnungsnr.", status: .abgerechnet,
              unterpunkte: [.init(id: "bezahlt", titel: "Zahlung eingegangen")])
    ]

    static func vorlagen(fuer art: Transportart) -> [SchrittVorlage] {
        switch art {
        case .lkw: lkw
        case .luft: luft
        default: see
        }
    }

    /// Alle Schritte aller Abläufe (für den Filter in der Auftragsliste), ohne Doppelte
    static var alleSchritte: [SchrittVorlage] {
        var gesehen = Set<String>()
        return (see + lkw + luft).filter { gesehen.insert($0.id).inserted }
    }

    /// Reihenfolge, in der der Status nur vorwärts nachgezogen wird
    static let statusReihenfolge: [AuftragStatus] = [.angelegt, .gebuchtReeder, .gebuchtTrucker, .geladen,
                                                      .zolldocs, .blVersendet, .abgerechnet]
}

// MARK: - Team

enum Team {
    /// Wer an diesem Mac arbeitet (pro Mac gespeichert)
    static let aktuellSchluessel = "aktuellerMitarbeiter"

    static func liste(_ text: String) -> [String] {
        text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static var mitarbeiter: [String] { liste(Einstellung.mitarbeiter.wert) }
    static var aktuell: String { UserDefaults.standard.string(forKey: aktuellSchluessel) ?? "" }
}

// MARK: - Auftrag: Schritte

extension Auftrag {
    /// Schritte passend zu Transportart, Export/Import und Truck/Zug
    var ablauf: [SchrittVorlage] {
        let import_ = richtung == .einfuhr
        return Ablauf.vorlagen(fuer: transportart).map { (v: SchrittVorlage) -> SchrittVorlage in
            switch v.id {
            case "trucker" where transportart != .lkw:
                let lauf = import_ ? "Nachlauf" : "Vorlauf"
                return SchrittVorlage(id: v.id, titel: "\(lauf) gebucht (\(vorlaufZug ? "Zug" : "Truck"))",
                                      symbol: vorlaufZug ? "tram" : "truck.box",
                                      hinweis: v.hinweis, status: v.status, unterpunkte: v.unterpunkte)
            case "zoll" where import_:
                return SchrittVorlage(id: v.id, titel: "Zolldocs Einfuhr erledigt", symbol: v.symbol,
                                      hinweis: v.hinweis, status: v.status, unterpunkte: v.unterpunkte)
            default:
                return v
            }
        }
    }

    func schritt(_ id: String) -> Arbeitsschritt? { schritte.first { $0.id == id } }

    func istErledigt(_ id: String) -> Bool { schritt(id)?.erledigtAm != nil }

    var erledigteSchritte: Int { ablauf.filter { istErledigt($0.id) }.count }

    var naechsterSchritt: SchrittVorlage? { ablauf.first { !istErledigt($0.id) } }

    /// Zuletzt erledigter Schritt (für die Anzeige "Viktor · 27.11. BL geschickt")
    var letzterSchritt: (vorlage: SchrittVorlage, eintrag: Arbeitsschritt)? {
        var bester: (vorlage: SchrittVorlage, eintrag: Arbeitsschritt)?
        for v in ablauf {
            guard let s = schritt(v.id), let am = s.erledigtAm else { continue }
            if let b = bester, let bAm = b.eintrag.erledigtAm, bAm >= am { continue }
            bester = (vorlage: v, eintrag: s)
        }
        return bester
    }

    private func aendern(_ id: String, _ block: (inout Arbeitsschritt) -> Void) {
        var liste = schritte
        if let i = liste.firstIndex(where: { $0.id == id }) {
            block(&liste[i])
        } else {
            var neu = Arbeitsschritt(id: id)
            block(&neu)
            liste.append(neu)
        }
        schritte = liste
    }

    func setzeSchritt(_ id: String, erledigt: Bool, von name: String = Team.aktuell, notiz: String? = nil) {
        aendern(id) { s in
            s.erledigtAm = erledigt ? Date() : nil
            s.erledigtVon = erledigt ? name : ""
            s.automatisch = nil
            s.uebersprungen = nil
            if let notiz, !notiz.isEmpty { s.notiz = notiz }
        }
        statusBerechnen()
    }

    /// Kurzer Inhalt eines Schritts für die einzeilige Anzeige
    func zusammenfassung(_ id: String) -> String {
        let notiz = schritt(id)?.notiz ?? ""
        let teile: [String]
        switch id {
        case "auftrag":
            teile = [kunde.map { $0.kundennummer > 0 ? "\($0.kundennummer) \($0.name)" : $0.name } ?? "",
                     "Ladung \(abholdatum.kurz)", ladestelle?.name ?? "",
                     kundenReferenz.isEmpty ? "" : "Ref. \(kundenReferenz)"]
        case "reederei", "airline":
            teile = [frachtfuehrer?.name ?? "", bookingNummer.isEmpty ? "" : "BC \(bookingNummer)", schiff]
        case "trucker":
            teile = [halblauf && transportart != .lkw
                        ? "Hin: \(trucker?.name ?? "offen") · Rück: \(trucker2?.name ?? "offen")"
                        : (trucker?.name ?? ""),
                     trucker == nil ? "" : abholdatum.kurz,
                     leerdepot.map { "Depot \($0.name)" } ?? "", abgabeTerminal.map { "→ \($0.name)" } ?? ""]
        case "verladung": teile = [containerNummer]
        case "verschifft": teile = [schiff, reise]
        case "zoll": teile = [zNummer]
        case "bl", "awb": teile = [blNummer]
        case "zugestellt": teile = [zustelldatum.kurz]
        default: teile = []
        }
        return (teile + [notiz]).filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Schritt wird nicht gebraucht → überspringen (zählt wie erledigt, ist aber als übersprungen markiert)
    func ueberspringen(_ id: String, von name: String = Team.aktuell) {
        aendern(id) { s in
            s.erledigtAm = Date()
            s.erledigtVon = name
            s.automatisch = nil
            s.uebersprungen = true
        }
        statusBerechnen()
    }

    func setzeNotiz(_ id: String, _ text: String) {
        aendern(id) { $0.notiz = text }
    }

    func setzeMitarbeiter(_ id: String, _ name: String) {
        aendern(id) { $0.erledigtVon = name }
    }

    var naechsteKategorie: SchrittKategorie { naechsterSchritt?.kategorie ?? .fertig }

    /// Farbe für „Als Nächstes“ – überall gleich:
    /// Rot = blockiert (Buchungsnummer fehlt), Orange = nachfassen, sonst die Farbe der Kategorie
    var naechsteFarbe: Color {
        guard status.istOffen else { return status.farbe }
        if let n = naechsterSchritt, bcFehlt, n.id == "reederei" || n.id == "airline" { return .red }
        if freigabeOffen { return .orange }
        return naechsteKategorie.farbe
    }

    /// Name eines Status in den Worten des Ablaufs (z. B. „Bei Reederei gebucht“, „Trucker gebucht“)
    func statusName(_ s: AuftragStatus) -> String {
        guard let schritt = ablauf.first(where: { $0.status == s }) else { return s.rawValue }
        // ohne den Zusatz „(Truck)“ / „(Zug)“
        return schritt.titel.components(separatedBy: " (").first ?? schritt.titel
    }

    /// Aktueller Status in den Worten des Ablaufs
    var statusText: String { statusName(status) }

    /// Schritte aus den eingetragenen Feldern ableiten:
    /// Buchungsnummer → "bei Reederei gebucht" (LKW: Trucker, Luft: Airline) → Status "Gebucht";
    /// Trucker ausgewählt → "Trucker gebucht";
    /// Z-Nummer → "Zoll erledigt". Wird das Feld wieder geleert, nimmt die App ihren eigenen Haken zurück.
    func automatischeSchritte(von name: String = Team.aktuell) {
        let truckerName = trucker?.name ?? ""
        // Kunde eingetragen → Auftrag liegt vor
        regel("auftrag", kunde?.name ?? "", name)
        switch transportart {
        case .lkw:
            regel("trucker", bookingNummer + truckerName, name)
        case .luft:
            regel("airline", bookingNummer, name)
            regel("trucker", truckerKomplett ? truckerName : "", name)
        default:
            regel("reederei", bookingNummer, name)
            // Container-Nummer eingetragen → Container geladen
            if transportart == .seeFCL || transportart == .kombiniert {
                // nur eine gültige Nummer (Prüfziffer stimmt) hakt automatisch ab
                regel("verladung", ContainerNummer.istGueltig(containerNummer) ? containerNummer : "", name)
            }
            // Halblauf zählt erst, wenn beide Läufe vergeben sind
            regel("trucker", truckerKomplett ? truckerName : "", name)
        }
        regel("zoll", zNummer, name)
    }

    private func regel(_ id: String, _ wert: String, _ name: String) {
        let leer = wert.trimmingCharacters(in: .whitespaces).isEmpty
        if !leer, !istErledigt(id) {
            aendern(id) { s in
                s.erledigtAm = Date()
                s.erledigtVon = name
                s.automatisch = true
            }
            statusBerechnen()
        } else if leer, let s = schritt(id), s.erledigtAm != nil, s.automatisch == true {
            aendern(id) { s in
                s.erledigtAm = nil
                s.erledigtVon = ""
                s.automatisch = nil
            }
            statusBerechnen()
        }
    }

    /// Der Status ergibt sich nur aus den Schritten: höchster erledigter Schritt.
    /// Storniert und Archiviert bleiben, bis man den Auftrag wieder öffnet.
    func statusBerechnen() {
        guard status != .storniert, status != .archiviert else { return }
        let r = Ablauf.statusReihenfolge
        let ziel = ablauf.filter { istErledigt($0.id) }
            .compactMap(\.status)
            .compactMap { r.firstIndex(of: $0) }
            .max() ?? 0
        if status != r[ziel] { status = r[ziel] }
    }

    /// Stornierten oder archivierten Auftrag wieder öffnen
    func wiederOeffnen() {
        // Storno bleibt nachvollziehbar: als Zeile in den Notizen festhalten
        if status == .storniert, !stornoGrund.isEmpty {
            let zeile = "Storniert am \(stornoAm.deutsch) von \(stornoVon): \(stornoGrund) (wieder geöffnet)"
            notizen = notizen.isEmpty ? zeile : notizen + "\n" + zeile
        }
        stornoGrund = ""
        stornoAm = Date.distantPast
        stornoVon = ""
        status = .angelegt
        statusBerechnen()
    }

    /// Auftrag stornieren: bleibt in der Liste (unter „Archiv anzeigen“), mit Begründung und Mitarbeiter
    func stornieren(grund: String) {
        stornoGrund = grund.trimmingCharacters(in: .whitespacesAndNewlines)
        stornoAm = Date()
        stornoVon = Team.aktuell
        status = .storniert
    }
}

enum Storno {
    /// Fragt nach dem Grund und storniert dann. Ohne Begründung wird nicht storniert.
    @MainActor
    static func fragen(_ liste: [Auftrag]) {
        let offen = liste.filter { $0.status != .storniert }
        guard !offen.isEmpty else { return }
        var hinweis = ""
        while true {
            let a = NSAlert()
            a.alertStyle = .warning
            a.messageText = offen.count == 1 ? "Auftrag \(offen[0].nummer) stornieren?" : "\(offen.count) Aufträge stornieren?"
            a.informativeText = (hinweis.isEmpty ? "" : hinweis + "\n\n")
                + "Der Auftrag bleibt erhalten und lässt sich wieder öffnen. Bitte kurz erklären, was passiert ist – "
                + "z. B. „Kunde hat die Verladung abgesagt“."
            let feld = NSTextField(frame: NSRect(x: 0, y: 0, width: 380, height: 70))
            feld.placeholderString = "Was ist passiert?"
            feld.usesSingleLineMode = false
            feld.cell?.wraps = true
            feld.cell?.isScrollable = false
            a.accessoryView = feld
            a.addButton(withTitle: "Stornieren")
            a.addButton(withTitle: "Abbrechen")
            a.window.initialFirstResponder = feld
            guard a.runModal() == .alertFirstButtonReturn else { return }
            let grund = feld.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if grund.isEmpty { hinweis = "Ohne Begründung kann nicht storniert werden."; continue }
            for x in offen { x.stornieren(grund: grund) }
            return
        }
    }
}

/// Hinweis oben im Auftrag: wer wann warum storniert hat
struct StornoHinweis: View {
    let auftrag: Auftrag
    var body: some View {
        if auftrag.status == .storniert {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Storniert – Anmerkung", systemImage: "xmark.circle.fill")
                        .font(.headline)
                        .foregroundStyle(.orange)
                    if auftrag.stornoGrund.isEmpty {
                        Text("Ohne Begründung storniert.").foregroundStyle(.secondary)
                    } else {
                        Text(auftrag.stornoGrund)
                        Text("\(auftrag.stornoVon.isEmpty ? "–" : auftrag.stornoVon) · \(auftrag.stornoAm.deutsch)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

extension Date {
    /// 14:05
    var uhrzeit: String {
        formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(deLocale))
    }
}

/// Kurzanzeige in der Auftragsliste
struct SchrittKurzinfo: View {
    let auftrag: Auftrag

    var body: some View {
        HStack(spacing: 6) {
            Text("\(auftrag.erledigteSchritte)/\(auftrag.ablauf.count)")
                .monospacedDigit()
            if let n = auftrag.naechsterSchritt {
                Text("Als Nächstes: \(auftrag.naechsterText)").lineLimit(1).foregroundStyle(auftrag.naechsteFarbe)
            } else {
                Text("Alle Schritte erledigt").foregroundStyle(.green)
            }
            if let l = auftrag.letzterSchritt, !l.eintrag.erledigtVon.isEmpty {
                Spacer(minLength: 4)
                Text(l.eintrag.anzeigeName).foregroundStyle(.tertiary)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}
