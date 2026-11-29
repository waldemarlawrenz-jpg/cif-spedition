import SwiftUI
import SwiftData

// MARK: - Heute: was ist als Nächstes zu tun?
//
// Die Startseite. Alle offenen Aufträge, sortiert nach dem, was als Nächstes fehlt.
// Niemand muss den Ablauf auswendig kennen – die Liste sagt, was dran ist.
// Ein Klick öffnet den Auftrag rechts; Nummern lassen sich direkt in der Zeile eintragen.

extension SchrittVorlage {
    /// Der Schritt als Aufgabe formuliert (Überschrift auf der Seite „Heute“)
    var aufgabe: String {
        switch id {
        case "auftrag": "Auftrag vervollständigen"
        case "reederei": "Bei Reederei buchen – Buchungsnummer (BC) fehlt"
        case "airline": "Bei Airline buchen – Buchungsnummer fehlt"
        case "trucker": titel.replacingOccurrences(of: "gebucht", with: "buchen")
        case "verladung": "Container-Nummer eintragen"
        case "abgeholt": "Ware laden"
        case "zoll": "Zolldocs erledigen"
        case "bl": "BL versenden"
        case "awb": "AWB versenden"
        case "rechnung": "Abrechnen"
        default: titel
        }
    }
}

struct HeuteView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Auftrag.abholdatum) private var auftraege: [Auftrag]
    @Query private var rechnungen: [Rechnung]
    @Query private var partner: [Partner]
    @Binding var auswahl: PersistentIdentifier?

    /// Wie weit voraus: 7 oder 14 Tage, 0 = alle offenen Aufträge
    @AppStorage("heuteHorizont") private var horizont = 14
    @AppStorage("heuteZahlenOffen") private var zahlenOffen = false
    @AppStorage(Einstellung.ordnerBasis.rawValue) private var basis = Einstellung.ordnerBasis.standard
    /// Gruppen, die ganz aufgeklappt sind (sonst nur die ersten Aufträge)
    @State private var ganz: Set<String> = []
    @AppStorage(AuftragFenster.einstellung) private var imFenster = false
    @Environment(\.openWindow) private var openWindow

    private static let vorschau = 6
    private static let reihenfolge = ["auftrag", "reederei", "airline", "trucker", "verladung",
                                      "abgeholt", "zoll", "bl", "awb", "rechnung"]

    struct Gruppe: Identifiable {
        let id: String
        let titel: String
        let symbol: String
        let farbe: Color
        let auftraege: [Auftrag]
    }

    // MARK: Daten

    private var offene: [Auftrag] { auftraege.filter { $0.status.istOffen } }

    /// Offene Aufträge bis zum gewählten Horizont (Überfällige sind immer dabei)
    private var relevante: [Auftrag] {
        let alle = offene
        guard horizont > 0 else { return alle }
        let heute = Calendar.current.startOfDay(for: Date())
        guard let grenze = Calendar.current.date(byAdding: .day, value: horizont, to: heute) else { return alle }
        return alle.filter { $0.abholdatum < grenze }
    }

    private func gruppen(aus liste: [Auftrag]) -> [Gruppe] {
        var nachfassen: [Auftrag] = []
        var nachSchritt: [String: [Auftrag]] = [:]
        var vorlagen: [String: SchrittVorlage] = [:]
        for a in liste {
            if a.freigabeOffen {
                nachfassen.append(a)
                continue
            }
            guard let n = a.naechsterSchritt else { continue }
            if vorlagen[n.id] == nil { vorlagen[n.id] = n }
            nachSchritt[n.id, default: []].append(a)
        }
        var ergebnis: [Gruppe] = []
        if !nachfassen.isEmpty {
            ergebnis.append(Gruppe(id: "nachfassen", titel: "BL-Freigabe beim Kunden nachfassen",
                                   symbol: "clock.badge.exclamationmark", farbe: .orange, auftraege: nachfassen))
        }
        let bekannte = HeuteView.reihenfolge.filter { nachSchritt[$0] != nil }
        let weitere = nachSchritt.keys.filter { !HeuteView.reihenfolge.contains($0) }.sorted()
        for id in bekannte + weitere {
            guard let v = vorlagen[id], let l = nachSchritt[id] else { continue }
            // Rot = blockiert: ohne Buchungsnummer geht es nicht weiter
            let rot = id == "reederei" || id == "airline"
            ergebnis.append(Gruppe(id: id, titel: v.aufgabe, symbol: v.symbol,
                                   farbe: rot ? .red : .accentColor, auftraege: l))
        }
        return ergebnis
    }

    private var ladungenHeute: Int {
        auftraege.filter { $0.status != .storniert && Calendar.current.isDateInToday($0.abholdatum) }.count
    }

    // MARK: Ansicht

    var body: some View {
        let liste = gruppen(aus: relevante)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                kopf
                if basis.isEmpty { ordnerHinweis }
                if auftraege.isEmpty && partner.isEmpty {
                    leer
                } else if liste.isEmpty {
                    Label("Alles erledigt – im gewählten Zeitraum ist nichts offen.", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                        .padding(.vertical, 8)
                }
                ForEach(liste) { g in
                    gruppe(g)
                }
                zahlen
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Heute")
    }

    private var kopf: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Heute").font(.largeTitle.bold())
                Text(untertitel).foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Picker("Zeitraum", selection: $horizont) {
                Text("7 Tage").tag(7)
                Text("14 Tage").tag(14)
                Text("Alle").tag(0)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("Aufträge mit Ladedatum in den nächsten Tagen. Überfällige sind immer dabei.")
        }
    }

    private var untertitel: String {
        let tag = Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(deLocale))
        let n = ladungenHeute
        let ladungen = n == 0 ? "keine Verladung heute" : (n == 1 ? "1 Verladung heute" : "\(n) Verladungen heute")
        return "\(tag) · \(ladungen)"
    }

    private var ordnerHinweis: some View {
        HStack(spacing: 10) {
            Image(systemName: "icloud").foregroundStyle(Color.accentColor)
            Text("Der iCloud-Ordner für die Auftragsordner ist noch nicht gewählt.")
            Spacer(minLength: 8)
            Button("Ordner wählen …") {
                if let url = AuftragsOrdner.basisWaehlen() { basis = url.path }
            }
        }
        .padding(12)
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }

    private func gruppe(_ g: Gruppe) -> some View {
        let alle = ganz.contains(g.id) || g.auftraege.count <= HeuteView.vorschau + 1
        let sichtbar = alle ? g.auftraege : Array(g.auftraege.prefix(HeuteView.vorschau))
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: g.symbol).foregroundStyle(g.farbe)
                Text(g.titel).font(.title3.weight(.semibold))
                Text("\(g.auftraege.count)")
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
                    .padding(.horizontal, 8)
                    .padding(.vertical, 1)
                    .background(g.farbe.opacity(0.15), in: Capsule())
                    .foregroundStyle(g.farbe)
            }
            ForEach(sichtbar) { a in
                HeuteZeile(auftrag: a, gruppe: g.id, gewaehlt: auswahl == a.persistentModelID,
                           oeffnen: {
                               auswahl = a.persistentModelID
                               if imFenster { openWindow(id: AuftragFenster.kennung, value: a.persistentModelID) }
                           },
                           imFenster: { openWindow(id: AuftragFenster.kennung, value: a.persistentModelID) })
            }
            if !alle {
                Button("Alle \(g.auftraege.count) anzeigen") { ganz.insert(g.id) }
                    .buttonStyle(.link)
                    .padding(.leading, 10)
            }
        }
    }

    // MARK: Zahlen (für den Überblick, eingeklappt)

    private var zahlen: some View {
        let offeneRechnungen = rechnungen.filter { !$0.bezahlt && !$0.storniert }
        let ueberfaellig = rechnungen.filter(\.ueberfaellig).count
        let marge = auftraege
            .filter { $0.status != .storniert && Calendar.current.isDate($0.datum, equalTo: Date(), toGranularity: .month) }
            .reduce(0.0) { $0 + $1.marge }
        return DisclosureGroup(isExpanded: $zahlenOffen) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 14)], spacing: 14) {
                Kachel(titel: "Offene Aufträge", wert: "\(offene.count)", symbol: "shippingbox", farbe: .blue)
                Kachel(titel: "Offene Rechnungen",
                       wert: offeneRechnungen.reduce(0.0) { $0 + $1.brutto }.euro,
                       symbol: "eurosign.circle", farbe: .indigo)
                Kachel(titel: "Rechnungen überfällig", wert: "\(ueberfaellig)",
                       symbol: "exclamationmark.triangle", farbe: ueberfaellig == 0 ? .gray : .red)
                Kachel(titel: "Marge diesen Monat", wert: marge.euro,
                       symbol: "chart.line.uptrend.xyaxis", farbe: marge < 0 ? .red : .green)
            }
            .padding(.top, 8)
        } label: {
            Text("Zahlen").font(.title3.weight(.semibold))
        }
        .padding(.top, 6)
    }

    private var leer: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                Text("Noch keine Daten vorhanden.").bold()
                Text("Lege mit ⌘N den ersten Auftrag an oder lies die bestehenden Auftragsordner ein (Menü „Ablage › Bestehende Aufträge importieren“). Zum Ausprobieren kannst du auch Beispieldaten laden.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Neuer Auftrag …") {
                        NotificationCenter.default.post(name: .cifNeuerAuftrag, object: nil)
                    }
                    Button("Bestehende Aufträge importieren …") {
                        NotificationCenter.default.post(name: .cifImport, object: nil)
                    }
                    Button("Beispieldaten laden") { BeispielDaten.erzeugen(in: context) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(6)
        }
    }
}

