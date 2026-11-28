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
        case .bl: .orange
        case .rechnung: .green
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

    var kategorie: SchrittKategorie {
        switch id {
        case "zoll", "si": .zoll
        case "blEntwurf", "bl", "awb": .bl
        case "rechnung", "bezahlt": .rechnung
        default: .buchung
        }
    }
}

enum Ablauf {
    static let see: [SchrittVorlage] = [
        .init(id: "auftrag", titel: "Auftrag vom Kunden erhalten", symbol: "tray.and.arrow.down"),
        .init(id: "reederei", titel: "Bei Reederei gebucht (BC erhalten)", symbol: "ferry",
              hinweis: "Reederei / BC-Nr.", status: .gebuchtReeder),
        .init(id: "bcKunde", titel: "BC an Kunden geschickt", symbol: "paperplane"),
        .init(id: "trucker", titel: "Trucker gebucht", symbol: "truck.box", hinweis: "Trucker / Ladetermin",
              status: .gebuchtTrucker),
        .init(id: "verladung", titel: "Container geladen / am Terminal", symbol: "shippingbox", status: .geladen),
        .init(id: "zoll", titel: "Zoll / Ausfuhr erledigt", symbol: "checkmark.seal", hinweis: "MRN / Z-Nr.",
              status: .zolldocs),
        .init(id: "si", titel: "SI & VGM an Reederei geschickt", symbol: "doc.text"),
        .init(id: "blEntwurf", titel: "BL-Entwurf geprüft & freigegeben", symbol: "doc.text.magnifyingglass"),
        .init(id: "verschifft", titel: "Container verschifft", symbol: "water.waves",
              hinweis: "Schiff / Abfahrt"),
        .init(id: "bl", titel: "BL an Kunden geschickt", symbol: "envelope", hinweis: "Original / Seaway / Telex",
              status: .blVersendet),
        .init(id: "rechnung", titel: "Rechnung geschrieben", symbol: "eurosign.circle",
              hinweis: "Rechnungsnr.", status: .abgerechnet),
        .init(id: "bezahlt", titel: "Zahlung eingegangen", symbol: "banknote")
    ]

    static let lkw: [SchrittVorlage] = [
        .init(id: "auftrag", titel: "Auftrag vom Kunden erhalten", symbol: "tray.and.arrow.down"),
        .init(id: "trucker", titel: "Trucker gebucht", symbol: "truck.box",
              hinweis: "Trucker / Ladetermin", status: .gebuchtTrucker),
        .init(id: "bcKunde", titel: "Auftragsbestätigung an Kunden geschickt", symbol: "paperplane"),
        .init(id: "zoll", titel: "Zoll erledigt (falls nötig)", symbol: "checkmark.seal", hinweis: "MRN / T1",
              status: .zolldocs),
        .init(id: "abgeholt", titel: "Ware abgeholt", symbol: "shippingbox", status: .geladen),
        .init(id: "zugestellt", titel: "Zugestellt / CMR zurück", symbol: "checkmark.circle"),
        .init(id: "rechnung", titel: "Rechnung geschrieben", symbol: "eurosign.circle",
              hinweis: "Rechnungsnr.", status: .abgerechnet),
        .init(id: "bezahlt", titel: "Zahlung eingegangen", symbol: "banknote")
    ]

    static let luft: [SchrittVorlage] = [
        .init(id: "auftrag", titel: "Auftrag vom Kunden erhalten", symbol: "tray.and.arrow.down"),
        .init(id: "airline", titel: "Bei Airline gebucht", symbol: "airplane", hinweis: "Airline / Flug", status: .gebuchtReeder),
        .init(id: "bcKunde", titel: "Buchung an Kunden geschickt", symbol: "paperplane"),
        .init(id: "trucker", titel: "Vorlauf gebucht", symbol: "truck.box", hinweis: "Trucker / Termin",
              status: .gebuchtTrucker),
        .init(id: "zoll", titel: "Zoll / Ausfuhr erledigt", symbol: "checkmark.seal", hinweis: "MRN", status: .zolldocs),
        .init(id: "awb", titel: "AWB erstellt & an Kunden geschickt", symbol: "envelope", status: .blVersendet),
        .init(id: "abgeflogen", titel: "Abgeflogen", symbol: "airplane.departure"),
        .init(id: "rechnung", titel: "Rechnung geschrieben", symbol: "eurosign.circle",
              hinweis: "Rechnungsnr.", status: .abgerechnet),
        .init(id: "bezahlt", titel: "Zahlung eingegangen", symbol: "banknote")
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
                                      hinweis: v.hinweis, status: v.status)
            case "zoll" where import_:
                return SchrittVorlage(id: v.id, titel: "Zoll / Einfuhr erledigt", symbol: v.symbol,
                                      hinweis: v.hinweis, status: v.status)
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
        if erledigt {
            statusNachziehen()
        } else if let s = ablauf.first(where: { $0.id == id })?.status, s == status {
            // Haken zurückgenommen → Status auf den letzten erledigten Schritt zurücksetzen
            let r = Ablauf.statusReihenfolge
            let ziel = ablauf.filter { istErledigt($0.id) }
                .compactMap(\.status)
                .compactMap { r.firstIndex(of: $0) }
                .max() ?? 0
            status = r[ziel]
        }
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
        statusNachziehen()
    }

    func setzeNotiz(_ id: String, _ text: String) {
        aendern(id) { $0.notiz = text }
    }

    func setzeMitarbeiter(_ id: String, _ name: String) {
        aendern(id) { $0.erledigtVon = name }
    }

    var naechsteKategorie: SchrittKategorie { naechsterSchritt?.kategorie ?? .fertig }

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
            statusNachziehen()
        } else if leer, let s = schritt(id), s.erledigtAm != nil, s.automatisch == true {
            aendern(id) { s in
                s.erledigtAm = nil
                s.erledigtVon = ""
                s.automatisch = nil
            }
        }
    }

    /// Status nur vorwärts setzen; storniert/archiviert bleibt unverändert
    func statusNachziehen() {
        let r = Ablauf.statusReihenfolge
        guard let jetzt = r.firstIndex(of: status) else { return }
        let ziel = ablauf.filter { istErledigt($0.id) }
            .compactMap(\.status)
            .compactMap { r.firstIndex(of: $0) }
            .max() ?? -1
        if ziel > jetzt { status = r[ziel] }
    }
}

