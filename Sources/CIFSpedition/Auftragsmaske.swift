import SwiftUI
import SwiftData
import AppKit

// MARK: - Neue Auftragsmaske
//
// Oben: Nummer, Kunde, Status, Export/Import, See/LKW/Luft und die Fortschrittsleiste.
// Darunter der Ablauf: erledigte Schritte einzeilig, der nächste Schritt offen mit genau
// den Feldern, die dafür gebraucht werden. Alles Weitere ist eingeklappt.

/// Schmale Kopfzeile im eigenen Fenster – bleibt beim Scrollen stehen:
/// Nummer, Kunde, Status, was fehlt und der nächste Schritt auf einen Blick
struct FensterKopf: View {
    let auftrag: Auftrag
    var waehlen: (AuftragStatus) -> Void = { _ in }

    var body: some View {
        HStack(spacing: 12) {
            Text(auftrag.nummer)
                .font(.headline)
                .monospacedDigit()
                .textSelection(.enabled)
            Text(auftrag.kunde?.name ?? "Kunde fehlt")
                .foregroundStyle(auftrag.kunde == nil ? Color.red : Color.primary)
                .lineLimit(1)
            StatusBadge(text: auftrag.statusText, farbe: auftrag.status.farbe)
            Spacer(minLength: 8)
            if auftrag.bcFehlt {
                Button { waehlen(.gebuchtReeder) } label: {
                    Label("BC fehlt", systemImage: "exclamationmark.triangle.fill")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.red)
                .help("Die Buchungsnummer der Reederei fehlt noch – klicken, um sie einzutragen")
            }
            if auftrag.status == .storniert {
                Label("Storniert: \(auftrag.stornoGrund.isEmpty ? "ohne Anmerkung" : auftrag.stornoGrund)",
                      systemImage: "xmark.circle.fill")
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            } else if let n = auftrag.naechsterSchritt {
                Label("Als Nächstes: \(n.titel)", systemImage: n.symbol)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Label("Alle Schritte erledigt", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
        .background(auftrag.status == .abgerechnet ? Color.green.opacity(0.15) : Color.clear)
        .overlay(alignment: .bottom) { Divider() }
    }
}

struct MaskeKopf: View {
    @Bindable var auftrag: Auftrag
    var mailKunde: () -> Void
    var mailTrucker: () -> Void
    var waehlen: (AuftragStatus) -> Void = { _ in }

    private var kw: Int { Zeitraeume.kalender.component(.weekOfYear, from: auftrag.abholdatum) }

    private var artIndex: Int {
        switch auftrag.transportart {
        case .seeLCL: return 1
        case .lkw: return 2
        case .luft: return 3
        default: return 0
        }
    }

    private func setzeArt(_ neu: Int) {
        switch neu {
        case 1: auftrag.transportart = .seeLCL
        case 2: auftrag.transportart = .lkw
        case 3: auftrag.transportart = .luft
        default: auftrag.transportart = .seeFCL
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
                        .font(.title2.weight(.semibold))
                        .monospacedDigit()
                        .fixedSize()
                        .textSelection(.enabled)
                    Text(auftrag.kunde?.name ?? "Kunde fehlt")
                        .font(.title3)
                        .foregroundStyle(auftrag.kunde == nil ? Color.red : Color.primary)
                        .lineLimit(1)
                    if !auftrag.reedereiKurz.isEmpty {
                        Text(auftrag.reedereiKurz)
                            .font(.title3)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Menu {
                        Button("Auftragsbestätigung an Kunden …", action: mailKunde)
                        if auftrag.halblauf && auftrag.transportart != .lkw {
                            Button("Transportauftrag Hinlauf …") { AuftragsMail.trucker(auftrag, lauf: .hin) }
                            Button("Transportauftrag Rücklauf …") { AuftragsMail.trucker(auftrag, lauf: .rueck) }
                        } else {
                            Button("Transportauftrag an Trucker …") { AuftragsMail.trucker(auftrag, lauf: .rund) }
                        }
                    } label: {
                        Label("Mail", systemImage: "envelope")
                    }
                    .fixedSize()
                    .help("Mail an Kunden oder Trucker vorbereiten")
                    // Status ergibt sich aus den Schritten – hier nur Anzeige, Stornieren usw. im Menü
                    StatusBadge(text: auftrag.statusText, farbe: auftrag.status.farbe)
                    Menu {
                        StatusMenue(auftrag: auftrag)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Stornieren, archivieren, Ordner öffnen …")
                }

                eckdaten
                schalter
                if !auftrag.mailUebersicht.isEmpty {
                    Label("Gesendet: \(auftrag.mailUebersicht)", systemImage: "envelope.badge")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                SchnellNummern(auftrag: auftrag, mitTyp: true)

                if auftrag.bcFehlt {
                    Button {
                        waehlen(.gebuchtReeder)
                    } label: {
                        Label("Buchungsnummer (BC) der Reederei fehlt noch – hier eintragen", systemImage: "exclamationmark.triangle.fill")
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
        Text("\(auftrag.kurzzeile) · KW \(kw)")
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
                Text("See FCL").tag(0)
                Text("See LCL").tag(1)
                Text("LKW").tag(2)
                Text("Luft").tag(3)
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

    /// Dieselben Worte wie im Ablauf darunter
    private func name(_ s: AuftragStatus) -> String {
        auftrag.statusName(s)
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
            UnterpunkteListe(auftrag: auftrag, vorlage: v, ich: ich)
            HStack(spacing: 8) {
                MitarbeiterMenue(vorsatz: "als ")
                    .foregroundStyle(.secondary)
                    .help("Der Schritt wird mit diesem Namen abgehakt – klicken zum Ändern")
                Spacer(minLength: 8)
                Button {
                    auftrag.ueberspringen(v.id, von: ich)
                } label: {
                    Label("Überspringen", systemImage: "forward")
                }
                .help("Schritt wird bei diesem Auftrag nicht gebraucht")
                Button {
                    auftrag.setzeSchritt(v.id, erledigt: true, von: ich)
                } label: {
                    Label("Erledigt", systemImage: "checkmark")
                }
                .buttonStyle(.borderedProminent)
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
        let uebersprungen = eintrag?.uebersprungen == true
        let info = uebersprungen ? "übersprungen" : auftrag.zusammenfassung(vorlage.id)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    auftrag.setzeSchritt(vorlage.id, erledigt: !erledigt)
                } label: {
                    Image(systemName: uebersprungen ? "forward.circle" : (erledigt ? "checkmark.circle.fill" : "circle"))
                        .font(.title3)
                        .foregroundStyle(uebersprungen ? Color.secondary : (erledigt ? Color.green : Color.secondary))
                }
                .buttonStyle(.borderless)
                .help(erledigt ? "Als offen markieren" : "Als erledigt markieren")
                Text(vorlage.titel)
                    .strikethrough(uebersprungen)
                    .foregroundStyle(erledigt && !uebersprungen ? Color.primary : Color.secondary)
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
                UnterpunkteListe(auftrag: auftrag, vorlage: vorlage, ich: Team.aktuell)
                    .padding(.leading, 30)
                if erledigt {
                    HStack(spacing: 8) {
                    Text("Erledigt von").foregroundStyle(.secondary)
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
                    .labelsHidden()
                    .fixedSize()
                    }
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
    @AppStorage("maskeKostenOffen") private var kostenOffen = false

    private var truckerListe: [Partner] { partner.filter { $0.rolle == .trucker } }

    var body: some View {
        Group {
            // Buchung und Vorlauf ordnen ihre Felder selbst an
            if vorlage.id == "reederei" || vorlage.id == "trucker" {
                felder
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 12, alignment: .topLeading)],
                          alignment: .leading, spacing: 10) {
                    felder
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
        case "reederei":
            BuchungFelder(auftrag: auftrag)
        case "airline":
            feld("Airline") {
                AdressWahl(rolle: .frachtfuehrer, auswahl: $auftrag.frachtfuehrer, weitereRollen: [.agent, .sonstige])
            }
            feld("Buchungsnummer der Airline") { text("Nummer", $auftrag.bookingNummer) }
        case "bcKunde":
            feld("Mail an den Kunden") {
                Button(action: mailKunde) {
                    Label("Auftragsbestätigung schreiben …", systemImage: "envelope")
                }
            }
        case "trucker":
            VorlaufFelder(auftrag: auftrag)
        case "verschifft":
            feld("Schiff") { SchiffWahl(name: $auftrag.schiff, reederei: auftrag.frachtfuehrer) }
            feld("Reise") { text("Voyage", $auftrag.reise) }
            feld("ETD") { OptionalDatum(datum: $auftrag.etd) }
        case "verladung":
            feld("Container-Nummer") {
                Text("Oben im Kopf eintragen – mit gültiger Nummer wird der Schritt automatisch abgehakt.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        case "abgeholt":
            feld("Abgeholt am") { datum($auftrag.abholdatum) }
        case "zoll":
            feld(auftrag.richtung == .einfuhr ? "Zoll-Nummer" : "Zoll-Nummer (MRN / Z-Nummer)") { text("Nummer", $auftrag.zNummer) }
        case "bl":
            feld("B/L-Nummer") { text("Nummer", $auftrag.blNummer) }
            feld("Art / Notiz") { notiz("Original / Seaway / Telex") }
        case "awb":
            feld("AWB-Nummer") { text("Nummer", $auftrag.blNummer) }
        case "zugestellt":
            feld("Zugestellt am") { datum($auftrag.zustelldatum) }
        case "rechnung":
            if auftrag.summeVerkauf == 0 {
                feld("Für die Rechnung fehlen noch die Verkaufspreise") {
                    Button {
                        kostenOffen = true
                    } label: {
                        Label("Preise eintragen", systemImage: "eurosign.circle")
                    }
                    .help("Öffnet weiter unten „Ware, Kosten & Notizen“ mit der Kalkulation")
                }
            } else {
                feld("Verkauf \(auftrag.summeVerkauf.euro)") {
                    Button(action: rechnung) {
                        Label("Rechnung erstellen", systemImage: "eurosign.circle")
                    }
                    .disabled(auftrag.kunde == nil)
                    .help(auftrag.kunde == nil ? "Erst einen Kunden wählen" : "Rechnung aus der Kalkulation erstellen")
                }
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

// MARK: - Unterpunkte eines Schritts (kleine Häkchen in der Karte)

struct UnterpunkteListe: View {
    let auftrag: Auftrag
    let vorlage: SchrittVorlage
    let ich: String

    var body: some View {
        if !vorlage.unterpunkte.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(vorlage.unterpunkte) { u in
                    Toggle(isOn: Binding(
                        get: { auftrag.istErledigt(u.id) },
                        set: { auftrag.setzeSchritt(u.id, erledigt: $0, von: ich) }
                    )) {
                        HStack(spacing: 6) {
                            Text(u.titel)
                            if let e = auftrag.schritt(u.id), let am = e.erledigtAm {
                                Text("\(e.anzeigeName) · \(am.kurz)")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .toggleStyle(.checkbox)
                }
            }
        }
    }
}

// MARK: - Container-Nummern, die in mehreren Aufträgen stehen (wird von der Liste gesetzt)

private struct DoppelteNummernKey: EnvironmentKey {
    static let defaultValue: Set<String> = []
}

extension EnvironmentValues {
    var doppelteNummern: Set<String> {
        get { self[DoppelteNummernKey.self] }
        set { self[DoppelteNummernKey.self] = newValue }
    }
}

// MARK: - BC, Container-Nummer und Containertyp schnell eintragen (Liste und Kopf)

/// Nummer eintippen → der passende Schritt wird nach kurzer Pause automatisch abgehakt
struct SchnellNummern: View {
    @Bindable var auftrag: Auftrag
    /// kompakt = ohne Beschriftung (in der Zeilenansicht mit Spaltenkopf)
    var kompakt = false
    /// Containertyp nur im Auftrag selbst wählbar, nicht in der Liste
    var mitTyp = false
    @Environment(\.doppelteNummern) private var doppelte
    @State private var ersterLauf = true

    private var mitContainer: Bool { auftrag.transportart == .seeFCL || auftrag.transportart == .kombiniert }

    private var doppelt: Bool {
        let k = ContainerNummer.bereinigt(auftrag.containerNummer)
        return !k.isEmpty && doppelte.contains(k)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            if auftrag.transportart != .lkw {
                feld("BC", $auftrag.bookingNummer, rot: auftrag.bcFehlt)
                    .help("BC = Buchungsnummer (Booking Confirmation) der Reederei bzw. Airline")
            }
            if mitContainer {
                feld("Container", $auftrag.containerNummer, rot: false)
                    .help("Container-Nummer, z. B. MSCU1234567 – mit gültiger Nummer wird „Container geladen“ abgehakt")
                ContainerPruefung(nummer: auftrag.containerNummer)
                if !auftrag.containerNummer.isEmpty {
                    let gesendet = auftrag.letzteMail(AuftragsMail.containerArt)
                    Button {
                        uebernehmen()
                        AuftragsMail.containerAnKunde(auftrag)
                    } label: {
                        Image(systemName: gesendet == nil ? "envelope" : "envelope.fill")
                            .foregroundStyle(gesendet == nil ? Color.accentColor : Color.green)
                    }
                    .buttonStyle(.borderless)
                    .help(gesendet.map { "Container-Nummer am \($0.am.deutsch) an den Kunden geschickt – klicken zum erneuten Senden" }
                          ?? "Container-Nummer per Mail an den Kunden schicken")
                }
                if doppelt {
                    Image(systemName: "exclamationmark.2")
                        .foregroundStyle(.orange)
                        .help("Diese Container-Nummer steht noch in einem anderen Auftrag")
                }
                if mitTyp {
                    ContainertypMenue(auftrag: auftrag)
                }
            }
        }
        .task(id: auftrag.bookingNummer + "|" + auftrag.containerNummer) {
            // beim ersten Anzeigen nichts tun, nur wenn wirklich etwas eingetippt wurde
            if ersterLauf {
                ersterLauf = false
                return
            }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { uebernehmen() }
        }
    }

    private func uebernehmen() {
        // Container-Nummer einheitlich: Großbuchstaben, ohne Leerzeichen
        let sauber = ContainerNummer.bereinigt(auftrag.containerNummer)
        if sauber != auftrag.containerNummer { auftrag.containerNummer = sauber }
        auftrag.automatischeSchritte()
    }

    private func feld(_ titel: String, _ wert: Binding<String>, rot: Bool) -> some View {
        HStack(alignment: .center, spacing: 4) {
            if !kompakt {
                Text(titel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(rot ? Color.red : Color.secondary)
            }
            // ohne eigene Beschriftung und linksbündig – sonst rückt das Formular das Feld nach unten und rechts
            TextField(titel, text: wert, prompt: kompakt ? Text(titel) : nil)
                .labelsHidden()
                .multilineTextAlignment(.leading)
                .textFieldStyle(.roundedBorder)
                .font(.callout.monospaced())
                .frame(minWidth: 100, maxWidth: 150)
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(rot ? Color.red : Color.clear, lineWidth: 1.5))
                .onSubmit(uebernehmen)
        }
    }
}

/// Containertyp und Anzahl als kleines Menü, z. B. „2×40HQ“
struct ContainertypMenue: View {
    @Bindable var auftrag: Auftrag

    private var beschriftung: String {
        let k = auftrag.containertyp.isEmpty
            ? "Typ"
            : (Auftrag.klammerKuerzel(auftrag.containertyp) ?? auftrag.containertyp)
        return auftrag.containerAnzahl > 1 ? "\(auftrag.containerAnzahl)×\(k)" : k
    }

    var body: some View {
        Menu {
            Picker("Containertyp", selection: $auftrag.containertyp) {
                Text("– kein Typ –").tag("")
                ForEach(Containertypen.alle, id: \.self) { t in
                    Text(t).tag(t)
                }
            }
            .pickerStyle(.inline)
            Picker("Anzahl", selection: $auftrag.containerAnzahl) {
                ForEach(1...10, id: \.self) { n in
                    Text("\(n) Container").tag(n)
                }
            }
            .pickerStyle(.menu)
        } label: {
            Text(beschriftung)
                .font(.callout.monospaced())
                .foregroundStyle(auftrag.containertyp.isEmpty ? Color.secondary : Color.primary)
        }
        .fixedSize()
        .help("Containertyp und Anzahl")
    }
}
