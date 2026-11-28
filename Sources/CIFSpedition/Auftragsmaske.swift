import SwiftUI
import SwiftData
import AppKit

// MARK: - Neue Auftragsmaske
//
// Oben: Nummer, Kunde, Status, Export/Import, See/LKW/Luft und die Fortschrittsleiste.
// Darunter der Ablauf: erledigte Schritte einzeilig, der nächste Schritt offen mit genau
// den Feldern, die dafür gebraucht werden. Alles Weitere ist eingeklappt.

struct MaskeKopf: View {
    @Bindable var auftrag: Auftrag
    var mailKunde: () -> Void
    var mailTrucker: () -> Void
    var waehlen: (AuftragStatus) -> Void = { _ in }

    private var kw: Int { Zeitraeume.kalender.component(.weekOfYear, from: auftrag.abholdatum) }

    private var artIndex: Int {
        switch auftrag.transportart {
        case .lkw: return 1
        case .luft: return 2
        default: return 0
        }
    }

    private func setzeArt(_ neu: Int) {
        switch neu {
        case 1:
            auftrag.transportart = .lkw
        case 2:
            auftrag.transportart = .luft
        default:
            if auftrag.transportart == .lkw || auftrag.transportart == .luft {
                auftrag.transportart = .seeFCL
            }
        }
    }

