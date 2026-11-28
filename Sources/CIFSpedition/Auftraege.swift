import SwiftUI
import SwiftData
import AppKit

// MARK: - Liste

struct AuftragListe: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Auftrag.nummer, order: .reverse) private var auftraege: [Auftrag]
    @Binding var auswahl: PersistentIdentifier?

    @State private var suche = ""
    @State private var statusFilter: AuftragStatus?
    @AppStorage("auftragGruppierung") private var gruppierungRaw = Gruppierung.kw.rawValue
    @State private var stichtag = Date()
    @State private var kachel: Kachelfilter?
    @State private var scrollZiel: PersistentIdentifier?
    @State private var loeschKandidat: Auftrag?
    @State private var meldung: String?

    enum Kachelfilter { case bc, bl, trucker, rechnung }

    struct Gruppe: Identifiable {
        let id: String
        let titel: String
        let untertitel: String
        let auftraege: [Auftrag]
    }

    private var gruppierung: Gruppierung { Gruppierung(rawValue: gruppierungRaw) ?? .kw }
    private var kal: Calendar { Zeitraeume.kalender }

    // MARK: Daten

    /// Aufträge der gewählten Woche / des Monats (bei einer Suche: alle Treffer)
    private var imZeitraum: [Auftrag] {
        let intervall: DateInterval? = switch gruppierung {
        case .kw: kal.dateInterval(of: .weekOfYear, for: stichtag)
        case .monat: kal.dateInterval(of: .month, for: stichtag)
        case .keine: nil
        }
        return auftraege.filter { a in
            let passtZeit = !suche.isEmpty || intervall?.contains(a.abholdatum) ?? true
            return passtZeit
                && (statusFilter == nil || a.status == statusFilter)
                && (suche.isEmpty || [a.nummer, a.kunde?.name ?? "", a.abholort, a.zielort, a.kundenReferenz,
                                      a.blNummer, a.containerNummer, a.bookingNummer, a.zNummer, a.trucker?.name ?? ""]
                    .joined(separator: " ")
                    .localizedCaseInsensitiveContains(suche))
        }
    }

    private func passt(_ a: Auftrag, _ k: Kachelfilter?) -> Bool {
        guard let k else { return true }
        guard a.status.istOffen else { return false }
        switch k {
        case .bc: return a.bcFehlt
        case .bl: return a.naechsteKategorie == .bl
        case .rechnung: return a.naechsteKategorie == .rechnung
        case .trucker: return a.ablauf.contains { $0.id == "trucker" } && !a.istErledigt("trucker")
        }
    }

    private var gruppen: [Gruppe] {
        let liste = imZeitraum.filter { passt($0, kachel) }
        func anzahl(_ n: Int) -> String { n == 1 ? "1 Verladung" : "\(n) Verladungen" }
        switch gruppierung {
        case .kw:
            // Woche: nach Ladetag
            let nachTag = Dictionary(grouping: liste) { kal.startOfDay(for: $0.abholdatum) }
            return nachTag.keys.sorted().map { tag in
                let l = (nachTag[tag] ?? []).sorted { $0.nummer < $1.nummer }
                return Gruppe(id: tag.description,
                              titel: tag.formatted(.dateTime.weekday(.wide).day(.twoDigits).month(.twoDigits).locale(deLocale)),
                              untertitel: anzahl(l.count), auftraege: l)
            }
        case .monat:
            // Monat: nach Kalenderwoche
            return Zeitraeume.gruppieren(liste, nach: .kw).reversed().map { z in
                Gruppe(id: z.id, titel: z.titel, untertitel: anzahl(z.auftraege.count),
                       auftraege: z.auftraege.sorted { ($0.abholdatum, $0.nummer) < ($1.abholdatum, $1.nummer) })
            }
        case .keine:
            return Zeitraeume.gruppieren(liste, nach: .monat).map { z in
                Gruppe(id: z.id, titel: z.titel, untertitel: "\(z.auftraege.count) Aufträge", auftraege: z.auftraege)
            }
        }
    }

    private var periodenTitel: String {
        switch gruppierung {
        case .kw: Zeitraeume.zeitraum(fuer: stichtag, nach: .kw).titel
        case .monat: Zeitraeume.zeitraum(fuer: stichtag, nach: .monat).titel
        case .keine: "Alle Aufträge"
        }
    }

    private var istAktuell: Bool {
        switch gruppierung {
        case .kw: kal.isDate(stichtag, equalTo: Date(), toGranularity: .weekOfYear)
        case .monat: kal.isDate(stichtag, equalTo: Date(), toGranularity: .month)
        case .keine: true
        }
    }

    private func blaettern(_ schritt: Int) {
        let einheit: Calendar.Component = gruppierung == .kw ? .weekOfYear : .month
        stichtag = kal.date(byAdding: einheit, value: schritt, to: stichtag) ?? stichtag
    }

    // MARK: Ansicht

    var body: some View {
        ScrollViewReader { proxy in
        VStack(spacing: 0) {
            kopfzeile
            kennzahlen
            List(selection: $auswahl) {
                Section {
                } header: {
                    TabellenKopf()
                }
                ForEach(gruppen) { g in
                    Section {
                        ForEach(g.auftraege) { a in
                            AuftragTabellenZeile(auftrag: a)
                                .tag(a.persistentModelID)
                                .contextMenu {
                                    StatusMenue(auftrag: a)
                                    Divider()
                                    Button("Löschen …", role: .destructive) { loeschKandidat = a }
                                }
                        }
                    } header: {
                        HStack(spacing: 10) {
                            Text(g.titel).font(.callout.weight(.semibold)).foregroundStyle(.primary)
                            Text(g.untertitel).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
                if gruppen.isEmpty {
                    Text(suche.isEmpty ? "Keine Aufträge in diesem Zeitraum." : "Keine Treffer.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .onChange(of: gruppierungRaw) { stichtag = Date(); kachel = nil }
        .onChange(of: scrollZiel) {
            // neu angelegten Auftrag sichtbar machen
            if let id = scrollZiel {
                withAnimation { proxy.scrollTo(id, anchor: .center) }
                scrollZiel = nil
            }
        }
        .searchable(text: $suche, prompt: "Nummer, Kunde, Ort, Container, BC, Trucker …")
        .navigationTitle("Aufträge")
        .toolbar {
            ToolbarItem {
                Picker("Status", selection: $statusFilter) {
                    Text("Alle Status").tag(nil as AuftragStatus?)
                    Divider()
                    ForEach(AuftragStatus.allCases) { s in
                        Text(s.rawValue).tag(s as AuftragStatus?)
                    }
                }
                .pickerStyle(.menu)
            }
            ToolbarItem {
                Button(action: importieren) {
                    Label("Bestehende Aufträge importieren", systemImage: "square.and.arrow.down.on.square")
                }
                .help("Bestehende Auftragsordner einlesen")
            }
            ToolbarItem {
                Button(action: neuerAuftrag) {
                    Label("Neuer Auftrag", systemImage: "plus")
                }
                .keyboardShortcut("n", modifiers: .command)
            }
        }
        .confirmationDialog(
            "Auftrag \(loeschKandidat?.nummer ?? "") löschen?",
            isPresented: Binding(get: { loeschKandidat != nil }, set: { if !$0 { loeschKandidat = nil } }),
            presenting: loeschKandidat
        ) { a in
            Button("Löschen", role: .destructive) {
                if auswahl == a.persistentModelID { auswahl = nil }
                context.delete(a)
                try? context.save()
            }
        } message: { _ in
            Text("Packstücke und Kalkulation werden mitgelöscht. Rechnungen und der Auftragsordner bleiben erhalten.")
        }
        .alert("Hinweis", isPresented: Binding(get: { meldung != nil }, set: { if !$0 { meldung = nil } })) {
            Button("OK") { meldung = nil }
        } message: {
            Text(meldung ?? "")
        }
        }
    }

    private var kopfzeile: some View {
        HStack(spacing: 10) {
            Picker("Ansicht", selection: $gruppierungRaw) {
                Text("Alle").tag(Gruppierung.keine.rawValue)
                Text("Monat").tag(Gruppierung.monat.rawValue)
                Text("KW").tag(Gruppierung.kw.rawValue)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            if gruppierung != .keine {
                Button { blaettern(-1) } label: { Image(systemName: "chevron.left") }
                    .help("Zurück")
                Text(periodenTitel)
                    .font(.headline)
                    .lineLimit(1)
                Button { blaettern(1) } label: { Image(systemName: "chevron.right") }
                    .help("Weiter")
                if !istAktuell {
                    Button("Heute") { stichtag = Date() }
                }
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var kennzahlen: some View {
        let basis = imZeitraum
        let heute = basis.filter { Calendar.current.isDateInToday($0.abholdatum) }.count
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
            KennzahlKachel(titel: "Verladungen", wert: basis.count,
                           hinweis: gruppierung == .kw && heute > 0 ? "\(heute) heute" : "",
                           farbe: .blue, aktiv: kachel == nil) { kachel = nil }
            KennzahlKachel(titel: "BC fehlt", wert: basis.filter { passt($0, .bc) }.count,
                           hinweis: "", farbe: .red, aktiv: kachel == .bc) { kachel = kachel == .bc ? nil : .bc }
            KennzahlKachel(titel: "BL noch offen", wert: basis.filter { passt($0, .bl) }.count,
                           hinweis: "", farbe: .orange, aktiv: kachel == .bl) { kachel = kachel == .bl ? nil : .bl }
            KennzahlKachel(titel: "Trucker nicht gebucht", wert: basis.filter { passt($0, .trucker) }.count,
                           hinweis: "", farbe: .purple, aktiv: kachel == .trucker) { kachel = kachel == .trucker ? nil : .trucker }
            KennzahlKachel(titel: "Rechnung offen", wert: basis.filter { passt($0, .rechnung) }.count,
                           hinweis: "", farbe: .green, aktiv: kachel == .rechnung) { kachel = kachel == .rechnung ? nil : .rechnung }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private func importieren() {
        // Ordner "2026" (aktuelles Jahr) auf dem Schreibtisch direkt anbieten
        let jahr = String(Calendar.current.component(.year, from: Date()))
        let schreibtischJahr = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Desktop/\(jahr)", directoryHint: .isDirectory)
        if FileManager.default.fileExists(atPath: schreibtischJahr.path) {
            let alert = NSAlert()
            alert.messageText = "Aufträge aus „Schreibtisch / \(jahr)“ importieren?"
            alert.informativeText = "Kunden aus „CIF-Kunden.csv“ werden mit übernommen. Die Ordner selbst werden nicht verändert."
            alert.addButton(withTitle: "Importieren")
            alert.addButton(withTitle: "Anderen Ordner …")
            alert.addButton(withTitle: "Abbrechen")
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                meldung = AuftragsImport.importieren(aus: schreibtischJahr, in: context).text
                return
            case .alertSecondButtonReturn:
                break
            default:
                return
            }
        }
        // Ordner wählen (z. B. der iCloud-Basisordner)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Importieren"
        panel.message = "Ordner mit den bestehenden Auftragsordnern wählen (z. B. „2026“). Eine Datei „CIF-Kunden.csv“ darin wird für die Kunden verwendet."
        if let basis = AuftragsOrdner.basis { panel.directoryURL = basis }
        guard panel.runModal() == .OK, let ordner = panel.url else { return }
        meldung = AuftragsImport.importieren(aus: ordner, in: context).text
    }

    private func neuerAuftrag() {
        stichtag = Date()
        kachel = nil
        suche = ""
        let nr = Nummernkreis.naechsteAuftragsnummer(vorhandene: auftraege.map(\.nummer))
        let a = Auftrag(nummer: nr)
        a.transportart = .seeFCL   // CIF: Standard ist Seefracht
        context.insert(a)
        meldung = AuftragsOrdner.anlegenOderAktualisieren(a)
        try? context.save()
        auswahl = a.persistentModelID
        scrollZiel = a.persistentModelID
    }
}

// MARK: - Tabelle (Spalten wie im Entwurf, wird bei wenig Platz automatisch schmaler)

private enum Spalte {
    static let nr: CGFloat = 116
    static let kunde: CGFloat = 160
    static let route: CGFloat = 150
    static let container: CGFloat = 116
    static let bc: CGFloat = 116
    static let fortschritt: CGFloat = 120
    static let naechster: CGFloat = 180
    static let wer: CGFloat = 76
}

struct TabellenKopf: View {
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                t("Auftrag", Spalte.nr); t("Kunde", Spalte.kunde)
                t("Route", Spalte.route).frame(maxWidth: .infinity, alignment: .leading)
                t("Container", Spalte.container); t("BC", Spalte.bc)
                t("Fortschritt", Spalte.fortschritt); t("Als Nächstes", Spalte.naechster); t("Wer", Spalte.wer)
            }
            HStack(spacing: 12) {
                t("Auftrag", Spalte.nr); t("Kunde", Spalte.kunde)
                t("Route", Spalte.route).frame(maxWidth: .infinity, alignment: .leading)
                t("Fortschritt", Spalte.fortschritt); t("Als Nächstes", Spalte.naechster)
            }
            EmptyView()
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
    }

    private func t(_ text: String, _ breite: CGFloat) -> some View {
        Text(text).frame(width: breite, alignment: .leading)
    }
}

struct AuftragTabellenZeile: View {
    let auftrag: Auftrag

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                nummer; kunde; route
                mono(auftrag.containerNummer, Spalte.container)
                if auftrag.bcFehlt {
                    Label("BC fehlt", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.red, in: Capsule())
                        .frame(width: Spalte.bc, alignment: .leading)
                } else {
                    mono(auftrag.bookingNummer, Spalte.bc)
                }
                fortschritt; naechster
                Text(auftrag.letzterSchritt?.eintrag.anzeigeName ?? "")
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
                    .frame(width: Spalte.wer, alignment: .leading)
            }
            HStack(spacing: 12) {
                nummer; kunde; route; fortschritt; naechster
            }
            AuftragZeile(auftrag: auftrag)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 4)
        .background(auftrag.bcFehlt ? Color.red.opacity(0.10) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6))
        .help(auftrag.bcFehlt ? "BC von der Reederei fehlt noch" : "")
    }

    private var nummer: some View {
        HStack(spacing: 4) {
            if auftrag.bcFehlt {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
            }
            Text(auftrag.nummer).fontWeight(.semibold).monospacedDigit()
                .foregroundStyle(auftrag.bcFehlt ? Color.red : Color.primary)
        }
        .frame(width: Spalte.nr, alignment: .leading)
    }
    private var kunde: some View {
        Text(auftrag.kunde?.name ?? "–").lineLimit(1)
            .frame(width: Spalte.kunde, alignment: .leading)
    }
    private var route: some View {
        Text(auftrag.route).lineLimit(1).foregroundStyle(.secondary)
            .frame(minWidth: Spalte.route, idealWidth: Spalte.route, maxWidth: .infinity, alignment: .leading)
    }
    private func mono(_ text: String, _ breite: CGFloat) -> some View {
        Text(text.isEmpty ? "–" : text)
            .font(.callout.monospaced())
            .lineLimit(1)
            .foregroundStyle(text.isEmpty ? HierarchicalShapeStyle.tertiary : HierarchicalShapeStyle.secondary)
            .frame(width: breite, alignment: .leading)
    }
    private var fortschritt: some View {
        let erledigt = auftrag.erledigteSchritte, gesamt = auftrag.ablauf.count
        return HStack(spacing: 6) {
            ProgressView(value: Double(erledigt), total: Double(max(gesamt, 1)))
                .tint(erledigt >= gesamt - 2 ? Color.green : Color.blue)
            Text("\(erledigt)/\(gesamt)").font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }
        .frame(width: Spalte.fortschritt)
    }
    private var naechster: some View {
        let k = auftrag.naechsteKategorie
        return HStack {
            Text(auftrag.naechsterText)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(k.farbe.opacity(0.15), in: Capsule())
                .foregroundStyle(k.farbe)
            Spacer(minLength: 0)
        }
        .frame(width: Spalte.naechster, alignment: .leading)
    }
}

struct KennzahlKachel: View {
    let titel: String
    let wert: Int
    let hinweis: String
    let farbe: Color
    let aktiv: Bool
    let aktion: () -> Void

    var body: some View {
        Button(action: aktion) {
            VStack(alignment: .leading, spacing: 4) {
                Text(titel).font(.caption).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(wert)").font(.title.bold()).monospacedDigit()
                    if !hinweis.isEmpty {
                        Text(hinweis).font(.caption.weight(.semibold)).foregroundStyle(farbe)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .stroke(aktiv ? farbe : Color.secondary.opacity(0.2), lineWidth: aktiv ? 2 : 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .help("Klicken: Liste darauf filtern")
    }
}

struct AuftragZeile: View {
    let auftrag: Auftrag
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                if auftrag.bcFehlt {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
                Text(auftrag.nummer).font(.headline).monospacedDigit()
                Text(auftrag.kunde?.name ?? "Kein Kunde")
                    .font(.headline)
                    .foregroundStyle(auftrag.kunde == nil ? Color.secondary : Color.primary)
                    .lineLimit(1)
                if !auftrag.containerNummer.isEmpty {
                    Text(auftrag.containerNummer)
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if !auftrag.reedereiKurz.isEmpty {
                    Text(auftrag.reedereiKurz)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                StatusBadge(text: auftrag.status.rawValue, farbe: auftrag.status.farbe)
            }
            Text(auftrag.kurzzeile.isEmpty ? auftrag.route : auftrag.kurzzeile)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .help("Ladeort / Bestimmungshafen / Container / Abgangshafen mit Terminal")
            if auftrag.status.istOffen {
                SchnellNummern(auftrag: auftrag)
                SchrittKurzinfo(auftrag: auftrag)
            }
        }
        .padding(.vertical, 3)
    }
}

// MARK: - Detail

/// Bereiche im Auftrag – damit nicht alles auf einmal zu sehen ist
enum AuftragBereich: String, CaseIterable, Identifiable {
    case auftrag = "Auftrag"
    case schritte = "Schritte"
    case kosten = "Kosten"
    case dokumente = "Dokumente"
    var id: Self { self }
}

struct AuftragDetail: View {
    @Environment(\.modelContext) private var context
    @Bindable var auftrag: Auftrag
    @Query(sort: \Partner.name) private var partner: [Partner]
    @State private var meldung: String?
    @State private var ordnerInhalt: [(name: String, anzahl: Int)] = []
    @AppStorage("maskeAngabenOffen") private var angabenOffen = false
    @AppStorage("maskeKostenOffen") private var kostenOffen = false
    @AppStorage("maskeDokumenteOffen") private var dokumenteOffen = false
    /// Klick auf einen Status in der Fortschrittsleiste → zu diesem Schritt springen
    @State private var sprungZiel: String?
    @State private var sprungZaehler = 0

    private var kunden: [Partner] { partner.filter { $0.rolle == .kunde } }
    private var dienstleister: [Partner] { partner.filter { $0.rolle != .kunde } }

    var body: some View {
        ScrollViewReader { proxy in
        Form {
            MaskeKopf(auftrag: auftrag,
                      mailKunde: { AuftragsMail.kunde(auftrag) },
                      mailTrucker: { AuftragsMail.trucker(auftrag) },
                      waehlen: springe)
            AblaufSection(auftrag: auftrag,
                          rechnung: rechnungErstellen,
                          mailKunde: { AuftragsMail.kunde(auftrag) },
                          mailTrucker: { AuftragsMail.trucker(auftrag) },
                          sprungZiel: sprungZiel,
                          sprungZaehler: sprungZaehler)

            Section {
                Aufklapper(titel: "Absender, Empfänger & Ware", symbol: "person.2", offen: $angabenOffen)
            }
            if angabenOffen {
                beteiligte
                route
                ware
                allgemein
            }
            Section {
                Aufklapper(titel: "Packstücke & Kosten", symbol: "shippingbox", offen: $kostenOffen)
            }
            if kostenOffen {
                packstueckeSection
                kalkulation
            }
            Section {
                Aufklapper(titel: "Dokumente, Ordner & Notizen", symbol: "folder", offen: $dokumenteOffen)
            }
            if dokumenteOffen {
                dokumente
                ordner
                Section("Notizen") {
                    TextEditor(text: $auftrag.notizen)
                        .frame(minHeight: 80)
                        .font(.body)
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: sprungZaehler) {
            guard let ziel = sprungZiel else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                withAnimation { proxy.scrollTo("schritt-\(ziel)", anchor: .top) }
            }
        }
        }
        .navigationTitle(auftrag.nummer)
        .navigationSubtitle(auftrag.kunde?.name ?? "")
        .onAppear { ordnerInhalt = AuftragsOrdner.inhalt(auftrag) }
        // Buchungsnummer / Z-Nummer eingetragen → passender Schritt abgehakt, Status springt mit
        // nach 2 Sekunden Tipp-Pause (nicht bei jedem Tastendruck), damit die Karte nicht wegspringt
        .task(id: auftrag.bookingNummer + "|" + auftrag.zNummer) {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { auftrag.automatischeSchritte() }
        }
        .onChange(of: auftrag.transportart) { auftrag.automatischeSchritte() }
        // Ladedatum bestimmt den Monat der Auftragsnummer (z. B. Dezember-Verladung → Dezember-Nummer)
        .onChange(of: auftrag.abholdatum) {
            let alle = (try? context.fetch(FetchDescriptor<Auftrag>())) ?? []
            auftrag.nummerNachLadedatum(vorhandene: alle.map(\.nummer))
        }
        .onDisappear {
            auftrag.automatischeSchritte()
            // Ordner erst beim Verlassen umbenennen (nicht bei jedem Tastendruck)
            if !auftrag.ordnerPfad.isEmpty {
                AuftragsOrdner.anlegenOderAktualisieren(auftrag)
            }
        }
        .alert("Hinweis", isPresented: Binding(get: { meldung != nil }, set: { if !$0 { meldung = nil } })) {
            Button("OK") { meldung = nil }
        } message: {
            Text(meldung ?? "")
        }
    }

    private func springe(_ status: AuftragStatus) {
        let id: String? = status == .angelegt
            ? "auftrag"
            : auftrag.ablauf.first(where: { $0.status == status })?.id
        guard let id else { return }
        sprungZiel = id
        sprungZaehler += 1
    }

    // MARK: Abschnitte

    private var allgemein: some View {
        Section("Auftrag") {
            Picker("Export / Import", selection: $auftrag.richtung) {
                ForEach(Richtung.allCases) { Text($0.rawValue).tag($0) }
            }
            LabeledContent("Auftragsnummer") {
                Text(auftrag.nummer).monospacedDigit().textSelection(.enabled)
            }
            DatePicker("Auftragsdatum", selection: $auftrag.datum, displayedComponents: .date)
            Picker("Transportart", selection: $auftrag.transportart) {
                ForEach(Transportart.allCases) { Text($0.rawValue).tag($0) }
            }
            Picker("Incoterm", selection: $auftrag.incoterm) {
                ForEach(Vorlagen.incoterms, id: \.self) { Text($0).tag($0) }
            }
        }
    }

    private var beteiligte: some View {
        Section("Beteiligte") {
            Picker("Auftraggeber (Kunde)", selection: $auftrag.kunde) {
                Text("– keiner –").tag(nil as Partner?)
                ForEach(kunden) { Text($0.name).tag($0 as Partner?) }
            }
            Picker("Reederei / Frachtführer / Agent", selection: $auftrag.frachtfuehrer) {
                Text("– keiner –").tag(nil as Partner?)
                ForEach(dienstleister.filter { $0.rolle != .trucker }) { Text($0.name).tag($0 as Partner?) }
            }
            TruckerAuswahl(auftrag: auftrag)
            TextField("Absender (Name, Adresse)", text: $auftrag.absender, axis: .vertical)
                .lineLimit(2...5)
            TextField("Empfänger (Name, Adresse)", text: $auftrag.empfaenger, axis: .vertical)
                .lineLimit(2...5)
            HStack {
                Button("Kundenadresse als Absender") {
                    auftrag.absender = auftrag.kunde?.adresseMehrzeilig ?? ""
                }
                Button("Kundenadresse als Empfänger") {
                    auftrag.empfaenger = auftrag.kunde?.adresseMehrzeilig ?? ""
                }
            }
            .disabled(auftrag.kunde == nil)
        }
    }

    private var route: some View {
        Section("Route & Termine") {
            TextField("Abholort / Abgangshafen", text: $auftrag.abholort)
            DatePicker("Abholdatum", selection: $auftrag.abholdatum, displayedComponents: .date)
            TextField("Zielort / Bestimmungshafen", text: $auftrag.zielort)
            DatePicker("Zustelldatum (geplant)", selection: $auftrag.zustelldatum, displayedComponents: .date)
        }
    }

    private var ware: some View {
        Section {
            TextField("BC / Booking-Nummer (Reederei)", text: $auftrag.bookingNummer)
            TextField("Z-Nummer (Zoll)", text: $auftrag.zNummer)
            TextField("Container-Nummer", text: $auftrag.containerNummer)
            TextField("B/L- bzw. AWB-Nummer", text: $auftrag.blNummer)
            TextField("Auftragsnummer des Kunden", text: $auftrag.kundenReferenz)
            TextField("Warenbeschreibung", text: $auftrag.warenbeschreibung, axis: .vertical)
                .lineLimit(1...4)
            Toggle("Gefahrgut", isOn: $auftrag.gefahrgut)
        } header: {
            Text("Referenzen & Ware")
        } footer: {
            Text("Buchungsnummer eingetragen → Status „Gebucht Reeder“. Trucker gewählt → „Vorlauf gebucht“. Z-Nummer eingetragen → „Zolldocs erledigt“.")
        }
    }

    private var packstueckeSection: some View {
        Section {
            if !auftrag.packstueckeSortiert.isEmpty {
                HStack {
                    Text("Anz.").frame(width: 50, alignment: .leading)
                    Text("Art").frame(width: 130, alignment: .leading)
                    Text("Inhalt").frame(maxWidth: .infinity, alignment: .leading)
                    Text("kg/Stk").frame(width: 70, alignment: .leading)
                    Text("L × B × H (cm)").frame(width: 170, alignment: .leading)
                    Text("m³").frame(width: 55, alignment: .trailing)
                    Spacer().frame(width: 24)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            ForEach(auftrag.packstueckeSortiert) { p in
                PackstueckZeile(packstueck: p) { context.delete(p) }
            }
            Button {
                let p = Packstueck()
                context.insert(p)
                p.auftrag = auftrag
            } label: {
                Label("Packstück hinzufügen", systemImage: "plus.circle")
            }
            .buttonStyle(.borderless)
        } header: {
            Text("Packstücke")
        } footer: {
            Text("Gesamt: \(auftrag.gesamtAnzahl) Stück · \(auftrag.gesamtGewicht.zahl(1)) kg · \(auftrag.gesamtVolumen.zahl(3)) m³")
        }
    }

    private var kalkulation: some View {
        Section {
            if !auftrag.positionenSortiert.isEmpty {
                HStack {
                    Text("Leistung").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Einkauf €").frame(width: 95, alignment: .leading)
                    Text("Verkauf €").frame(width: 95, alignment: .leading)
                    Text("MwSt").frame(width: 80, alignment: .leading)
                    Text("Marge").frame(width: 80, alignment: .trailing)
                    Spacer().frame(width: 24)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            ForEach(auftrag.positionenSortiert) { k in
                KostenZeile(position: k) { context.delete(k) }
            }
            HStack {
                Button {
                    neuePosition("")
                } label: {
                    Label("Position hinzufügen", systemImage: "plus.circle")
                }
                Menu("Aus Vorlage") {
                    ForEach(Vorlagen.kostenpositionen, id: \.self) { v in
                        Button(v) { neuePosition(v) }
                    }
                }
                .fixedSize()
            }
            .buttonStyle(.borderless)
        } header: {
            Text("Kalkulation")
        } footer: {
            HStack(spacing: 18) {
                Text("Einkauf: \(auftrag.summeEinkauf.euro)")
                Text("Verkauf: \(auftrag.summeVerkauf.euro)")
                Text("Marge: \(auftrag.marge.euro) (\(auftrag.margeProzent.zahl(1)) %)")
                    .foregroundStyle(auftrag.marge < 0 ? Color.red : Color.primary)
                    .bold()
            }
        }
    }

    private var dokumente: some View {
        Section("Dokumente") {
            HStack {
                Button { pdf(AngebotDokument(auftrag: auftrag, firma: .aktuell), "Angebot", "1)") } label: {
                    Label("Angebot", systemImage: "doc.plaintext")
                }
                Button { pdf(FrachtbriefDokument(auftrag: auftrag, firma: .aktuell), "Frachtbrief", "5)") } label: {
                    Label("Frachtbrief (CMR)", systemImage: "doc.richtext")
                }
                Button { pdf(LadelisteDokument(auftrag: auftrag, firma: .aktuell), "Ladeliste", "5)") } label: {
                    Label("Ladeliste", systemImage: "list.bullet.rectangle")
                }
                Spacer()
                Button(action: rechnungErstellen) {
                    Label("Rechnung erstellen", systemImage: "eurosign.circle")
                }
                .buttonStyle(.borderedProminent)
                .disabled(auftrag.summeVerkauf == 0 || auftrag.kunde == nil)
            }
            ForEach(auftrag.rechnungenSortiert) { r in
                HStack {
                    Image(systemName: "doc.text")
                    Text(r.nummer).monospacedDigit()
                    Text(r.datum.deutsch).foregroundStyle(.secondary)
                    Spacer()
                    Text(r.brutto.euro).monospacedDigit()
                    if r.storniert {
                        StatusBadge(text: "Storniert", farbe: .red)
                    } else {
                        StatusBadge(text: r.bezahlt ? "Bezahlt" : (r.ueberfaellig ? "Überfällig" : "Offen"),
                                    farbe: r.bezahlt ? .green : (r.ueberfaellig ? .red : .orange))
                    }
                    Button("PDF") {
                        PDFExport.speichern(RechnungDokument(rechnung: r, firma: .aktuell),
                                            dateiname: "Rechnung_\(r.nummer).pdf",
                                            ziel: AuftragsOrdner.dokumentZiel(auftrag, unterordner: "6)",
                                                                              dateiname: "Rechnung_\(r.nummer).pdf"))
                        ordnerInhalt = AuftragsOrdner.inhalt(auftrag)
                    }
                }
            }
        }
    }

    private var ordner: some View {
        Section("Auftragsordner (iCloud)") {
            if auftrag.ordnerPfad.isEmpty {
                Text("Noch kein Ordner angelegt.").foregroundStyle(.secondary)
                Button("Ordner jetzt anlegen") {
                    meldung = AuftragsOrdner.anlegenOderAktualisieren(auftrag)
                    ordnerInhalt = AuftragsOrdner.inhalt(auftrag)
                }
            } else {
                LabeledContent("Ordner") {
                    Text(URL(fileURLWithPath: auftrag.ordnerPfad).lastPathComponent)
                        .textSelection(.enabled)
                }
                ForEach(ordnerInhalt, id: \.name) { eintrag in
                    HStack {
                        Image(systemName: "folder")
                        Text(eintrag.name)
                        Spacer()
                        Text("\(eintrag.anzahl) Dateien").foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        NSWorkspace.shared.open(URL(fileURLWithPath: auftrag.ordnerPfad).appending(path: eintrag.name))
                    }
                }
                HStack {
                    Button("Im Finder öffnen") { AuftragsOrdner.oeffnen(auftrag) }
                    Button("Aktualisieren") {
                        meldung = AuftragsOrdner.anlegenOderAktualisieren(auftrag)
                        AuftragsOrdner.infoSchreiben(auftrag)
                        ordnerInhalt = AuftragsOrdner.inhalt(auftrag)
                    }
                }
            }
        }
    }

    // MARK: Aktionen

    private func neuePosition(_ bezeichnung: String) {
        let k = Kostenposition(bezeichnung: bezeichnung)
        context.insert(k)
        k.auftrag = auftrag
    }

    private func pdf<V: View>(_ dokument: V, _ art: String, _ unterordner: String) {
        let name = "\(art)_\(auftrag.nummer).pdf"
        PDFExport.speichern(dokument, dateiname: name,
                            ziel: AuftragsOrdner.dokumentZiel(auftrag, unterordner: unterordner, dateiname: name))
        ordnerInhalt = AuftragsOrdner.inhalt(auftrag)
    }

    private func rechnungErstellen() {
        let alle = (try? context.fetch(FetchDescriptor<Rechnung>())) ?? []
        let r = Rechnung(nummer: Nummernkreis.naechsteRechnungsnummer(vorhandene: alle.map(\.nummer)))
        r.zeilen = auftrag.positionenSortiert
            .filter { $0.verkauf != 0 }
            .map { RechnungsZeile(bezeichnung: $0.bezeichnung, netto: $0.verkauf, mwstSatz: $0.mwstSatz) }
        r.empfaengerAdresse = auftrag.kunde?.adresseMehrzeilig ?? ""
        r.empfaengerUstId = auftrag.kunde?.ustId ?? ""
        r.auftragNummer = auftrag.nummer
        r.kundenReferenz = auftrag.kundenReferenz
        r.leistungsdatum = auftrag.zustelldatum
        r.leistungstext = "\(auftrag.transportart.rawValue) \(auftrag.route)"
            + (auftrag.containerNummer.isEmpty ? "" : ", Container \(auftrag.containerNummer)")
            + (auftrag.blNummer.isEmpty ? "" : ", B/L \(auftrag.blNummer)")
        r.faelligAm = Calendar.current.date(byAdding: .day, value: Firma.zahlungszielTage, to: r.datum) ?? r.datum
        if r.zeilen.contains(where: { $0.mwstSatz == 0 }) {
            r.notiz = "Steuerfreie Leistung (grenzüberschreitende Güterbeförderung)."
        }
        context.insert(r)
        r.auftrag = auftrag
        auftrag.status = .abgerechnet
        auftrag.setzeSchritt("rechnung", erledigt: true, notiz: r.nummer)
        try? context.save()
    }
}

// MARK: - Zeilen

struct PackstueckZeile: View {
    @Bindable var packstueck: Packstueck
    var loeschen: () -> Void

    var body: some View {
        HStack {
            TextField("Anz.", value: $packstueck.anzahl, format: .number)
                .frame(width: 50)
            Picker("Art", selection: $packstueck.art) {
                ForEach(Vorlagen.packstueckArten, id: \.self) { Text($0).tag($0) }
            }
            .frame(width: 130)
            TextField("Inhalt", text: $packstueck.inhalt)
                .frame(maxWidth: .infinity)
            TextField("kg", value: $packstueck.gewichtKg, format: .number)
                .frame(width: 70)
            HStack(spacing: 2) {
                TextField("L", value: $packstueck.laengeCm, format: .number)
                Text("×")
                TextField("B", value: $packstueck.breiteCm, format: .number)
                Text("×")
                TextField("H", value: $packstueck.hoeheCm, format: .number)
            }
            .frame(width: 170)
            Text(packstueck.volumenM3.zahl(3))
                .monospacedDigit()
                .frame(width: 55, alignment: .trailing)
            Button(role: .destructive, action: loeschen) {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .frame(width: 24)
        }
        .labelsHidden()
        .textFieldStyle(.roundedBorder)
    }
}

struct KostenZeile: View {
    @Bindable var position: Kostenposition
    var loeschen: () -> Void

    var body: some View {
        HStack {
            TextField("Leistung", text: $position.bezeichnung)
                .frame(maxWidth: .infinity)
            TextField("EK", value: $position.einkauf, format: .number.precision(.fractionLength(2)))
                .frame(width: 95)
            TextField("VK", value: $position.verkauf, format: .number.precision(.fractionLength(2)))
                .frame(width: 95)
            Picker("MwSt", selection: $position.mwstSatz) {
                Text("19 %").tag(19.0)
                Text("7 %").tag(7.0)
                Text("0 %").tag(0.0)
            }
            .frame(width: 80)
            Text(position.marge.euro)
                .monospacedDigit()
                .foregroundStyle(position.marge < 0 ? Color.red : Color.secondary)
                .frame(width: 80, alignment: .trailing)
            Button(role: .destructive, action: loeschen) {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .frame(width: 24)
        }
        .labelsHidden()
        .textFieldStyle(.roundedBorder)
    }
}
