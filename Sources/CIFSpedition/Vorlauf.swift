import SwiftUI
import SwiftData
import AppKit

// MARK: - Buchung, Schiffsdaten, Vorlauf (Rundlauf / Halblauf) und die Mails dazu

/// Welcher Teil des Vorlaufs an einen Trucker geht
enum Lauf {
    case rund, hin, rueck

    /// Name im Mail-Protokoll
    var mailArt: String {
        switch self {
        case .rund: return "Rundlauf"
        case .hin: return "Hinlauf"
        case .rueck: return "Rücklauf"
        }
    }

    var titel: String {
        switch self {
        case .rund: return "Rundlauf"
        case .hin: return "Hinlauf (Leercontainer → Ladestelle)"
        case .rueck: return "Rücklauf (Ladestelle → Terminal)"
        }
    }
}

enum Containertypen {
    static let alle = [
        "20' DV (20GP)", "40' DV (40GP)", "40' HC (40HQ)", "45' HC (45HQ)",
        "20' Reefer (20RF)", "40' Reefer HC (40RH)", "40' NOR (Non-Operating Reefer)",
        "20' Open Top (20OT)", "40' Open Top (40OT)", "40' Open Top HC",
        "20' Flat Rack (20FR)", "40' Flat Rack (40FR)", "40' Flat Rack HC",
        "20' Platform (20PL)", "40' Platform (40PL)",
        "20' Tank (20TK)", "20' Bulk", "40' HC Pallet Wide"
    ]
}

extension Date {
    /// false = Datum noch nicht eingetragen (gespeichert als distantPast)
    var istGesetzt: Bool { self > Date(timeIntervalSinceReferenceDate: 0) }
}

extension Auftrag {
    /// Vorlauf komplett vergeben: Rundlauf = ein Trucker, Halblauf = beide Läufe
    var truckerKomplett: Bool {
        if halblauf && transportart != .lkw { return trucker != nil && trucker2 != nil }
        return trucker != nil
    }

    /// Halblauf, aber erst einer der beiden Läufe vergeben
    var vorlaufHalb: Bool {
        halblauf && transportart != .lkw && ((trucker == nil) != (trucker2 == nil))
    }

    /// Text für "Als Nächstes" in Liste und Wochenplan
    var naechsterText: String {
        guard let n = naechsterSchritt else { return "Alles erledigt" }
        if n.id == "trucker" && vorlaufHalb {
            return trucker == nil ? "Halblauf: Hinlauf fehlt" : "Halblauf: Rücklauf fehlt"
        }
        return n.titel
    }

    var containerText: String {
        guard !containertyp.isEmpty else { return "" }
        return containerAnzahl > 1 ? "\(containerAnzahl) × \(containertyp)" : containertyp
    }

    // MARK: Kurzanzeige: Ladeort / Bestimmungshafen / Container / Abgangshafen + Terminal

    static func hafenKurz(_ name: String) -> String {
        let t = name.trimmingCharacters(in: .whitespaces)
        let bekannt: [String: String] = [
            "hamburg": "HH", "bremerhaven": "BHV", "wilhelmshaven": "WHV", "bremen": "BRE",
            "rotterdam": "RTM", "antwerpen": "ANR", "antwerp": "ANR",
            "zeebrügge": "ZEE", "zeebrugge": "ZEE", "le havre": "LEH", "gdansk": "GDN"
        ]
        if let k = bekannt[t.lowercased()] { return k }
        if t.count <= 4 { return t.uppercased() }
        return String(t.prefix(3)).uppercased()
    }

    /// Kürzel in Klammern, z. B. "40HQ" aus "40' HC (40HQ)" oder "CTA" aus "HHLA … (CTA)"
    static func klammerKuerzel(_ text: String) -> String? {
        guard let auf = text.lastIndex(of: "("), let zu = text.lastIndex(of: ")"), auf < zu else { return nil }
        let inhalt = text[text.index(after: auf)..<zu]
        let erstes = inhalt.split(separator: ",").first.map(String.init) ?? ""
        return erstes.isEmpty ? nil : erstes
    }

    /// "MSC" bzw. "MSC über Agent XY", wenn über einen Agenten gebucht wurde
    var reedereiKurz: String {
        let r = frachtfuehrer.map { $0.name.split(separator: " ").first.map(String.init) ?? $0.name } ?? ""
        guard ueberAgent, let ag = agent, !ag.name.isEmpty else { return r }
        let a = ag.name.split(separator: " ").first.map(String.init) ?? ag.name
        return r.isEmpty ? "über \(a)" : "\(r) über \(a)"
    }

    /// Mit Ladedatum vorne, z. B. "01.12. · Hamm / POT / 40HQ / RTM ECT"
    var kurzzeile: String {
        let tag = abholdatum.formatted(.dateTime.day(.twoDigits).month(.twoDigits).locale(deLocale))
        let rest = kurzzeileOhneDatum
        return rest.isEmpty ? tag : "\(tag) · \(rest)"
    }