    private var artGruppe: Binding<Int> {
        Binding<Int>(get: { artIndex }, set: { setzeArt($0) })
    }

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(auftrag.nummer)
                        .font(.title2.bold())
                        .monospacedDigit()
                        .fixedSize()
                        .textSelection(.enabled)
                    Text(auftrag.kunde?.name ?? "Kunde fehlt")
                        .font(.title3)
                        .foregroundStyle(auftrag.kunde == nil ? Color.orange : Color.primary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Menu {
                        Button("Auftragsbestätigung an Kunden …", action: mailKunde)
                        Button("Transportauftrag an Trucker …", action: mailTrucker)
                    } label: {
                        Label("Mail", systemImage: "envelope")
                    }
                    .fixedSize()
                    .help("Mail an Kunden oder Trucker vorbereiten")
                    StatusWahl(auftrag: auftrag)
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        eckdaten
                        Spacer(minLength: 8)
                        schalter
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        eckdaten
                        schalter
                    }
                }

                if auftrag.bcFehlt {
                    Button {
                        waehlen(.gebuchtReeder)
                    } label: {
                        Label("BC von der Reederei fehlt noch – hier eintragen", systemImage: "exclamationmark.triangle.fill")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.red, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                MeilensteinLeiste(auftrag: auftrag, waehlen: waehlen)
            }
            .padding(.vertical, 4)
        }
    }

    private var eckdaten: some View {
        Text("\(auftrag.route) · Verladung \(auftrag.abholdatum.deutsch) · KW \(kw)")
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    private var schalter: some View {
        HStack(spacing: 8) {
            Picker("Richtung", selection: $auftrag.richtung) {
                ForEach(Richtung.allCases) { r in
                    Text(r.rawValue).tag(r)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Picker("Transportart", selection: artGruppe) {
                Text("See").tag(0)
                Text("LKW").tag(1)
                Text("Luft").tag(2)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
    }
}

// MARK: - Fortschrittsleiste mit den Status

struct MeilensteinLeiste: View {
    let auftrag: Auftrag
    var waehlen: (AuftragStatus) -> Void = { _ in }

    private var stufen: [AuftragStatus] {
        let imAblauf = Set(auftrag.ablauf.compactMap(\.status))
        return Ablauf.statusReihenfolge.filter { $0 == .angelegt || imAblauf.contains($0) }
    }

    private var aktuellerIndex: Int {
        if auftrag.status == .archiviert { return Ablauf.statusReihenfolge.count }
        return Ablauf.statusReihenfolge.firstIndex(of: auftrag.status) ?? -1
    }

    var body: some View {
        let liste = stufen
        HStack(alignment: .top, spacing: 0) {
            ForEach(liste.indices, id: \.self) { i in
                punkt(nummer: i + 1, status: liste[i], vorher: i == 0 ? nil : liste[i - 1])
            }
        }
    }

    private func index(_ s: AuftragStatus) -> Int {
        Ablauf.statusReihenfolge.firstIndex(of: s) ?? 0
    }

    private func name(_ s: AuftragStatus) -> String {
        if s == .gebuchtReeder && auftrag.transportart == .luft { return "Gebucht Airline" }
        if s == .gebuchtTrucker && auftrag.transportart == .lkw { return "Trucker gebucht" }
        if s == .gebuchtTrucker && auftrag.richtung == .einfuhr { return "Nachlauf gebucht" }
        return s.rawValue
    }

    @ViewBuilder
    private func punkt(nummer: Int, status: AuftragStatus, vorher: AuftragStatus?) -> some View {
        let fertig = index(status) <= aktuellerIndex
        let naechste = !fertig && (vorher.map { index($0) <= aktuellerIndex } ?? true)
        let farbe: Color = fertig ? .green : (naechste ? .accentColor : .secondary)
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(fertig ? Color.green : Color.clear)
                Circle()
                    .strokeBorder(fertig ? Color.green : (naechste ? Color.accentColor : Color.secondary.opacity(0.4)),
                                  lineWidth: naechste ? 2 : 1)
                if fertig {
                    Image(systemName: "checkmark")
                        .font(.caption.bold())
                        .foregroundStyle(Color.white)
                } else {
                    Text("\(nummer)")
                        .font(.caption)
                        .foregroundStyle(farbe)
                }
            }
            .frame(width: 22, height: 22)
            Text(name(status))
                .font(.caption2)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .foregroundStyle(fertig ? Color.primary : farbe)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { waehlen(status) }
        .help("\(name(status)) – klicken, um zum Schritt zu springen")
    }
}

// MARK: - Ablauf: Schritte

struct AblaufSection: View {
    @Bindable var auftrag: Auftrag
    var rechnung: () -> Void
    var mailKunde: () -> Void
    var mailTrucker: () -> Void
    var sprungZiel: String? = nil
    var sprungZaehler: Int = 0

    @AppStorage(Team.aktuellSchluessel) private var ich = ""
    @AppStorage(Einstellung.mitarbeiter.rawValue) private var teamText = Einstellung.mitarbeiter.standard
    @State private var aufgeklappt: Set<String> = []

    private var team: [String] { Team.liste(teamText) }

    var body: some View {
        let naechster = auftrag.naechsterSchritt
        Section {
            ForEach(auftrag.ablauf) { v in
                Group {
                    if v.id == naechster?.id {
                        naechsteKarte(v)
                    } else {
                        SchrittKompakt(auftrag: auftrag, vorlage: v, team: team,
                                       offen: Binding(
                                           get: { aufgeklappt.contains(v.id) },
                                           set: { aufklappen(v.id, $0) }),
                                       rechnung: rechnung, mailKunde: mailKunde, mailTrucker: mailTrucker)
                    }
                }
                .id("schritt-\(v.id)")
                .background(sprungZiel == v.id ? Color.accentColor.opacity(0.08) : Color.clear)
            }
            if naechster == nil {
                Label("Alle Schritte erledigt", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
            }
        } header: {
            HStack {
                Text("Ablauf")
                Spacer()
                Text("\(auftrag.erledigteSchritte) von \(auftrag.ablauf.count) erledigt")
                    .foregroundStyle(.secondary)
            }
        }
        .onChange(of: sprungZaehler) {
            if let ziel = sprungZiel { aufklappen(ziel, true) }
        }
    }

    private func aufklappen(_ id: String, _ offen: Bool) {
        if offen {
            aufgeklappt.insert(id)
        } else {
            aufgeklappt.remove(id)
        }
    }

    private func naechsteKarte(_ v: SchrittVorlage) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: v.symbol)
                    .foregroundStyle(Color.accentColor)
                Text("Als Nächstes: \(v.titel)")
                    .font(.headline)
                Spacer()
            }
            SchrittFelder(auftrag: auftrag, vorlage: v, rechnung: rechnung,
                          mailKunde: mailKunde, mailTrucker: mailTrucker)
            HStack {
                Picker("Erledigt von", selection: $ich) {
                    Text("– wer bist du? –").tag("")
                    ForEach(team, id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
                .fixedSize()
                Spacer()
                Button {
                    auftrag.setzeSchritt(v.id, erledigt: true, von: ich)
                } label: {
                    Label("Erledigt", systemImage: "checkmark")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: .command)
                .help("Schritt abhaken (⌘↩)")
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor.opacity(0.5), lineWidth: 1.5))
        .padding(.vertical, 4)
    }
}

/// Ein erledigter oder späterer Schritt: eine Zeile, aufklappbar
struct SchrittKompakt: View {
    let auftrag: Auftrag
    let vorlage: SchrittVorlage
    let team: [String]
    @Binding var offen: Bool
    var rechnung: () -> Void
    var mailKunde: () -> Void
    var mailTrucker: () -> Void

    var body: some View {
        let eintrag = auftrag.schritt(vorlage.id)
        let erledigt = eintrag?.erledigtAm != nil
        let info = auftrag.zusammenfassung(vorlage.id)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    auftrag.setzeSchritt(vorlage.id, erledigt: !erledigt)
                } label: {
                    Image(systemName: erledigt ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(erledigt ? Color.green : Color.secondary)
                }
                .buttonStyle(.borderless)
                .help(erledigt ? "Als offen markieren" : "Als erledigt markieren")
                Text(vorlage.titel)
                    .foregroundStyle(erledigt ? Color.primary : Color.secondary)
                    .lineLimit(1)
                if !info.isEmpty {
                    Text(info)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 6)
                if let eintrag, let am = eintrag.erledigtAm {
                    Text("\(eintrag.anzeigeName) · \(am.kurz)")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .fixedSize()
                }
                Image(systemName: offen ? "chevron.up" : "chevron.down")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
            .onTapGesture { offen.toggle() }

            if offen {
                SchrittFelder(auftrag: auftrag, vorlage: vorlage, rechnung: rechnung,
                              mailKunde: mailKunde, mailTrucker: mailTrucker)
                    .padding(.leading, 30)
                if erledigt {
                    Picker("Erledigt von", selection: Binding(
                        get: { auftrag.schritt(vorlage.id)?.erledigtVon ?? "" },
                        set: { auftrag.setzeMitarbeiter(vorlage.id, $0) }
                    )) {
                        Text("–").tag("")
                        if let von = eintrag?.erledigtVon, !von.isEmpty, !team.contains(von) {
                            Text(eintrag?.anzeigeName ?? von).tag(von)
                        }
                        ForEach(team, id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }
                    .fixedSize()
                    .padding(.leading, 30)
                }
            }
        }
    }
}

// MARK: - Felder je Schritt

struct SchrittFelder: View {
    @Environment(\.modelContext) private var context
    @Bindable var auftrag: Auftrag
    let vorlage: SchrittVorlage
    var rechnung: () -> Void
    var mailKunde: () -> Void
    var mailTrucker: () -> Void

    @Query(sort: \Partner.name) private var partner: [Partner]
    @State private var neuerTrucker = false

    private var truckerListe: [Partner] { partner.filter { $0.rolle == .trucker } }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 12) { felder }
            VStack(alignment: .leading, spacing: 10) { felder }
        }
        .sheet(isPresented: $neuerTrucker) {
            NeuerTruckerSheet { t in
                context.insert(t)
                auftrag.trucker = t
                try? context.save()
            }
        }
    }

    @ViewBuilder
    private var felder: some View {
        switch vorlage.id {
        case "auftrag":
            feld("1. Kunde (Nummer oder Liste)") { KundenWahl(auswahl: $auftrag.kunde) }
            feld("2. Ladedatum") { datum($auftrag.abholdatum) }
            feld("3. Ladestelle") {
                AdressWahl(rolle: .ladestelle, auswahl: $auftrag.ladestelle, zusatz: auftrag.kunde)
            }
            feld("Auftragsnummer des Kunden") { text("optional", $auftrag.kundenReferenz) }
        case "reederei", "airline":
            feld(vorlage.id == "airline" ? "Airline" : "Reederei") {
                AdressWahl(rolle: .frachtfuehrer, auswahl: $auftrag.frachtfuehrer, weitereRollen: [.agent, .sonstige])
            }
            if vorlage.id == "reederei" {
                feld("Schiff") { SchiffWahl(name: $auftrag.schiff, reederei: auftrag.frachtfuehrer) }
                feld("Reise") { text("Voyage", $auftrag.reise) }
            }
            feld("Booking-Nummer (BC)") { text("z. B. 6401234567", $auftrag.bookingNummer) }
        case "bcKunde":
            feld("Mail an den Kunden") {
                Button(action: mailKunde) {
                    Label("Auftragsbestätigung schreiben …", systemImage: "envelope")
                }
            }
        case "trucker":
            if auftrag.transportart != .lkw {
                feld("Per") {
                    Picker("Per", selection: $auftrag.vorlaufZug) {
                        Label("Truck", systemImage: "truck.box").tag(false)
                        Label("Zug", systemImage: "tram").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
            }
            feld(auftrag.vorlaufZug && auftrag.transportart != .lkw ? "Bahn / Operateur" : "Trucker") {
                HStack(spacing: 6) {
                    Picker("Trucker", selection: $auftrag.trucker) {
                        Text("– bitte wählen –").tag(nil as Partner?)
                        ForEach(truckerListe) { t in
                            Text(t.ort.isEmpty ? t.name : "\(t.name) · \(t.ort)").tag(t as Partner?)
                        }
                    }
                    .labelsHidden()
                    Button {
                        neuerTrucker = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .help("Neuen Trucker anlegen")
                }
            }
            feld("Ladetermin") { datum($auftrag.abholdatum) }
            if auftrag.transportart == .seeFCL || auftrag.transportart == .kombiniert {
                feld("Leerdepot (Container abholen)") {
                    AdressWahl(rolle: .leerdepot, auswahl: $auftrag.leerdepot)
                }
                feld("Abgabeterminal") {
                    AdressWahl(rolle: .terminal, auswahl: $auftrag.abgabeTerminal)
                }
            }
            feld("Auftrag an Trucker") {
                Button(action: mailTrucker) {
                    Label("Mail schreiben …", systemImage: "envelope")
                }
            }
        case "verschifft":
            feld("Schiff") { SchiffWahl(name: $auftrag.schiff, reederei: auftrag.frachtfuehrer) }
            feld("Reise") { text("Voyage", $auftrag.reise) }
            feld("Notiz") { notiz("Abfahrt / ETD") }
        case "verladung":
            feld("Container-Nummer") { text("z. B. CSNU1234567", $auftrag.containerNummer) }
        case "abgeholt":
            feld("Abgeholt am") { datum($auftrag.abholdatum) }
        case "zoll":
            feld(auftrag.richtung == .einfuhr ? "Zoll-Nr." : "MRN / Z-Nummer") { text("Nummer", $auftrag.zNummer) }
        case "bl":
            feld("B/L-Nummer") { text("Nummer", $auftrag.blNummer) }
            feld("Art / Notiz") { notiz("Original / Seaway / Telex") }
        case "awb":
            feld("AWB-Nummer") { text("Nummer", $auftrag.blNummer) }
        case "zugestellt":
            feld("Zugestellt am") { datum($auftrag.zustelldatum) }
        case "rechnung":
            feld(auftrag.summeVerkauf == 0 ? "Erst Verkaufspreise unter „Packstücke & Kosten“ eintragen" : "Verkauf \(auftrag.summeVerkauf.euro)") {
                Button(action: rechnung) {
                    Label("Rechnung erstellen", systemImage: "eurosign.circle")
                }
                .disabled(auftrag.summeVerkauf == 0 || auftrag.kunde == nil)
            }
        default:
            feld("Notiz") { notiz(vorlage.hinweis) }
        }
    }

    private func feld<Inhalt: View>(_ titel: String, @ViewBuilder _ inhalt: () -> Inhalt) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titel)
                .font(.caption)
                .foregroundStyle(.secondary)
            inhalt()
        }
        .frame(minWidth: 140, maxWidth: .infinity, alignment: .leading)
    }

    private func text(_ platzhalter: String, _ wert: Binding<String>) -> some View {
        TextField(platzhalter, text: wert)
            .textFieldStyle(.roundedBorder)
            .labelsHidden()
            .onSubmit { auftrag.automatischeSchritte() }
    }

    private func datum(_ wert: Binding<Date>) -> some View {
        DatePicker("Datum", selection: wert, displayedComponents: .date)
            .datePickerStyle(.field)
            .labelsHidden()
            .fixedSize()
    }

    private func notiz(_ platzhalter: String) -> some View {
        TextField(platzhalter, text: Binding(
            get: { auftrag.schritt(vorlage.id)?.notiz ?? "" },
            set: { auftrag.setzeNotiz(vorlage.id, $0) }
        ))
        .textFieldStyle(.roundedBorder)
        .labelsHidden()
    }
}

