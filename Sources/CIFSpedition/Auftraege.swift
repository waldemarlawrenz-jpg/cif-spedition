import SwiftUI
import SwiftData
import AppKit

// MARK: - Liste

struct AuftragListe: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Auftrag.nummer, order: .reverse) private var auftraege: [Auftrag]
    @Binding var auswahl: PersistentIdentifier?
    /// Auftrag aus der Menüleiste oder der Schnellsuche (Neuer Auftrag, Import, Auftrag zeigen)
    @Binding var befehl: ListenBefehl?

    @State private var suche = ""
    /// Archivierte und stornierte Aufträge mit anzeigen
    @AppStorage("archivZeigen") private var archivZeigen = false
    @AppStorage("auftragGruppierung") private var gruppierungRaw = Gruppierung.kw.rawValue
    @State private var stichtag = Date()
    @State private var kachel: Kachelfilter?
    @State private var scrollZiel: PersistentIdentifier?
    @State private var loeschKandidat: Auftrag?
    @State private var meldung: String?
    @State private var neuAnlegen = false
    /// Markierte Aufträge (⌘-Klick / ⇧-Klick für mehrere)
    @State private var markiert: Set<PersistentIdentifier> = []
    @State private var sammelLoeschen = false
    /// Auftrag, der kopiert werden soll (öffnet die Abfrage „Wie oft?“)
    @State private var kopierVorlage: Auftrag?
    @State private var kopierAnzahl = 1
    @Query(sort: \Partner.name) private var partner: [Partner]
    /// "zeilen" = eine Zeile je Auftrag über die ganze Breite, "karten" = Karten mit zwei Zeilen,
    /// "woche" = Wochenplan mit den Tagen als Spalten
    @AppStorage("auftragAnsicht") private var ansichtRaw = "zeilen"

    /// Schmale Zeilen ohne Eingabefelder – für Tage mit sehr vielen Verladungen
    @AppStorage("auftragKompakt") private var kompakt = false
    /// Zugeklappte Tage bzw. Wochen/Monate (nur die Kopfzeile mit den Zahlen bleibt sichtbar)
    @State private var zugeklappt: Set<String> = []
    @AppStorage(AuftragFenster.einstellung) private var imFenster = false
    @Environment(\.openWindow) private var openWindow
    @Environment(\.defaultMinListRowHeight) private var normaleZeilenhoehe

    /// Wochenplan statt Liste (bei einer Suche immer die Liste mit allen Treffern)
    private var alsWoche: Bool { ansichtRaw == "woche" && suche.isEmpty }

    enum Kachelfilter { case bc, bl, trucker, rechnung }

    struct Gruppe: Identifiable {
        let id: String
        let titel: String
        let untertitel: String
        let auftraege: [Auftrag]
    }

    /// Im Wochenplan immer nach Kalenderwoche
    private var gruppierung: Gruppierung {
        ansichtRaw == "woche" ? .kw : (Gruppierung(rawValue: gruppierungRaw) ?? .kw)
    }
    private var kal: Calendar { Zeitraeume.kalender }

    // MARK: Daten

    /// Aufträge der gewählten Woche / des Monats (bei einer Suche: alle Treffer)
    private var imZeitraum: [Auftrag] {
        let intervall: DateInterval? = switch gruppierung {
        case .kw: kal.dateInterval(of: .weekOfYear, for: stichtag)
        case .monat: kal.dateInterval(of: .month, for: stichtag)
        case .keine: nil
        }
        // Die Suche findet alles: jeden Zeitraum, auch Archiv und Storno
        if !suche.isEmpty {
            return auftraege.filter { $0.suchtext.localizedCaseInsensitiveContains(suche) }
        }
        return auftraege.filter { a in
            (intervall?.contains(a.abholdatum) ?? true)
                && (archivZeigen || (a.status != .archiviert && a.status != .storniert))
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

    private func gruppen(aus basis: [Auftrag]) -> [Gruppe] {
        let liste = basis.filter { passt($0, kachel) }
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

    /// Container-Nummern, die in mehr als einem Auftrag stehen (stornierte zählen nicht)
    private var doppelteNummern: Set<String> {
        var zaehler: [String: Int] = [:]
        for a in auftraege where a.status != .storniert && !a.containerNummer.isEmpty {
            zaehler[ContainerNummer.bereinigt(a.containerNummer), default: 0] += 1
        }
        return Set(zaehler.filter { $0.value > 1 }.keys)
    }

    // MARK: Ansicht

    var body: some View {
        // alles nur einmal je Neuzeichnen berechnen (schneller bei vielen Aufträgen)
        let basis = imZeitraum
        let gruppenListe = gruppen(aus: basis)
        let mitDatum = gruppierung != .kw
        return ScrollViewReader { proxy in
        VStack(spacing: 0) {
            kopfzeile
            kennzahlen(basis)
            if markiert.count > 1 { sammelLeiste }
            if !suche.isEmpty { suchHinweis }
            if !alsWoche && gruppenListe.count > 1 { sprungleiste(gruppenListe) }
            if alsWoche {
                wochenplan(basis)
            } else {
            GeometryReader { geo in
            let zeilen = ansichtRaw == "zeilen"
            // Zeilen: je nach Breite mehr oder weniger Spalten (3 = alle)
            let stufe = geo.size.width >= 1100 ? 3 : (geo.size.width >= 900 ? 2 : 1)
            List(selection: $markiert) {
                if zeilen {
                    Section {
                    } header: {
                        TabellenKopf(stufe: stufe, mitDatum: mitDatum)
                    }
                }
                ForEach(gruppenListe) { g in
                    Section {
                        if !zugeklappt.contains(g.id) {
                            ForEach(g.auftraege) { a in
                                Group {
                                    if zeilen {
                                        AuftragTabellenZeile(auftrag: a, mitDatum: mitDatum, stufe: stufe, kompakt: kompakt)
                                    } else {
                                        AuftragZeile(auftrag: a, mitDatum: mitDatum)
                                    }
                                }
                                    .tag(a.persistentModelID)
                            }
                        }
                    } header: {
                        gruppenKopf(g)
                    }
                }
                if gruppenListe.isEmpty {
                    Text(suche.isEmpty ? "Keine Aufträge in diesem Zeitraum." : "Keine Treffer.")
                        .foregroundStyle(.secondary)
                }
            }
            .environment(\.doppelteNummern, doppelteNummern)
            .environment(\.defaultMinListRowHeight, kompakt && zeilen ? 18 : normaleZeilenhoehe)
            .contextMenu(forSelectionType: PersistentIdentifier.self) { ids in
                let liste = markierteAuftraege(ids)
                if liste.count == 1, let a = liste.first {
                    Button("In eigenem Fenster öffnen") { imFensterOeffnen([a.persistentModelID]) }
                    Divider()
                    Button("Kopieren (gleiche Daten, neue Nummer) …") {
                        kopierAnzahl = 1
                        kopierVorlage = a
                    }
                    Divider()
                    StatusMenue(auftrag: a)
                    Divider()
                    Button("Löschen …", role: .destructive) { loeschKandidat = a }
                } else if liste.count > 1 {
                    sammelMenue(liste)
                }
            } primaryAction: { ids in
                // Doppelklick (oder Eingabetaste): Auftrag in einem eigenen Fenster öffnen
                imFensterOeffnen(ids)
            }
            .onExitCommand { markiert = [] }
            .onDeleteCommand {
                // Entf-/Rückschritt-Taste: markierte Aufträge löschen (mit Rückfrage)
                let liste = markierteAuftraege(markiert)
                if liste.count == 1 { loeschKandidat = liste.first }
                else if liste.count > 1 { sammelLoeschen = true }
            }
            }
            }
        }
        .onAppear { befehlAusfuehren() }
        .onChange(of: befehl) { befehlAusfuehren() }
        .onChange(of: markiert) {
            // ein Auftrag markiert → rechts anzeigen, mehrere → Sammelaktionen
            if markiert.count == 1 { auswahl = markiert.first }
            else if markiert.count > 1 { auswahl = nil }
        }
        .onChange(of: auswahl) {
            if let id = auswahl, !markiert.contains(id) { markiert = [id] }
        }
        .onChange(of: gruppierungRaw) { stichtag = Date(); kachel = nil }
        .onChange(of: scrollZiel) {
            // neu angelegten Auftrag sichtbar machen
            if let id = scrollZiel {
                withAnimation { proxy.scrollTo(id, anchor: .center) }
                scrollZiel = nil
            }
        }
        .searchable(text: $suche, prompt: "Nummer, Kunde, Kd-Nr., Container, BC, Schiff, Trucker …")
        .sheet(item: $kopierVorlage) { v in
            KopierSheet(vorlage: v, anzahl: $kopierAnzahl) {
                kopieren(v, anzahl: kopierAnzahl)
            }
        }
        .sheet(isPresented: $neuAnlegen) {
            NeuerAuftragSheet { daten in auftragAnlegen(daten) }
        }
        .navigationTitle("Aufträge")
        .toolbar {
            ToolbarItem {
                Toggle(isOn: $archivZeigen) {
                    Label("Archiv", systemImage: "archivebox")
                }
                .help("Archivierte und stornierte Aufträge mit anzeigen")
            }
        }
        .confirmationDialog(
            "Auftrag \(loeschKandidat?.nummer ?? "") löschen?",
            isPresented: Binding(get: { loeschKandidat != nil }, set: { if !$0 { loeschKandidat = nil } }),
            presenting: loeschKandidat
        ) { a in
            let ordner = AuftragsOrdner.loeschbarerOrdner(a, alle: auftraege)
            if let ordner {
                Button("Auftrag und Ordner löschen", role: .destructive) {
                    if auswahl == a.persistentModelID { auswahl = nil }
                    context.delete(a)
                    try? context.save()
                    AuftragsOrdner.inDenPapierkorb([ordner])
                }
                .keyboardShortcut(.defaultAction)
                Button("Nur den Auftrag löschen", role: .destructive) {
                    if auswahl == a.persistentModelID { auswahl = nil }
                    context.delete(a)
                    try? context.save()
                }
            } else {
                Button("Löschen", role: .destructive) {
                    if auswahl == a.persistentModelID { auswahl = nil }
                    context.delete(a)
                    try? context.save()
                }
                .keyboardShortcut(.defaultAction)
            }
            Button("Abbrechen", role: .cancel) { loeschKandidat = nil }
        } message: { a in
            if let ordner = AuftragsOrdner.loeschbarerOrdner(a, alle: auftraege) {
                Text("Auch der Auftragsordner „\(ordner.lastPathComponent)“ mit \(AuftragsOrdner.dateienZahl(ordner)) Dateien wird in den Papierkorb gelegt – dort lässt er sich zurückholen. Packstücke und Kalkulation werden mitgelöscht, Rechnungen bleiben erhalten.")
            } else {
                Text("Packstücke und Kalkulation werden mitgelöscht. Rechnungen bleiben erhalten. Es gibt keinen Auftragsordner dazu.")
            }
        }
        .confirmationDialog("\(markiert.count) Aufträge löschen?", isPresented: $sammelLoeschen) {
            let ordner = markierteAuftraege(markiert).compactMap { AuftragsOrdner.loeschbarerOrdner($0, alle: auftraege) }
            if !ordner.isEmpty {
                Button("\(markiert.count) Aufträge und \(ordner.count) Ordner löschen", role: .destructive) {
                    for a in markierteAuftraege(markiert) { context.delete(a) }
                    markiert = []
                    auswahl = nil
                    try? context.save()
                    AuftragsOrdner.inDenPapierkorb(ordner)
                }
                .keyboardShortcut(.defaultAction)
                Button("Nur die Aufträge löschen", role: .destructive) {
                    for a in markierteAuftraege(markiert) { context.delete(a) }
                    markiert = []
                    auswahl = nil
                    try? context.save()
                }
            } else {
                Button("\(markiert.count) Aufträge löschen", role: .destructive) {
                    for a in markierteAuftraege(markiert) { context.delete(a) }
                    markiert = []
                    auswahl = nil
                    try? context.save()
                }
                .keyboardShortcut(.defaultAction)
            }
            Button("Abbrechen", role: .cancel) { }
        } message: {
            let anzahl = markierteAuftraege(markiert).compactMap { AuftragsOrdner.loeschbarerOrdner($0, alle: auftraege) }.count
            Text(anzahl > 0
                 ? "Die \(anzahl) Auftragsordner werden in den Papierkorb gelegt – dort lassen sie sich zurückholen. Packstücke und Kalkulation werden mitgelöscht, Rechnungen bleiben erhalten."
                 : "Packstücke und Kalkulation werden mitgelöscht. Rechnungen bleiben erhalten.")
        }
        .alert("Hinweis", isPresented: Binding(get: { meldung != nil }, set: { if !$0 { meldung = nil } })) {
            Button("OK") { meldung = nil }
        } message: {
            Text(meldung ?? "")
        }
        }
    }

    // MARK: Befehle aus Menüleiste und Schnellsuche

    private func befehlAusfuehren() {
        guard let b = befehl else { return }
        befehl = nil
        switch b {
        case .neu:
            neuAnlegen = true
        case .importieren:
            // erst nach dem Neuzeichnen, weil der Import mit einer Rückfrage beginnt
            DispatchQueue.main.async { importieren() }
        case .zeigen(let id, let datum):
            suche = ""
            kachel = nil
            stichtag = datum
            auswahl = id
            scrollZiel = id
        }
    }

    private func wochenplan(_ basis: [Auftrag]) -> some View {
        WochenplanView(auftraege: basis.filter { passt($0, kachel) && $0.status != .storniert },
                       woche: stichtag, auswahl: $auswahl, kompakt: kompakt)
    }

    // MARK: Eigenes Fenster, Tage zuklappen, zu einem Tag springen

    private func imFensterOeffnen(_ ids: Set<PersistentIdentifier>) {
        // höchstens ein paar Fenster auf einmal, falls sehr viele Aufträge markiert sind
        for id in ids.prefix(5) { openWindow(id: AuftragFenster.kennung, value: id) }
    }

    /// Kopfzeile eines Tages (bzw. einer Woche / eines Monats): Klick klappt zu und auf, dahinter die Zahlen
    private func gruppenKopf(_ g: Gruppe) -> some View {
        let zu = zugeklappt.contains(g.id)
        let offene = g.auftraege.filter { $0.status.istOffen }
        let bc = offene.filter(\.bcFehlt).count
        let trucker = offene.filter { passt($0, .trucker) }.count
        return Button {
            if zu { zugeklappt.remove(g.id) } else { zugeklappt.insert(g.id) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: zu ? "chevron.right" : "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 12)
                Text(g.titel).font(.callout.weight(.semibold)).foregroundStyle(.primary)
                Text(g.untertitel).font(.callout).foregroundStyle(.secondary)
                if bc > 0 {
                    Text("\(bc) ohne BC").font(.caption.weight(.semibold)).foregroundStyle(.red)
                }
                if trucker > 0 {
                    Text("\(trucker) ohne Trucker").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(zu ? "Aufklappen" : "Zuklappen – dann bleibt nur diese Zeile mit den Zahlen")
    }

    /// Leiste über der Liste: ein Knopf je Tag zum Hinspringen, dazu alles zu- oder aufklappen
    private func sprungleiste(_ gruppen: [Gruppe]) -> some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(gruppen) { g in
                        Button {
                            zugeklappt.remove(g.id)
                            scrollZiel = g.auftraege.first?.persistentModelID
                        } label: {
                            Text("\(g.titel) · \(g.auftraege.count)")
                                .font(.caption)
                                .lineLimit(1)
                        }
                        .controlSize(.small)
                        .help("Zu diesem Abschnitt springen")
                    }
                }
            }
            Button("Nur heute") {
                let heute = gruppen.first { g in
                    g.auftraege.contains { Calendar.current.isDateInToday($0.abholdatum) }
                }
                guard let heute else { return }
                zugeklappt = Set(gruppen.map(\.id)).subtracting([heute.id])
                scrollZiel = heute.auftraege.first?.persistentModelID
            }
            .controlSize(.small)
            .disabled(gruppierung != .kw || !istAktuell)
            .help("Alle anderen Tage zuklappen")
            Button(zugeklappt.isEmpty ? "Alle zuklappen" : "Alle aufklappen") {
                zugeklappt = zugeklappt.isEmpty ? Set(gruppen.map(\.id)) : []
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private var suchHinweis: some View {
        Label("Suche in allen Zeiträumen, auch im Archiv", systemImage: "magnifyingglass")
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.bottom, 6)
    }

    // MARK: Mehrere Aufträge auf einmal

    private func markierteAuftraege(_ ids: Set<PersistentIdentifier>) -> [Auftrag] {
        auftraege.filter { ids.contains($0.persistentModelID) }
    }

    /// Blaue Leiste, sobald mehrere Aufträge markiert sind
    private var sammelLeiste: some View {
        let liste = markierteAuftraege(markiert)
        return HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.white)
            Text("\(liste.count) Aufträge markiert")
                .font(.headline)
                .foregroundStyle(.white)
            Spacer()
            Menu {
                sammelMenue(liste)
            } label: {
                Label("Aktionen", systemImage: "bolt.fill")
            }
            .menuStyle(.borderedButton)
            .fixedSize()
            Button("Aufheben") { markiert = [] }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    /// Aktionen für alle markierten Aufträge (Leiste und Rechtsklick)
    @ViewBuilder
    private func sammelMenue(_ liste: [Auftrag]) -> some View {
        let schritte = offeneSchritte(liste)
        Button("Nächsten Schritt erledigen") {
            for a in liste where a.status.istOffen {
                if let n = a.naechsterSchritt { a.setzeSchritt(n.id, erledigt: true) }
            }
        }
        Menu("Schritt erledigen") {
            ForEach(schritte) { s in
                Button(s.titel) {
                    for a in liste where a.ablauf.contains(where: { $0.id == s.id }) && !a.istErledigt(s.id) {
                        a.setzeSchritt(s.id, erledigt: true)
                    }
                }
            }
        }
        .disabled(schritte.isEmpty)
        Menu("Trucker zuweisen") {
            ForEach(partner.filter { $0.rolle == .trucker }) { t in
                Button(t.name) {
                    for a in liste {
                        a.trucker = t
                        a.automatischeSchritte()
                    }
                }
            }
        }
        Divider()
        Button("Archivieren") { for a in liste { a.status = .archiviert } }
        Button("Stornieren …") { Storno.fragen(Array(liste)) }
        Button("Wieder öffnen") {
            for a in liste where a.status == .storniert || a.status == .archiviert { a.wiederOeffnen() }
        }
        Divider()
        Button("\(liste.count) Aufträge löschen …", role: .destructive) {
            markiert = Set(liste.map(\.persistentModelID))
            sammelLoeschen = true
        }
    }

    /// Schritte, die in mindestens einem der Aufträge noch offen sind
    private func offeneSchritte(_ liste: [Auftrag]) -> [SchrittVorlage] {
        var ergebnis: [SchrittVorlage] = []
        for a in liste {
            for s in a.ablauf where !a.istErledigt(s.id) && !ergebnis.contains(where: { $0.id == s.id }) {
                ergebnis.append(s)
            }
        }
        return ergebnis
    }

    private var kopfzeile: some View {
        HStack(spacing: 10) {
            Picker("Darstellung", selection: $ansichtRaw) {
                Label("Zeilen", systemImage: "list.bullet").tag("zeilen")
                Label("Karten", systemImage: "rectangle.grid.1x2").tag("karten")
                Label("Wochenplan", systemImage: "calendar").tag("woche")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("Zeilen: ein Auftrag je Zeile · Karten: zwei Zeilen je Auftrag · Wochenplan: die Tage als Spalten")
            if ansichtRaw != "karten" {
                Toggle(isOn: $kompakt) {
                    Label("Kompakt", systemImage: "rectangle.compress.vertical")
                }
                .toggleStyle(.button)
                .help("Schmale Zeilen ohne Eingabefelder – mehr Aufträge auf einen Blick")
            }
            if ansichtRaw != "woche" {
                Picker("Zeitraum", selection: $gruppierungRaw) {
                    Text("Je Woche").tag(Gruppierung.kw.rawValue)
                    Text("Je Monat").tag(Gruppierung.monat.rawValue)
                    Text("Alle Aufträge").tag(Gruppierung.keine.rawValue)
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
                .help("Welchen Zeitraum die Liste zeigt")
            }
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
            Button {
                neuAnlegen = true
            } label: {
                Label("Neuer Auftrag", systemImage: "plus.circle.fill")
                    .font(.headline)
                    .padding(.horizontal, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .help("Neuen Auftrag anlegen (⌘N)")
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private func kennzahlen(_ basis: [Auftrag]) -> some View {
        let heute = basis.filter { Calendar.current.isDateInToday($0.abholdatum) }.count
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
            KennzahlKachel(titel: "Alle Verladungen", wert: basis.count,
                           hinweis: gruppierung == .kw && heute > 0 ? "\(heute) heute" : "",
                           farbe: .blue, aktiv: kachel == nil) { kachel = nil }
            KennzahlKachel(titel: "Buchungsnr. (BC) fehlt", wert: basis.filter { passt($0, .bc) }.count,
                           hinweis: "", farbe: .red, aktiv: kachel == .bc) { kachel = kachel == .bc ? nil : .bc }
            KennzahlKachel(titel: "BL noch offen", wert: basis.filter { passt($0, .bl) }.count,
                           hinweis: "", farbe: .teal, aktiv: kachel == .bl) { kachel = kachel == .bl ? nil : .bl }
            KennzahlKachel(titel: "Trucker nicht gebucht", wert: basis.filter { passt($0, .trucker) }.count,
                           hinweis: "", farbe: .blue, aktiv: kachel == .trucker) { kachel = kachel == .trucker ? nil : .trucker }
            KennzahlKachel(titel: "Rechnung offen", wert: basis.filter { passt($0, .rechnung) }.count,
                           hinweis: "", farbe: .indigo, aktiv: kachel == .rechnung) { kachel = kachel == .rechnung ? nil : .rechnung }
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

    /// Neuer Auftrag aus dem Erfassungsfenster – Nummer gleich aus dem Monat des Ladedatums
    private func auftragAnlegen(_ d: NeuerAuftragDaten) {
        kachel = nil
        suche = ""
        stichtag = d.ladedatum
        var vorhandene = auftraege.map(\.nummer)
        var neue: [Auftrag] = []
        var hinweise: [String] = []
        for _ in 0..<max(1, d.auftragsAnzahl) {
            let nr = Nummernkreis.naechsteAuftragsnummer(vorhandene: vorhandene, datum: d.ladedatum)
            vorhandene.append(nr)
            let a = Auftrag(nummer: nr)
            context.insert(a)
            a.transportart = d.transportart
            a.richtung = d.richtung
            a.kunde = d.kunde
            a.abholdatum = d.ladedatum
            a.zustelldatum = d.ladedatum
            a.ladestelle = d.ladestelle
            a.abholort = d.ladestelle?.ort ?? ""
            a.containertyp = d.containertyp
            a.containerAnzahl = d.anzahl
            a.zielort = d.bestimmungshafen
            a.frachtfuehrer = d.reederei
            a.automatischeSchritte()
            if let m = AuftragsOrdner.anlegenOderAktualisieren(a) { hinweise.append(m) }
            neue.append(a)
        }
        meldung = hinweise.first
        try? context.save()
        markiertSetzen(neue)
    }

    /// Neue Aufträge markieren und sichtbar machen (einer: rechts öffnen)
    private func markiertSetzen(_ neue: [Auftrag]) {
        guard let erster = neue.first else { return }
        if neue.count == 1 {
            auswahl = erster.persistentModelID
            if imFenster { imFensterOeffnen([erster.persistentModelID]) }
        } else {
            markiert = Set(neue.map(\.persistentModelID))
        }
        scrollZiel = erster.persistentModelID
    }

    /// Auftrag kopieren: gleiche Eckdaten, neue fortlaufende Nummern.
    /// Nicht übernommen: BC, Container, BL, Z-Nummer, Referenzen, erledigte Schritte, Mails, Ordner.
    private func kopieren(_ vorlage: Auftrag, anzahl: Int) {
        kachel = nil
        suche = ""
        var vorhandene = auftraege.map(\.nummer)
        var neue: [Auftrag] = []
        var hinweise: [String] = []
        for _ in 0..<max(1, anzahl) {
            let nr = Nummernkreis.naechsteAuftragsnummer(vorhandene: vorhandene, datum: vorlage.abholdatum)
            vorhandene.append(nr)
            let a = Auftrag(nummer: nr)
            context.insert(a)
            a.transportart = vorlage.transportart
            a.richtung = vorlage.richtung
            a.incoterm = vorlage.incoterm
            a.kunde = vorlage.kunde
            a.frachtfuehrer = vorlage.frachtfuehrer
            a.trucker = vorlage.trucker
            a.trucker2 = vorlage.trucker2
            a.ladestelle = vorlage.ladestelle
            a.leerdepot = vorlage.leerdepot
            a.abgabeTerminal = vorlage.abgabeTerminal
            a.vorlaufZug = vorlage.vorlaufZug
            a.halblauf = vorlage.halblauf
            a.ueberAgent = vorlage.ueberAgent
            a.agent = vorlage.agent
            a.containertyp = vorlage.containertyp
            a.containerAnzahl = vorlage.containerAnzahl
            a.etd = vorlage.etd
            a.eta = vorlage.eta
            a.closing = vorlage.closing
            a.docClosing = vorlage.docClosing
            a.absender = vorlage.absender
            a.empfaenger = vorlage.empfaenger
            a.abholort = vorlage.abholort
            a.abholdatum = vorlage.abholdatum
            a.zielort = vorlage.zielort
            a.zustelldatum = vorlage.zustelldatum
            a.warenbeschreibung = vorlage.warenbeschreibung
            a.gefahrgut = vorlage.gefahrgut
            a.schiff = vorlage.schiff
            a.abgangshafen = vorlage.abgangshafen
            a.reise = vorlage.reise
            // Kalkulation gleich mitnehmen
            for p in vorlage.positionenSortiert {
                let k = Kostenposition(bezeichnung: p.bezeichnung)
                k.einkauf = p.einkauf
                k.verkauf = p.verkauf
                k.mwstSatz = p.mwstSatz
                context.insert(k)
                k.auftrag = a
            }
            a.automatischeSchritte()
            if let m = AuftragsOrdner.anlegenOderAktualisieren(a) { hinweise.append(m) }
            neue.append(a)
        }
        meldung = hinweise.first
        try? context.save()
        markiertSetzen(neue)
    }
}

// MARK: - Zeilenansicht: ein Auftrag je Zeile über die ganze Breite

private enum Spalte {
    static let nr: CGFloat = 110
    static let kunde: CGFloat = 190
    static let route: CGFloat = 140
    static let nummern: CGFloat = 390
    static let naechster: CGFloat = 220
}

/// Spaltenkopf der Zeilenansicht. Stufe 3: alle Spalten, 2: ohne Ladung/Ziel,
/// 1 (schmal, z. B. mit geöffnetem Auftrag): ohne BC/Container – „Als Nächstes“ bleibt immer sichtbar
struct TabellenKopf: View {
    var stufe = 3
    var mitDatum = true

    var body: some View {
        HStack(spacing: 12) {
            t("Auftrag", Spalte.nr)
            if stufe >= 3 {
                t("Kunde", Spalte.kunde)
                Text(mitDatum ? "Ladedatum · Ladeort / Ziel / Container / Terminal" : "Ladeort / Ziel / Container / Terminal")
                    .frame(minWidth: Spalte.route, maxWidth: .infinity, alignment: .leading)
            } else {
                Text("Kunde").frame(minWidth: 80, maxWidth: .infinity, alignment: .leading)
            }
            if stufe >= 2 {
                t("Buchungsnr. (BC) · Container", Spalte.nummern)
            }
            t("Als Nächstes", Spalte.naechster)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .padding(.horizontal, 4)
    }

    private func t(_ text: String, _ breite: CGFloat) -> some View {
        Text(text).frame(width: breite, alignment: .leading)
    }
}

struct AuftragTabellenZeile: View {
    let auftrag: Auftrag
    var mitDatum = true
    var stufe = 3
    /// Schmale Zeile: BC und Container als Text statt als Eingabefelder
    var kompakt = false

    var body: some View {
        HStack(spacing: 12) {
            nummer
            if stufe >= 3 {
                kundeMitRef
                    .frame(width: Spalte.kunde, alignment: .leading)
                // Storniert: die Anmerkung des Mitarbeiters steht direkt in der Zeile
                Text(auftrag.status == .storniert && !auftrag.stornoGrund.isEmpty
                     ? "Storniert – \(auftrag.stornoGrund)"
                     : (mitDatum ? auftrag.kurzzeile : auftrag.kurzzeileOhneDatum))
                    .lineLimit(1)
                    .foregroundStyle(auftrag.status == .storniert ? Color.orange : Color.secondary)
                    .help(auftrag.status == .storniert ? "\(auftrag.stornoGrund)\n\(auftrag.stornoVon) · \(auftrag.stornoAm.deutsch)" : "")
                    .frame(minWidth: Spalte.route, maxWidth: .infinity, alignment: .leading)
            } else {
                kundeMitRef
                    .frame(minWidth: 80, maxWidth: .infinity, alignment: .leading)
                    .help(mitDatum ? auftrag.kurzzeile : auftrag.kurzzeileOhneDatum)
            }
            if stufe >= 2 {
                if kompakt {
                    nummernText
                        .frame(width: Spalte.nummern, alignment: .leading)
                } else {
                    SchnellNummern(auftrag: auftrag, kompakt: true)
                        .frame(width: Spalte.nummern, alignment: .leading)
                }
            }
            naechster
        }
        .font(kompakt ? .callout : .body)
        .padding(.vertical, kompakt ? 0 : 2)
        .padding(.horizontal, 4)
        .background(auftrag.status == .abgerechnet ? Color.green.opacity(0.16)
                        : (auftrag.bcFehlt ? Color.red.opacity(0.10) : Color.clear),
                    in: RoundedRectangle(cornerRadius: 6))
        .help(auftrag.bcFehlt ? "Die Buchungsnummer (BC) der Reederei fehlt noch" : "")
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

    /// BC und Container nur als Text (kompakte Liste) – eintragen im Auftrag oder auf der Seite „Heute“
    private var nummernText: some View {
        HStack(spacing: 10) {
            if auftrag.transportart != .lkw {
                Text(auftrag.bookingNummer.isEmpty ? "BC fehlt" : auftrag.bookingNummer)
                    .foregroundStyle(auftrag.bcFehlt ? Color.red : Color.primary)
                    .frame(width: 150, alignment: .leading)
            }
            Text(auftrag.containerNummer)
                .foregroundStyle(.secondary)
        }
        .font(.callout.monospaced())
        .lineLimit(1)
    }

    /// Kunde und dahinter die Auftragsnummer des Kunden
    private var kundeMitRef: some View {
        HStack(spacing: 6) {
            Text(auftrag.kunde?.name ?? "Kein Kunde").lineLimit(1)
            if !auftrag.kundenReferenz.isEmpty {
                Text(auftrag.kundenReferenz)
                    .font(.callout.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help("Auftragsnummer des Kunden")
            }
        }
    }

    private var naechster: some View {
        let offen = auftrag.status.istOffen
        let farbe = offen ? auftrag.naechsteFarbe : auftrag.status.farbe
        return HStack(spacing: 6) {
            EntwurfSymbole(auftrag: auftrag)
            Text("\(auftrag.erledigteSchritte)/\(auftrag.ablauf.count)")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Text(offen ? auftrag.naechsterText : auftrag.statusText)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(farbe.opacity(0.15), in: Capsule())
                .foregroundStyle(farbe)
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
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(String(wert)).font(.title3.bold()).monospacedDigit()
                    .foregroundStyle(wert > 0 && farbe == .red ? Color.red : Color.primary)
                Text(titel).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                if !hinweis.isEmpty {
                    Text(hinweis).font(.caption.weight(.semibold)).foregroundStyle(farbe)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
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
    var mitDatum = true
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                if auftrag.bcFehlt {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
                Text(auftrag.nummer).font(.headline).monospacedDigit()
                EntwurfSymbole(auftrag: auftrag)
                Text(auftrag.kunde?.name ?? "Kein Kunde")
                    .font(.headline)
                    .foregroundStyle(auftrag.kunde == nil ? Color.secondary : Color.primary)
                    .lineLimit(1)
                if !auftrag.kundenReferenz.isEmpty {
                    Text("Ref. \(auftrag.kundenReferenz)")
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help("Auftragsnummer des Kunden")
                }
                if !auftrag.reedereiKurz.isEmpty {
                    Text(auftrag.reedereiKurz)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                StatusBadge(text: auftrag.statusText, farbe: auftrag.status.farbe)
            }
            Text(mitDatum ? auftrag.kurzzeile : auftrag.kurzzeileOhneDatum)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .help("Ladedatum · Ladeort / Bestimmungshafen / Container / Abgangshafen mit Terminal")
            if auftrag.status.istOffen {
                SchnellNummern(auftrag: auftrag)
                SchrittKurzinfo(auftrag: auftrag)
            }
        }
        .padding(.vertical, 3)
    }
}

// MARK: - Detail

struct AuftragDetail: View {
    @Environment(\.modelContext) private var context
    @Bindable var auftrag: Auftrag
    @State private var meldung: String?
    @State private var ordnerInhalt: [(name: String, anzahl: Int)] = []
    @AppStorage("maskeKostenOffen") private var kostenOffen = false
    @AppStorage("maskeDokumenteOffen") private var dokumenteOffen = false
    /// Klick auf einen Status in der Fortschrittsleiste → zu diesem Schritt springen
    @State private var sprungZiel: String?
    @State private var sprungZaehler = 0

    /// true = eigenes Fenster: Erfassung links, Ware/Kosten/Dokumente rechts – alles offen, ohne Aufklappen
    var breit = false

    @ViewBuilder private var linkeAbschnitte: some View {
        StornoHinweis(auftrag: auftrag)
        MaskeKopf(auftrag: auftrag,
                  mailKunde: { AuftragsMail.kunde(auftrag) },
                  mailTrucker: { AuftragsMail.trucker(auftrag) },
                  waehlen: springe)
        EntwurfHinweis(auftrag: auftrag)
        AblaufSection(auftrag: auftrag,
                      rechnung: rechnungErstellen,
                      mailKunde: { AuftragsMail.kunde(auftrag) },
                      mailTrucker: { AuftragsMail.trucker(auftrag) },
                      sprungZiel: sprungZiel,
                      sprungZaehler: sprungZaehler)
    }

    @ViewBuilder private var untereAbschnitte: some View {
        if !breit {
            Section {
                Aufklapper(titel: "Ware, Kosten & Notizen", symbol: "shippingbox", offen: $kostenOffen)
            }
        }
        if breit || kostenOffen {
            wareSection
            packstueckeSection
            kalkulation
            Section("Notizen") {
                TextEditor(text: $auftrag.notizen)
                    .frame(minHeight: 80)
                    .font(.body)
            }
        }
        if !breit {
            Section {
                Aufklapper(titel: "Dokumente & Ordner", symbol: "folder", offen: $dokumenteOffen)
            }
        }
        if breit || dokumenteOffen {
            DokumentListe(auftrag: auftrag)
            dokumente
            ordner
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
        Group {
            if breit {
                HStack(spacing: 0) {
                    Form { linkeAbschnitte }
                        .formStyle(.grouped)
                        .frame(minWidth: 460)
                    Divider()
                    Form { untereAbschnitte }
                        .formStyle(.grouped)
                        .frame(minWidth: 400, idealWidth: 460, maxWidth: 560)
                }
                .safeAreaInset(edge: .top, spacing: 0) {
                    FensterKopf(auftrag: auftrag, waehlen: springe)
                }
            } else {
                Form {
                    linkeAbschnitte
                    untereAbschnitte
                }
                .formStyle(.grouped)
            }
        }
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

    /// Was sonst nirgends steht: Ware, Gefahrgut, Incoterm, Shipper und Consignee
    private var wareSection: some View {
        Section("Ware") {
            TextField("Warenbeschreibung", text: $auftrag.warenbeschreibung, axis: .vertical)
                .lineLimit(1...4)
            Toggle("Gefahrgut", isOn: $auftrag.gefahrgut)
            Picker("Incoterm", selection: $auftrag.incoterm) {
                ForEach(Vorlagen.incoterms, id: \.self) { Text($0).tag($0) }
            }
            TextField("Shipper / Absender (Name, Adresse)", text: $auftrag.absender, axis: .vertical)
                .lineLimit(2...5)
            TextField("Consignee / Empfänger (Name, Adresse)", text: $auftrag.empfaenger, axis: .vertical)
                .lineLimit(2...5)
            Button("Kundenadresse als Shipper übernehmen") {
                auftrag.absender = auftrag.kunde?.adresseMehrzeilig ?? ""
            }
            .disabled(auftrag.kunde == nil)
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
            }
            if auftrag.rechnungenSortiert.isEmpty {
                Text("Die Rechnung erstellst du oben im Ablauf beim Schritt „Abgerechnet“.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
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
                                    farbe: r.bezahlt ? .green : (r.ueberfaellig ? .red : .blue))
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

// MARK: - Auftrag kopieren: wie oft?

struct KopierSheet: View {
    @Environment(\.dismiss) private var dismiss
    let vorlage: Auftrag
    @Binding var anzahl: Int
    var los: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Auftrag \(vorlage.nummer) kopieren").font(.title3.bold())
            Text([vorlage.kunde?.name ?? "", vorlage.kurzzeile].filter { !$0.isEmpty }.joined(separator: " · "))
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Text("Wie viele Kopien?")
                Text("\(anzahl)").font(.headline).monospacedDigit().frame(minWidth: 22)
                Stepper("Anzahl", value: $anzahl, in: 1...30).labelsHidden()
            }
            Text("Übernommen werden Kunde, Ladestelle, Ladedatum, Ziel, Reederei, Schiff, Closing, Trucker, Depot, Terminal, Containertyp und die Kalkulation. BC, Container, BL, Z-Nummer, Referenzen und erledigte Schritte bleiben leer. Die Nummern laufen fortlaufend weiter.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Abbrechen") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(anzahl == 1 ? "1 Kopie anlegen" : "\(anzahl) Kopien anlegen") {
                    los()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}