    var kurzzeileOhneDatum: String {
        let ladeort = ladestelle.map { $0.ort.isEmpty ? $0.name : $0.ort } ?? abholort
        let ziel = zielort.isEmpty ? "" : Auftrag.hafenKurz(zielort)
        var container = containertyp.isEmpty ? "" : (Auftrag.klammerKuerzel(containertyp) ?? containertyp)
        if !container.isEmpty && containerAnzahl > 1 { container = "\(containerAnzahl)×\(container)" }
        let hafenName = abgangshafen.isEmpty ? (abgabeTerminal?.ort ?? "") : abgangshafen
        let terminal = abgabeTerminal.map { Auftrag.klammerKuerzel($0.name) ?? ($0.name.split(separator: " ").first.map(String.init) ?? "") } ?? ""
        let ausgang = [hafenName.isEmpty ? "" : Auftrag.hafenKurz(hafenName), terminal]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return [ladeort, ziel, container, ausgang].filter { !$0.isEmpty }.joined(separator: " / ")
    }

    // MARK: Mail-Protokoll

    func mailMerken(_ art: String, an: String, dateien: [String]? = nil) {
        mails = mails + [MailEintrag(art: art, an: an, am: Date(), von: Team.aktuell, dateien: dateien)]
    }

    func letzteMail(_ art: String) -> MailEintrag? {
        mails.last { $0.art == art }
    }

    /// "Auftragsbestätigung 27.11. · Hinlauf 27.11." (je Art die letzte)
    var mailUebersicht: String {
        var gesehen = Set<String>()
        return mails.reversed()
            .filter { gesehen.insert($0.art).inserted }
            .reversed()
            .map { "\($0.art) \($0.am.kurz)" }
            .joined(separator: " · ")
    }

    var schiffText: String {
        guard !schiff.isEmpty else { return "" }
        return reise.isEmpty ? schiff : "\(schiff) / \(reise)"
    }
}

// MARK: - Bausteine

/// Datum, das auch leer sein darf (ETD, ETA, Closing)
struct OptionalDatum: View {
    @Binding var datum: Date
    var mitUhrzeit = false

    var body: some View {
        HStack(spacing: 4) {
            if datum.istGesetzt {
                DatePicker("Datum", selection: $datum,
                           displayedComponents: mitUhrzeit ? [.date, .hourAndMinute] : [.date])
                    .datePickerStyle(.field)
                    .labelsHidden()
                    .fixedSize()
                Button {
                    datum = .distantPast
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.borderless)
                .help("Datum entfernen")
            } else {
                Button("Datum eintragen") {
                    datum = Calendar.current.startOfDay(for: Date())
                }
            }
        }
    }
}

private func feldBox<Inhalt: View>(_ titel: String, @ViewBuilder _ inhalt: () -> Inhalt) -> some View {
    VStack(alignment: .leading, spacing: 4) {
        Text(titel)
            .font(.caption)
            .foregroundStyle(.secondary)
        inhalt()
    }
    .frame(maxWidth: .infinity, alignment: .leading)
}

private func gruppe<Inhalt: View>(_ titel: String, _ symbol: String,
                                  @ViewBuilder _ inhalt: () -> Inhalt) -> some View {
    let felder = inhalt()
    return VStack(alignment: .leading, spacing: 8) {
        Label(titel, systemImage: symbol)
            .font(.subheadline.weight(.semibold))
        // so viele Spalten wie Platz ist – nichts wird abgeschnitten
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 12, alignment: .topLeading)],
                  alignment: .leading, spacing: 8) {
            felder
        }
    }
    .padding(10)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.07)))
}

private func eingabe(_ platzhalter: String, _ wert: Binding<String>) -> some View {
    TextField(platzhalter, text: wert)
        .textFieldStyle(.roundedBorder)
        .labelsHidden()
}

struct ContainertypWahl: View {
    @Bindable var auftrag: Auftrag

    var body: some View {
        HStack(spacing: 6) {
            Picker("Containertyp", selection: $auftrag.containertyp) {
                Text("– bitte wählen –").tag("")
                ForEach(Containertypen.alle, id: \.self) { t in
                    Text(t).tag(t)
                }
                if !auftrag.containertyp.isEmpty, !Containertypen.alle.contains(auftrag.containertyp) {
                    Text(auftrag.containertyp).tag(auftrag.containertyp)
                }
            }
            .labelsHidden()
            .fixedSize()
            Text("\(auftrag.containerAnzahl) ×")
                .monospacedDigit()
            Stepper("Anzahl", value: $auftrag.containerAnzahl, in: 1...99)
                .labelsHidden()
                .fixedSize()
                .help("Anzahl Container")
        }
    }
}

