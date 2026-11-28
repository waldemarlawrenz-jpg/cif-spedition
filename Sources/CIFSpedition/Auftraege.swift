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
    @State private var schrittFilter: String?
    @AppStorage("auftragGruppierung") private var gruppierungRaw = Gruppierung.monat.rawValue
    @State private var zeitraumFilter: String?
    @State private var scrollZiel: PersistentIdentifier?
    @State private var loeschKandidat: Auftrag?
    @State private var meldung: String?

    private var gefiltert: [Auftrag] {
        auftraege.filter { a in
            (statusFilter == nil || a.status == statusFilter) &&
            (schrittFilter == nil || (a.status.istOffen && a.naechsterSchritt?.id == schrittFilter)) &&
            (suche.isEmpty || [a.nummer, a.kunde?.name ?? "", a.abholort, a.zielort,
                               a.kundenReferenz, a.blNummer, a.containerNummer, a.bookingNummer, a.zNummer]
                .joined(separator: " ")
                .localizedCaseInsensitiveContains(suche))
        }
    }

    private var gruppierung: Gruppierung { Gruppierung(rawValue: gruppierungRaw) ?? .monat }

    /// Alle Zeiträume (für die Auswahl), unabhängig vom Zeitraum-Filter
    private var alleZeitraeume: [Zeitraum] { Zeitraeume.gruppieren(gefiltert, nach: gruppierung) }

    private var angezeigteZeitraeume: [Zeitraum] {
        let alle = alleZeitraeume
        guard gruppierung != .keine, let f = zeitraumFilter else { return alle }
        return alle.filter { $0.id == f }
    }

    var body: some View {
        ScrollViewReader { proxy in
        List(selection: $auswahl) {
            ForEach(angezeigteZeitraeume) { z in
                Section {
                    ForEach(z.auftraege) { a in
                        AuftragZeile(auftrag: a)
                            .tag(a.persistentModelID)
                            .contextMenu {
                                StatusMenue(auftrag: a)
                                Divider()
                                Button("Löschen …", role: .destructive) { loeschKandidat = a }
                            }
                    }
                } header: {
                    if gruppierung != .keine {
                        HStack {
                            Text(z.titel)
                            Spacer()
                            Text("\(z.auftraege.count) Aufträge").foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            // Sortierung nach Monat / KW – immer sichtbar über der Liste
            VStack(spacing: 6) {
                Picker("Sortierung", selection: $gruppierungRaw) {
                    Text("Alle").tag(Gruppierung.keine.rawValue)
                    Text("Monat").tag(Gruppierung.monat.rawValue)
                    Text("KW").tag(Gruppierung.kw.rawValue)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .help("Aufträge nach Monat oder Kalenderwoche (Abholdatum) sortieren")
                if gruppierung != .keine {
                    Picker("Zeitraum", selection: $zeitraumFilter) {
                        Text(gruppierung == .kw ? "Alle Wochen" : "Alle Monate").tag(nil as String?)
                        Divider()
                        ForEach(alleZeitraeume) { z in
                            let jetzt = z.id == Zeitraeume.aktuell(nach: gruppierung)
                            Text("\(z.titel) (\(z.auftraege.count))\(jetzt ? " – aktuell" : "")").tag(z.id as String?)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .help("Nur einen Monat bzw. eine Kalenderwoche anzeigen")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(.bar)
        }
        .onChange(of: gruppierungRaw) { zeitraumFilter = nil }
        .onChange(of: scrollZiel) {
            // neu angelegten Auftrag sichtbar machen
            if let id = scrollZiel {
                withAnimation { proxy.scrollTo(id, anchor: .center) }
                scrollZiel = nil
            }
        }
        .searchable(text: $suche, prompt: "Nummer, Kunde, Ort, Container, Z-Nr., BC …")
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
                Picker("Als Nächstes", selection: $schrittFilter) {
                    Text("Alle Schritte").tag(nil as String?)
                    Divider()
                    ForEach(Ablauf.alleSchritte) { s in
                        Text("Wartet auf: \(s.titel)").tag(s.id as String?)
                    }
                }
                .pickerStyle(.menu)
                .help("Offene Aufträge nach dem nächsten offenen Schritt filtern, z. B. „BL an Kunden geschickt“")
            }
            ToolbarItem {
                Button(action: importieren) {
                    Label("Bestehende Aufträge importieren", systemImage: "square.and.arrow.down.on.square")
                }
                .help("Bestehende Auftragsordner aus dem iCloud-Ordner einlesen")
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
            Text("Packstücke und Kalkulation werden mitgelöscht. Rechnungen und der Ordner im iCloud-Laufwerk bleiben erhalten.")
        }
        .alert("Hinweis", isPresented: Binding(get: { meldung != nil }, set: { if !$0 { meldung = nil } })) {
            Button("OK") { meldung = nil }
        } message: {
            Text(meldung ?? "")
        }
        }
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
        zeitraumFilter = nil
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

struct AuftragZeile: View {
    let auftrag: Auftrag
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(auftrag.nummer).font(.headline).monospacedDigit()
                Spacer()
                StatusBadge(text: auftrag.status.rawValue, farbe: auftrag.status.farbe)
            }
            Text(auftrag.kunde?.name ?? "Kein Kunde")
                .foregroundStyle(auftrag.kunde == nil ? Color.secondary : Color.primary)
            HStack {
                Label(auftrag.transportart.rawValue, systemImage: "arrow.triangle.swap")
                Text(auftrag.route)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            if auftrag.status.istOffen {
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
    @AppStorage("auftragBereich") private var bereichRaw = AuftragBereich.auftrag.rawValue

    private var bereich: AuftragBereich { AuftragBereich(rawValue: bereichRaw) ?? .auftrag }

    private var kunden: [Partner] { partner.filter { $0.rolle == .kunde } }
    private var dienstleister: [Partner] { partner.filter { $0.rolle != .kunde } }

    var body: some View {
        Form {
            AuftragKopf(auftrag: auftrag)
            Section {
                Picker("Bereich", selection: $bereichRaw) {
                    ForEach(AuftragBereich.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            switch bereich {
            case .auftrag:
                ware
                beteiligte
                route
                allgemein
            case .schritte:
                BearbeitungSection(auftrag: auftrag)
            case .kosten:
                packstueckeSection
                kalkulation
            case .dokumente:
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
        .navigationTitle(auftrag.nummer)
        .navigationSubtitle(auftrag.kunde?.name ?? "")
        .onAppear { ordnerInhalt = AuftragsOrdner.inhalt(auftrag) }
        // Buchungsnummer / Z-Nummer eingetragen → passender Schritt abgehakt, Status springt mit
        .onChange(of: auftrag.bookingNummer) { auftrag.automatischeSchritte() }
        .onChange(of: auftrag.zNummer) { auftrag.automatischeSchritte() }
        .onChange(of: auftrag.transportart) { auftrag.automatischeSchritte() }
        .onChange(of: auftrag.trucker?.persistentModelID) { auftrag.automatischeSchritte() }
        .onDisappear {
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

    // MARK: Abschnitte

    private var allgemein: some View {
        Section("Auftrag") {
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
            Text("Buchungsnummer eingetragen → „Bei Reederei gebucht“ wird abgehakt und der Status springt auf „Gebucht“. Z-Nummer eingetragen → „Zoll erledigt“.")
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