/// Zeile zum Auf- und Zuklappen der weiteren Angaben
struct Aufklapper: View {
    let titel: String
    let symbol: String
    @Binding var offen: Bool

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) { offen.toggle() }
        } label: {
            HStack {
                Label(titel, systemImage: symbol)
                Spacer()
                Image(systemName: offen ? "chevron.up" : "chevron.down")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Mails an Kunden und Trucker

enum AuftragsMail {
    /// Öffnet in Apple Mail eine fertige Mail – sie wird erst verschickt, wenn man auf Senden klickt
    static func oeffnen(an empfaenger: String, betreff: String, text: String) {
        let liste = empfaenger.split(whereSeparator: { $0 == "," || $0 == ";" || $0 == " " })
            .map(String.init)
            .filter { !$0.isEmpty }
        if let dienst = NSSharingService(named: .composeEmail) {
            dienst.recipients = liste
            dienst.subject = betreff
            if dienst.canPerform(withItems: [text]) {
                dienst.perform(withItems: [text])
                return
            }
        }
        var teile = URLComponents()
        teile.scheme = "mailto"
        teile.path = liste.joined(separator: ",")
        teile.queryItems = [URLQueryItem(name: "subject", value: betreff), URLQueryItem(name: "body", value: text)]
        if let url = teile.url { NSWorkspace.shared.open(url) }
    }

    private static func zeilen(_ paare: [(String, String)]) -> String {
        paare.filter { !$0.1.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .map { "\($0.0): \($0.1)" }
            .joined(separator: "\n")
    }

    private static func adresse(_ p: Partner?, einzeilig: Bool = false) -> String {
        guard let p else { return "" }
        let zeilen = [p.name, p.strasse, p.plzOrt, p.land == "Deutschland" ? "" : p.land,
                      p.ansprechpartner.isEmpty ? "" : "Ansprechpartner: \(p.ansprechpartner)",
                      p.telefon.isEmpty ? "" : "Tel. \(p.telefon)"]
            .filter { !$0.isEmpty }
        return zeilen.joined(separator: einzeilig ? ", " : "\n    ")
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
        return ["Mit freundlichen Grüßen", "", name, firma.name, firma.absenderzeile,
                firma.telefon.isEmpty ? "" : "Tel. \(firma.telefon)", firma.email]
            .enumerated()
            .filter { $0.offset == 1 || !$0.element.isEmpty }
            .map { $0.element }
            .joined(separator: "\n")
    }

    static func kunde(_ a: Auftrag) {
        let firma = Firma.aktuell
        let ref = a.kundenReferenz.isEmpty ? "" : " / Ihre Ref. \(a.kundenReferenz)"
        let paare: [(String, String)] = [
            ("Unsere Auftragsnummer", a.nummer),
            ("Ihre Referenz", a.kundenReferenz),
            ("Transport", "\(a.transportart.rawValue) (\(a.richtung.rawValue))"),
            ("Route", a.route),
            ("Verladung / Abholung", a.abholdatum.deutsch),
            ("Ladestelle", adresse(a.ladestelle, einzeilig: true)),
            ("Incoterm", a.incoterm),
            (a.transportart == .luft ? "Airline" : "Reederei", a.frachtfuehrer?.name ?? ""),
            ("Booking-Nr.", a.bookingNummer),
            ("Schiff", a.schiff.isEmpty ? "" : (a.reise.isEmpty ? a.schiff : "\(a.schiff) / \(a.reise)")),
            ("Container", a.containerNummer)
        ]
        let daten = zeilen(paare + ware(a))
        let text = """
        Sehr geehrte Damen und Herren,

        vielen Dank für Ihren Auftrag. Hiermit bestätigen wir Ihnen folgende Sendung:

        \(daten)

        Bei Fragen oder Änderungen melden Sie sich bitte jederzeit.

        \(gruss(firma))
        """
        oeffnen(an: a.kunde?.email ?? "", betreff: "Auftragsbestätigung \(a.nummer)\(ref)", text: text)
        // Abhaken: Bestätigung an den Kunden ist raus
        if a.ablauf.contains(where: { $0.id == "bcKunde" }), !a.istErledigt("bcKunde") {
            a.setzeSchritt("bcKunde", erledigt: true)
        }
    }

    static func trucker(_ a: Auftrag) {
        let firma = Firma.aktuell
        let lauf = a.vorlaufZug && a.transportart != .lkw ? "Bahntransport" : "Transport"
        let paare: [(String, String)] = [
            ("Auftragsnummer (bitte angeben)", a.nummer),
            ("Ladetermin", a.abholdatum.deutsch),
            ("Ladestelle", a.ladestelle == nil ? a.absender : adresse(a.ladestelle)),
            ("Leercontainer abholen", adresse(a.leerdepot)),
            ("Voll abgeben bei", adresse(a.abgabeTerminal)),
            ("Abholort", a.abholort),
            ("Entladestelle", a.empfaenger),
            ("Ziel", a.zielort),
            ("Zustellung bis", a.transportart == .lkw ? a.zustelldatum.deutsch : ""),
            (a.transportart == .luft ? "Airline" : "Reederei", a.frachtfuehrer?.name ?? ""),
            ("Booking-Nr.", a.bookingNummer),
            ("Schiff", a.schiff.isEmpty ? "" : (a.reise.isEmpty ? a.schiff : "\(a.schiff) / \(a.reise)")),
            ("Container", a.containerNummer),
            ("Zoll", a.zNummer)
        ]
        let daten = zeilen(paare + ware(a))
        let text = """
        Hallo,

        hiermit beauftragen wir Sie mit folgendem \(lauf):

        \(daten)

        Bitte bestätigen Sie den Auftrag kurz per Mail. Die Auftragsnummer bitte auf allen Papieren und der Rechnung angeben.

        \(gruss(firma))
        """
        oeffnen(an: a.trucker?.email ?? "",
                betreff: "Transportauftrag \(a.nummer) · Ladetermin \(a.abholdatum.deutsch)", text: text)
    }
}