// MARK: - Schritt „Bei Reederei gebucht“: Buchung und Schiffsdaten

struct BuchungFelder: View {
    @Bindable var auftrag: Auftrag

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Picker("Gebucht", selection: $auftrag.ueberAgent) {
                    Text("Direkt bei der Reederei").tag(false)
                    Text("Über Agent").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer(minLength: 8)
                Button {
                    AuftragsMail.buchungsanfrage(auftrag)
                } label: {
                    Label("Buchungsanfrage senden …", systemImage: "envelope")
                }
                .help("Fertige Mail an \(auftrag.ueberAgent ? "den Agenten" : "die Reederei") mit Container, Termin, Häfen und Ware")
                if let m = auftrag.letzteMail(AuftragsMail.anfrageArt) {
                    Label("gesendet \(m.am.kurz)", systemImage: "checkmark")
                        .font(.caption)
                        .foregroundStyle(.green)
                        .help("Buchungsanfrage am \(m.am.deutsch) \(m.am.uhrzeit) an \(m.an.isEmpty ? "–" : m.an) (\(m.von))")
                }
            }
            if auftrag.ueberAgent {
                gruppe("Agent", "person.badge.shield.checkmark") {
                    feldBox("Agent") { AdressWahl(rolle: .agent, auswahl: $auftrag.agent) }
                    feldBox("Referenz des Agenten") { eingabe("", $auftrag.agentReferenz) }
                }
            }
            gruppe("Reederei", "doc.text") {
                feldBox("Reederei") {
                    AdressWahl(rolle: .frachtfuehrer, auswahl: $auftrag.frachtfuehrer, weitereRollen: [.agent, .sonstige])
                }
                feldBox("Booking-Nummer (BC) der Reederei") {
                    eingabe("", $auftrag.bookingNummer)
                        .onSubmit { auftrag.automatischeSchritte() }
                }
            }
            gruppe("Schiff", "ferry") {
                feldBox("Schiff") { SchiffWahl(name: $auftrag.schiff, reederei: auftrag.frachtfuehrer) }
                feldBox("Reise") { eingabe("Voyage", $auftrag.reise) }
                feldBox("ETD") { OptionalDatum(datum: $auftrag.etd) }
                feldBox("ETA") { OptionalDatum(datum: $auftrag.eta) }
            }
            gruppe("Häfen & Closing", "clock") {
                feldBox("Abgangshafen") { eingabe("", $auftrag.abgangshafen) }
                feldBox("Bestimmungshafen") { eingabe("", $auftrag.zielort) }
                feldBox("Ladeschluss am Terminal (CY-Closing)") { OptionalDatum(datum: $auftrag.closing, mitUhrzeit: true) }
                feldBox("Dokumentenschluss (SI / VGM)") { OptionalDatum(datum: $auftrag.docClosing, mitUhrzeit: true) }
            }
        }
    }
}

// MARK: - Schritt „Vorlauf gebucht“: Rundlauf oder Halblauf

struct VorlaufFelder: View {
    @Environment(\.modelContext) private var context
    @Bindable var auftrag: Auftrag
    @Query(sort: \Partner.name) private var partner: [Partner]
    @State private var neuerTruckerFuer = 0