extension Date {
    /// 14:05
    var uhrzeit: String {
        formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(deLocale))
    }
}

// MARK: - Ansicht im Auftrag

struct BearbeitungSection: View {
    let auftrag: Auftrag
    @AppStorage(Team.aktuellSchluessel) private var ich = ""
    @AppStorage(Einstellung.mitarbeiter.rawValue) private var teamText = Einstellung.mitarbeiter.standard

    private var team: [String] { Team.liste(teamText) }

    var body: some View {
        Section {
            Picker("Ich bin", selection: $ich) {
                Text("– bitte wählen –").tag("")
                ForEach(team, id: \.self) { Text($0).tag($0) }
            }
            if ich.isEmpty {
                Label("Bitte oben auswählen, wer du bist – dann wird dein Name bei jedem Haken eingetragen.",
                      systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            ForEach(auftrag.ablauf) { v in
                SchrittZeile(auftrag: auftrag, vorlage: v, team: team, ich: ich)
            }
        } header: {
            HStack {
                Text("Bearbeitungsstand")
                Spacer()
                Text("\(auftrag.erledigteSchritte) von \(auftrag.ablauf.count) erledigt")
                    .foregroundStyle(.secondary)
            }
        } footer: {
            Text("Haken setzen = erledigt. Name und Uhrzeit werden automatisch eingetragen, der Auftragsstatus zieht mit. Die Schritte richten sich nach der Transportart.")
        }
    }
}

struct SchrittZeile: View {
    let auftrag: Auftrag
    let vorlage: SchrittVorlage
    let team: [String]
    let ich: String

    var body: some View {
        let eintrag = auftrag.schritt(vorlage.id)
        let erledigt = eintrag?.erledigtAm != nil
        HStack(alignment: .center, spacing: 10) {
            Button {
                auftrag.setzeSchritt(vorlage.id, erledigt: !erledigt, von: ich)
            } label: {
                Image(systemName: erledigt ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(erledigt ? Color.green : Color.secondary)
            }
            .buttonStyle(.borderless)
            .help(erledigt ? "Als offen markieren" : "Als erledigt markieren")

            VStack(alignment: .leading, spacing: 2) {
                Label(vorlage.titel, systemImage: vorlage.symbol)
                    .foregroundStyle(erledigt ? Color.secondary : Color.primary)
                if let eintrag, let am = eintrag.erledigtAm {
                    Text("\(eintrag.anzeigeName.isEmpty ? "unbekannt" : eintrag.anzeigeName) · \(am.kurz) \(am.uhrzeit)\(eintrag.automatisch == true ? " · automatisch" : "")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            // Notizfeld nur beim nächsten Schritt, bei erledigten oder wenn schon etwas drinsteht
            if erledigt || !(eintrag?.notiz.isEmpty ?? true) || vorlage.id == auftrag.naechsterSchritt?.id {
                TextField(vorlage.hinweis, text: Binding(
                    get: { auftrag.schritt(vorlage.id)?.notiz ?? "" },
                    set: { auftrag.setzeNotiz(vorlage.id, $0) }
                ))
                .textFieldStyle(.roundedBorder)
                .frame(width: 200)
                .labelsHidden()
            }

            if erledigt {
                Menu {
                    ForEach(team, id: \.self) { name in
                        Button(name) { auftrag.setzeMitarbeiter(vorlage.id, name) }
                    }
                } label: {
                    Image(systemName: "person.crop.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Erledigt von … ändern")
            }
        }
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
                Text("Als Nächstes: \(n.titel)").lineLimit(1).foregroundStyle(n.kategorie.farbe)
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