/// Ein Auftrag in der Aufgabenliste
private struct HeuteZeile: View {
    let auftrag: Auftrag
    let gruppe: String
    let gewaehlt: Bool
    var oeffnen: () -> Void
    /// Doppelklick: in einem eigenen Fenster öffnen
    var imFenster: () -> Void

    /// Ladedatum vorbei, aber noch nicht gebucht
    private var ueberfaellig: Bool {
        ["auftrag", "reederei", "airline", "trucker"].contains(gruppe)
            && auftrag.abholdatum < Calendar.current.startOfDay(for: Date())
    }

    private var tag: String {
        if Calendar.current.isDateInToday(auftrag.abholdatum) { return "heute" }
        if Calendar.current.isDateInTomorrow(auftrag.abholdatum) { return "morgen" }
        return auftrag.abholdatum.formatted(.dateTime.day(.twoDigits).month(.twoDigits).locale(deLocale))
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(tag)
                .monospacedDigit()
                .foregroundStyle(ueberfaellig ? Color.red : Color.secondary)
                .frame(width: 58, alignment: .leading)
                .help(ueberfaellig ? "Ladedatum ist vorbei" : "Ladedatum")
            Text(auftrag.nummer).fontWeight(.semibold).monospacedDigit()
            Text(auftrag.kunde?.name ?? "Kein Kunde").lineLimit(1)
            Text(auftrag.kurzzeileOhneDatum)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            EntwurfSymbole(auftrag: auftrag)
            Spacer(minLength: 8)
            aktion
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(auftrag.status == .abgerechnet ? Color.green.opacity(0.2) : Color(nsColor: .controlBackgroundColor),
                    in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(gewaehlt ? Color.accentColor : Color.secondary.opacity(0.18), lineWidth: gewaehlt ? 2 : 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .onTapGesture(count: 2, perform: imFenster)
        .onTapGesture(perform: oeffnen)
        .contextMenu {
            Button("In eigenem Fenster öffnen", action: imFenster)
            Divider()
            StatusMenue(auftrag: auftrag)
        }
        .help("Klick: Auftrag öffnen · Doppelklick: in eigenem Fenster")
    }

    /// Was sich direkt in der Zeile erledigen lässt
    @ViewBuilder
    private var aktion: some View {
        switch gruppe {
        case "reederei", "airline", "verladung":
            SchnellNummern(auftrag: auftrag, kompakt: true)
        case "nachfassen":
            Button("Freigabe erhalten") { auftrag.setzeSchritt("blEntwurf", erledigt: true) }
                .help("Der Kunde hat den Entwurf freigegeben")
        case "bl", "awb", "abgeholt":
            Button("Erledigt") { auftrag.setzeSchritt(gruppe, erledigt: true) }
        default:
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }
}