    private var truckerListe: [Partner] { partner.filter { $0.rolle == .trucker } }
    private var mitContainer: Bool { auftrag.transportart == .seeFCL || auftrag.transportart == .kombiniert }
    private var zug: Bool { auftrag.vorlaufZug && auftrag.transportart != .lkw }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if auftrag.transportart != .lkw {
                HStack(spacing: 12) {
                    Picker("Lauf", selection: $auftrag.halblauf) {
                        Text("Rundlauf").tag(false)
                        Text("Halblauf (2 Trucker)").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    Picker("Per", selection: $auftrag.vorlaufZug) {
                        Label("Truck", systemImage: "truck.box").tag(false)
                        Label("Zug", systemImage: "tram").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    Spacer(minLength: 0)
                }
            }

            if auftrag.halblauf && auftrag.transportart != .lkw {
                truckerZeile("Hinlauf: Leercontainer → Ladestelle", auswahl: $auftrag.trucker, nr: 1, lauf: .hin)
                truckerZeile("Rücklauf: Ladestelle → Terminal", auswahl: $auftrag.trucker2, nr: 2, lauf: .rueck)
                if auftrag.vorlaufHalb {
                    Label("Erst ein Lauf vergeben – der Vorlauf ist halb gebucht.", systemImage: "circle.lefthalf.filled")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.orange)
                }
            } else {
                truckerZeile(zug ? "Bahn / Operateur" : "Trucker (Rundlauf)", auswahl: $auftrag.trucker, nr: 1, lauf: .rund)
            }

            if mitContainer {
                gruppe("Leercontainer abholen", "shippingbox") {
                    feldBox("Leerdepot") { AdressWahl(rolle: .leerdepot, auswahl: $auftrag.leerdepot) }
                    feldBox("Pick-up-Referenz") { eingabe("Referenz", $auftrag.pickupReferenz) }
                }
            }
            gruppe("Laden", "arrow.down.to.line") {
                feldBox("Ladestelle") {
                    AdressWahl(rolle: .ladestelle, auswahl: $auftrag.ladestelle, zusatz: auftrag.kunde)
                }
                feldBox("Lade-Referenz") { eingabe("Referenz", $auftrag.ladeReferenz) }
                feldBox("Ladetermin") {
                    DatePicker("Ladetermin", selection: $auftrag.abholdatum, displayedComponents: [.date, .hourAndMinute])
                        .datePickerStyle(.field)
                        .labelsHidden()
                        .fixedSize()
                }
            }
            if mitContainer {
                gruppe("Voll abgeben", "arrow.up.to.line") {
                    feldBox("Abgabeterminal") { AdressWahl(rolle: .terminal, auswahl: $auftrag.abgabeTerminal) }
                    feldBox("Abgabe-Referenz") { eingabe("Referenz", $auftrag.abgabeReferenz) }
                    feldBox("Ladeschluss (CY-Closing)") { OptionalDatum(datum: $auftrag.closing, mitUhrzeit: true) }
                }
            }
        }
        .sheet(isPresented: Binding(get: { neuerTruckerFuer != 0 }, set: { if !$0 { neuerTruckerFuer = 0 } })) {
            NeuerTruckerSheet { t in
                context.insert(t)
                if neuerTruckerFuer == 2 { auftrag.trucker2 = t } else { auftrag.trucker = t }
                try? context.save()
            }
        }
    }

    private func truckerZeile(_ titel: String, auswahl: Binding<Partner?>, nr: Int, lauf: Lauf) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titel)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                Image(systemName: auswahl.wrappedValue == nil ? "circle" : "checkmark.circle.fill")
                    .foregroundStyle(auswahl.wrappedValue == nil ? Color.secondary : Color.green)
                Picker("Trucker", selection: auswahl) {
                    Text("– noch nicht vergeben –").tag(nil as Partner?)
                    ForEach(truckerListe) { t in
                        Text(t.ort.isEmpty ? t.name : "\(t.name) · \(t.ort)").tag(t as Partner?)
                    }
                }
                .labelsHidden()
                Button {
                    neuerTruckerFuer = nr
                } label: {
                    Image(systemName: "plus")
                }
                .help("Neuen Trucker anlegen")
                Button {
                    AuftragsMail.trucker(auftrag, lauf: lauf)
                } label: {
                    Label("Auftrag senden …", systemImage: "envelope")
                }
                .help("\(lauf.titel) per Mail an den Trucker")
                if let m = auftrag.letzteMail(lauf.mailArt) {
                    Label("gesendet \(m.am.kurz)", systemImage: "checkmark")
                        .font(.caption)
                        .foregroundStyle(.green)
                        .help("\(lauf.titel) am \(m.am.deutsch) \(m.am.uhrzeit) an \(m.an.isEmpty ? "–" : m.an) (\(m.von))")
                }
            }
        }
    }
}

// MARK: - Mails an Kunden und Trucker

enum AuftragsMail {
    /// Öffnet in Apple Mail eine fertige Mail – sie wird erst verschickt, wenn man auf Senden klickt
    static func oeffnen(an empfaenger: String, betreff: String, text: String, anhaenge: [URL] = []) {
        let liste = empfaenger.split(whereSeparator: { $0 == "," || $0 == ";" || $0 == " " })
            .map(String.init)
            .filter { !$0.isEmpty }
        // Mit Anhängen: fertige Nachricht (.eml mit „X-Unsent“) öffnen – so übernehmen Outlook und Apple Mail
        // die Dateien wirklich als Anhang (über die Teilen-Funktion von macOS verschwinden sie bei Outlook)
        if !anhaenge.isEmpty, let eml = entwurfsDatei(liste: liste, betreff: betreff, text: text, anhaenge: anhaenge) {
            NSWorkspace.shared.open(eml)
            return
        }
        if let dienst = NSSharingService(named: .composeEmail) {
            dienst.recipients = liste
            dienst.subject = betreff
            // Text plus Dateien als Anhang
            let inhalt: [Any] = [text as Any] + anhaenge.map { $0 as Any }
            if dienst.canPerform(withItems: inhalt) {
                dienst.perform(withItems: inhalt)
                return
            }
        }
        var teile = URLComponents()
        teile.scheme = "mailto"
        teile.path = liste.joined(separator: ",")
        teile.queryItems = [URLQueryItem(name: "subject", value: betreff), URLQueryItem(name: "body", value: text)]
        if let url = teile.url { NSWorkspace.shared.open(url) }
    }

    /// Mail als .eml im temporären Ordner: Empfänger, Betreff, Text und alle Anhänge, ungesendet
    private static func entwurfsDatei(liste: [String], betreff: String, text: String, anhaenge: [URL]) -> URL? {
        func kopf(_ t: String) -> String {
            t.allSatisfy(\.isASCII) ? t : "=?UTF-8?B?\(Data(t.utf8).base64EncodedString())?="
        }
        func umbruch(_ d: Data) -> String {
            d.base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
        }
        let grenze = "CIF-" + UUID().uuidString
        var m = "X-Unsent: 1\r\n"
        if !liste.isEmpty { m += "To: \(liste.joined(separator: ", "))\r\n" }
        m += "Subject: \(kopf(betreff))\r\nMIME-Version: 1.0\r\n"
        m += "Content-Type: multipart/mixed; boundary=\"\(grenze)\"\r\n\r\n"
        m += "--\(grenze)\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Transfer-Encoding: base64\r\n\r\n"
        m += umbruch(Data(text.utf8)) + "\r\n"
        for url in anhaenge {
            guard let daten = try? Data(contentsOf: url) else { return nil }
            let name = kopf(url.lastPathComponent)
            let art = url.pathExtension.lowercased() == "pdf" ? "application/pdf" : "application/octet-stream"
            m += "--\(grenze)\r\nContent-Type: \(art); name=\"\(name)\"\r\n"
            m += "Content-Transfer-Encoding: base64\r\n"
            m += "Content-Disposition: attachment; filename=\"\(name)\"\r\n\r\n"
            m += umbruch(daten) + "\r\n"
        }
        m += "--\(grenze)--\r\n"
        let ordner = FileManager.default.temporaryDirectory.appending(path: "CIF-Mails", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        let datei = ordner.appending(path: "Entwurf-\(UUID().uuidString.prefix(8)).eml")
        guard (try? m.data(using: .utf8)?.write(to: datei)) != nil else { return nil }
        return datei
    }

    private static func zeilen(_ paare: [(String, String)]) -> String {
        paare.filter { !$0.1.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .map { "\($0.0): \($0.1)" }
            .joined(separator: "\n")
    }

    /// Ein Block mit Überschrift, nur wenn etwas drinsteht
    private static func block(_ titel: String, _ paare: [(String, String)]) -> String {
        let inhalt = zeilen(paare)
        return inhalt.isEmpty ? "" : "\(titel.uppercased())\n\(inhalt)"
    }

    /// Adresse in einer Zeile: Name, Straße, PLZ Ort, Land, Ansprechpartner, Telefon
    private static func adresse(_ p: Partner?, einzeilig: Bool = true) -> String {
        guard let p else { return "" }
        let teile = [p.name, p.strasse, p.plzOrt, p.land == "Deutschland" ? "" : p.land,
                     p.ansprechpartner.isEmpty ? "" : "Ansprechpartner: \(p.ansprechpartner)",
                     p.telefon.isEmpty ? "" : "Tel. \(p.telefon)"]
            .filter { !$0.isEmpty }
        return teile.joined(separator: ", ")
    }

    private static func datum(_ d: Date, uhrzeit: Bool = false) -> String {
        guard d.istGesetzt else { return "" }
        return uhrzeit ? "\(d.deutsch) \(d.uhrzeit)" : d.deutsch
    }

    private static func ware(_ a: Auftrag) -> [(String, String)] {
        var packstuecke = ""
        if a.gesamtAnzahl > 0 {
            packstuecke = "\(a.gesamtAnzahl) Stück · \(a.gesamtGewicht.zahl(1)) kg · \(a.gesamtVolumen.zahl(3)) m³"
        }
        return [
            ("Ware", a.warenbeschreibung),
            ("Packstücke", packstuecke),
            ("Gefahrgut", a.gefahrgut ? "JA" : "")
        ]
    }

    private static func gruss(_ firma: Firma) -> String {
        let name = Team.aktuell
        // Firmenname steht schon in der Zeile davor – die Anschrift darunter ohne ihn
        let anschrift = [firma.strasse, firma.plzOrt].filter { !$0.isEmpty }.joined(separator: " · ")
        return ["Mit freundlichen Grüßen", "", name, firma.name, anschrift,
                firma.telefon.isEmpty ? "" : "Tel. \(firma.telefon)", firma.email]
            .enumerated()
            .filter { $0.offset == 1 || !$0.element.isEmpty }
            .map { $0.element }
            .joined(separator: "\n")
    }

    private static func schiffsdaten(_ a: Auftrag) -> [(String, String)] {
        [
            (a.transportart == .luft ? "Airline" : "Reederei", a.frachtfuehrer?.name ?? ""),
            ("Booking-Nr.", a.bookingNummer),
            ("Schiff / Reise", a.schiffText),
            ("Abgangshafen", a.abgangshafen.isEmpty ? (a.abgabeTerminal?.ort ?? "") : a.abgangshafen),
            ("Bestimmungshafen", a.zielort),
            ("ETD", datum(a.etd)),
            ("ETA", datum(a.eta)),
            ("CY-Closing", datum(a.closing, uhrzeit: true)),
            ("Doc-Closing", datum(a.docClosing, uhrzeit: true))
        ]
    }

    static func kunde(_ a: Auftrag) {
        let firma = Firma.aktuell
        let ref = a.kundenReferenz.isEmpty ? "" : " / Ihre Ref. \(a.kundenReferenz)"
        let teile = [
            block("Sendung", [
                ("Unsere Auftragsnummer", a.nummer),
                ("Ihre Referenz", a.kundenReferenz),
                ("Transport", "\(a.transportart.rawValue) (\(a.richtung.rawValue))"),
                ("Incoterm", a.incoterm),
                ("Container", a.containerText),
                ("Container-Nr.", a.containerNummer)
            ]),
            block("Verladung", [
                ("Ladetermin", "\(a.abholdatum.deutsch) \(a.abholdatum.uhrzeit)"),
                ("Ladestelle", a.ladestelle == nil ? a.abholort : adresse(a.ladestelle)),
                ("Lade-Referenz", a.ladeReferenz)
            ]),
            block("Schiff", schiffsdaten(a)),
            block("Ware", ware(a))
        ].filter { !$0.isEmpty }.joined(separator: "\n\n")

        let text = """
        Sehr geehrte Damen und Herren,

        vielen Dank für Ihren Auftrag. Hiermit bestätigen wir Ihnen folgende Sendung:

        \(teile)

        Bei Fragen oder Änderungen melden Sie sich bitte jederzeit.

        \(gruss(firma))
        """
        oeffnen(an: a.kunde?.email ?? "", betreff: "Auftragsbestätigung \(a.nummer)\(ref)", text: text)
        a.mailMerken("Auftragsbestätigung", an: a.kunde?.name ?? "")
        // Abhaken: Bestätigung an den Kunden ist raus
        if !a.istErledigt("bcKunde") {
            a.setzeSchritt("bcKunde", erledigt: true)
        }
    }

    static let containerArt = "Container-Nr."

    /// Entwurf (z. B. BL-Draft) als Anhang zur Prüfung an den Kunden
    static func entwurfZurPruefung(_ a: Auftrag, dateien: [AuftragsDatei]) {
        guard !dateien.isEmpty else { return }
        let firma = Firma.aktuell
        let ref = a.kundenReferenz.isEmpty ? "" : " / Ihre Ref. \(a.kundenReferenz)"
        let istBL = dateien.contains { $0.name.lowercased().contains("bl") || $0.name.lowercased().contains("b/l") }
        let art = istBL ? "BL-Entwurf" : "Entwurf"
        // Frist: Doc-Closing, sonst in 2 Tagen
        let frist: String
        if a.docClosing.istGesetzt, a.docClosing > Date() {
            frist = "bis spätestens \(a.docClosing.deutsch) \(a.docClosing.uhrzeit) (Doc-Closing)"
        } else {
            let tag = Calendar.current.date(byAdding: .day, value: 2, to: Date()) ?? Date()
            frist = "möglichst bis \(tag.deutsch)"
        }
        let daten = block("Auftrag", [
            ("Unsere Auftragsnummer", a.nummer),
            ("Ihre Referenz", a.kundenReferenz),
            ("Container", [a.containerNummer, a.containerText].filter { !$0.isEmpty }.joined(separator: " · ")),
            ("Schiff / Reise", a.schiffText),
            ("Bestimmungshafen", a.zielort),
            ("Anhang", dateien.map(\.name).joined(separator: ", "))
        ])
        let text = """
        Sehr geehrte Damen und Herren,

        anbei erhalten Sie den \(art) zur Prüfung. Bitte prüfen Sie alle Angaben und geben Sie uns \(frist) Ihre Freigabe oder senden Sie uns Ihre Korrekturen.

        \(daten)

        \(gruss(firma))
        """
        oeffnen(an: a.kunde?.email ?? "", betreff: "Bitte prüfen: \(art) – Auftrag \(a.nummer)\(ref)",
                text: text, anhaenge: dateien.map(\.url))
        a.mailMerken(Auftrag.entwurfMailArt, an: a.kunde?.name ?? "", dateien: dateien.map(\.name))
        if !a.istErledigt("entwurfGesendet") {
            a.setzeSchritt("entwurfGesendet", erledigt: true)
        }
    }
    static let anfrageArt = "Buchungsanfrage"

    /// Buchungsanfrage an den Agenten bzw. direkt an die Reederei
    static func buchungsanfrage(_ a: Auftrag) {
        let firma = Firma.aktuell
        let empfaenger = a.ueberAgent ? a.agent : a.frachtfuehrer
        var gewicht = ""
        if a.gesamtGewicht > 0 { gewicht = "\(a.gesamtGewicht.zahl(0)) kg" }
        let teile = [
            block("Buchungsanfrage", [
                ("Unsere Referenz", a.nummer),
                ("Reederei", a.ueberAgent ? (a.frachtfuehrer?.name ?? "") : ""),
                ("Container", a.containerText),
                ("Ladetermin", a.abholdatum.deutsch),
                ("Ladeort", a.ladestelle.map { $0.ort.isEmpty ? $0.name : $0.ort } ?? a.abholort),
                ("Abgangshafen", a.abgangshafen),
                ("Bestimmungshafen", a.zielort),
                ("Schiff / Reise (Wunsch)", a.schiffText),
                ("Ware", a.warenbeschreibung),
                ("Gewicht", gewicht),
                ("Gefahrgut", a.gefahrgut ? "JA" : "")
            ])
        ].filter { !$0.isEmpty }.joined(separator: "\n\n")

        let text = """
        Hallo,

        bitte buchen Sie für uns folgende Sendung und senden Sie uns die Buchungsbestätigung (BC) zu:

        \(teile)

        \(gruss(firma))
        """
        oeffnen(an: empfaenger?.email ?? "",
                betreff: "Buchungsanfrage \(a.nummer) · \(a.containerText.isEmpty ? "FCL" : a.containerText) · \(a.zielort)",
                text: text)
        a.mailMerken(anfrageArt, an: empfaenger?.name ?? "")
    }

    /// Kurze Mail an den Kunden: Containernummer zum Auftrag
    static func containerAnKunde(_ a: Auftrag) {
        let firma = Firma.aktuell
        let ref = a.kundenReferenz.isEmpty ? "" : " / Ihre Ref. \(a.kundenReferenz)"
        let teile = [
            block("Container", [
                ("Container-Nr.", a.containerNummer),
                ("Containertyp", a.containerText),
                ("Unsere Auftragsnummer", a.nummer),
                ("Ihre Referenz", a.kundenReferenz),
                ("Ladetermin", "\(a.abholdatum.deutsch) \(a.abholdatum.uhrzeit)"),
                ("Ladestelle", a.ladestelle == nil ? a.abholort : adresse(a.ladestelle))
            ]),
            block("Schiff", schiffsdaten(a))
        ].filter { !$0.isEmpty }.joined(separator: "\n\n")

        let text = """
        Sehr geehrte Damen und Herren,

        zu Ihrem Auftrag teilen wir Ihnen die Containernummer mit:

        \(teile)

        \(gruss(firma))
        """
        oeffnen(an: a.kunde?.email ?? "",
                betreff: "Containernummer \(a.containerNummer) – Auftrag \(a.nummer)\(ref)", text: text)
        a.mailMerken(containerArt, an: a.kunde?.name ?? "")
    }

    /// Transportauftrag an den Trucker – ohne Angabe: Rundlauf bzw. Hinlauf bei Halblauf
    static func trucker(_ a: Auftrag, lauf: Lauf? = nil) {
        let firma = Firma.aktuell
        let l: Lauf = lauf ?? (a.halblauf && a.transportart != .lkw ? Lauf.hin : Lauf.rund)
        let empfaenger = l == .rueck ? a.trucker2 : a.trucker
        let zug = a.vorlaufZug && a.transportart != .lkw

        let leer = block("1. Leercontainer abholen", [
            ("Leerdepot", adresse(a.leerdepot)),
            ("Pick-up-Referenz", a.pickupReferenz),
            ("Containertyp", a.containerText),
            ("Reederei", a.frachtfuehrer?.name ?? ""),
            ("Booking-Nr.", a.bookingNummer)
        ])
        let laden = block(l == .rueck ? "1. Beladenen Container abholen" : "2. Laden", [
            ("Ladestelle", a.ladestelle != nil ? adresse(a.ladestelle)
                : (a.abholort.isEmpty ? a.absender : a.abholort)),
            ("Lade-Referenz", a.ladeReferenz),
            (l == .rueck ? "Abholung ab" : "Ladetermin", "\(a.abholdatum.deutsch) \(a.abholdatum.uhrzeit)"),
            ("Container-Nr.", l == .rueck ? a.containerNummer : "")
        ])
        let abgabe = block(l == .rueck ? "2. Voll abgeben" : "3. Voll abgeben", [
            ("Abgabeterminal", adresse(a.abgabeTerminal)),
            ("Abgabe-Referenz", a.abgabeReferenz),
            ("Schiff / Reise", a.schiffText),
            ("Reederei", a.frachtfuehrer?.name ?? ""),
            ("Booking-Nr.", l == .rueck ? a.bookingNummer : ""),
            ("CY-Closing", datum(a.closing, uhrzeit: true)),
            ("Zoll (MRN)", a.zNummer)
        ])
        let lkw = block("Transport", [
            ("Abholort", a.abholort),
            ("Ziel", a.zielort),
            ("Entladestelle", a.empfaenger),
            ("Zustellung bis", a.transportart == .lkw ? a.zustelldatum.deutsch : "")
        ])

        var teile: [String]
        switch l {
        case .rund: teile = [leer, laden, abgabe]
        case .hin: teile = [leer, laden]
        case .rueck: teile = [laden, abgabe]
        }
        if a.transportart == .lkw || a.transportart == .luft { teile = [laden, lkw] }
        teile.append(block("Ware", ware(a)))
        let inhalt = teile.filter { !$0.isEmpty }.joined(separator: "\n\n")

        let art = zug ? "Bahntransport" : "Transport"
        let hinweis: String
        switch l {
        case .rund: hinweis = "hiermit beauftragen wir Sie mit folgendem \(art) (Rundlauf):"
        case .hin: hinweis = "hiermit beauftragen wir Sie mit folgendem \(art) (Halblauf: Leercontainer zur Ladestelle, dort abstellen):"
        case .rueck: hinweis = "hiermit beauftragen wir Sie mit folgendem \(art) (Halblauf: beladenen Container von der Ladestelle zum Terminal):"
        }

        let text = """
        Hallo,

        \(hinweis)

        Auftragsnummer (bitte auf allen Papieren und der Rechnung angeben): \(a.nummer)

        \(inhalt)

        Bitte bestätigen Sie den Auftrag kurz per Mail.

        \(gruss(firma))
        """
        let betreffLauf: String
        switch l {
        case .rund: betreffLauf = "Transportauftrag"
        case .hin: betreffLauf = "Transportauftrag Hinlauf"
        case .rueck: betreffLauf = "Transportauftrag Rücklauf"
        }
        oeffnen(an: empfaenger?.email ?? "",
                betreff: "\(betreffLauf) \(a.nummer) · Ladetermin \(a.abholdatum.deutsch)", text: text)
        a.mailMerken(l.mailArt, an: empfaenger?.name ?? "")
    }
}

// MARK: - Container-Nummer prüfen (ISO 6346: 4 Buchstaben, 6 Ziffern, 1 Prüfziffer)

enum ContainerNummer {
    enum Ergebnis: Equatable {
        case leer
        case gueltig
        case falschesFormat
        case falschePruefziffer(richtig: Int)
    }

    /// Großbuchstaben, ohne Leerzeichen, Bindestriche und Punkte
    static func bereinigt(_ text: String) -> String {
        text.uppercased().filter { $0.isLetter || $0.isNumber }
    }

    private static func wert(_ c: Character) -> Int? {
        if let z = c.wholeNumberValue { return z }
        guard let ascii = c.asciiValue, c >= "A", c <= "Z" else { return nil }
        // A = 10, dann fortlaufend – Vielfache von 11 werden übersprungen
        var n = 10
        var b: UInt8 = 65
        while b < ascii {
            n += 1
            if n % 11 == 0 { n += 1 }
            b += 1
        }
        return n
    }

    static func pruefen(_ text: String) -> Ergebnis {
        let t = Array(bereinigt(text))
        if t.isEmpty { return .leer }
        guard t.count == 11,
              t[0..<4].allSatisfy({ $0.isASCII && $0.isLetter }),
              t[4..<11].allSatisfy({ $0.isASCII && $0.isNumber }),
              "UJZ".contains(t[3]) else { return .falschesFormat }
        var summe = 0
        for i in 0..<10 {
            guard let w = wert(t[i]) else { return .falschesFormat }
            summe += w << i
        }
        let pruef = summe % 11 % 10
        return pruef == t[10].wholeNumberValue ? .gueltig : .falschePruefziffer(richtig: pruef)
    }

    static func istGueltig(_ text: String) -> Bool { pruefen(text) == .gueltig }
}

/// Grüner Haken oder rotes Warnzeichen neben dem Feld
struct ContainerPruefung: View {
    let nummer: String

    var body: some View {
        switch ContainerNummer.pruefen(nummer) {
        case .leer:
            EmptyView()
        case .gueltig:
            Image(systemName: "checkmark.seal.fill")
                .foregroundStyle(.green)
                .help("Container-Nummer ist gültig")
        case .falschesFormat:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .help("Keine gültige Container-Nummer – Format: 4 Buchstaben (letzter U, J oder Z) + 7 Ziffern, z. B. CSQU3054383")
        case .falschePruefziffer(let richtig):
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .help("Prüfziffer passt nicht – bei dieser Nummer müsste die letzte Ziffer \(richtig) sein. Bitte Nummer prüfen.")
        }
    }
}
