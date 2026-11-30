import SwiftUI
import SwiftData
import AppKit

@main
struct CIFSpeditionApp: App {
    let container: ModelContainer

    init() {
        let ordner = URL.applicationSupportDirectory
            .appending(path: "CIFSpedition", directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
            let config = ModelConfiguration(url: ordner.appending(path: "Daten.store"))
            container = try ModelContainer(
                for: Partner.self, Auftrag.self, Packstueck.self, Kostenposition.self, Rechnung.self,
                configurations: config
            )
        } catch {
            CIFSpeditionApp.datenFehler(error, ordner: ordner)
        }
    }

    /// Daten lassen sich nicht öffnen: verständliche Meldung statt Absturz. Die Daten bleiben unverändert liegen.
    private static func datenFehler(_ fehler: Error, ordner: URL) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.alertStyle = .critical
        a.messageText = "Die Daten konnten nicht geöffnet werden"
        a.informativeText = "CIF Spedition kann die gespeicherten Aufträge gerade nicht lesen. "
            + "Es wurde nichts gelöscht – die Daten liegen unverändert im Datenordner. "
            + "Bitte die App neu starten. Hilft das nicht, den Datenordner sichern und Waldemar Bescheid geben."
            + "\n\nTechnische Meldung: \(fehler.localizedDescription)"
        a.addButton(withTitle: "Datenordner zeigen")
        a.addButton(withTitle: "Beenden")
        if a.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.activateFileViewerSelecting([ordner])
        }
        exit(1)
    }

    var body: some Scene {
        WindowGroup("CIF Spedition") {
            ContentView()
                // Datum und Zahlen immer deutsch (TT.MM.JJJJ), auch wenn der Mac auf Englisch steht
                .environment(\.locale, deLocale)
                .frame(minWidth: 1150, minHeight: 720)
                .onAppear {
                    // nötig, wenn die App direkt aus dem Swift-Paket gestartet wird
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                }
                .task { await UpdateDialog.beimStart() }
        }
        .modelContainer(container)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Nach Updates suchen …") {
                    Task { await UpdateDialog.pruefen(stumm: false) }
                }
            }
            AuftragBefehle()
        }

        // Ein Auftrag in einem eigenen Fenster (Doppelklick in der Liste) – die Liste dahinter bleibt, wie sie ist
        WindowGroup("Auftrag", id: AuftragFenster.kennung, for: PersistentIdentifier.self) { $id in
            AuftragFenster(id: id)
                .environment(\.locale, deLocale)
                .frame(minWidth: 940, minHeight: 560)
        }
        .modelContainer(container)
        .defaultSize(width: 1120, height: 840)

        Settings {
            EinstellungenView()
        }
    }
}

enum Bereich: String, CaseIterable, Identifiable, Hashable {
    case heute = "Heute"
    case auftraege = "Aufträge"
    case partner = "Kunden & Partner"
    case rechnungen = "Rechnungen"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .heute: "checklist"
        case .auftraege: "shippingbox"
        case .partner: "person.2"
        case .rechnungen: "doc.text"
        }
    }
}

/// Was die Auftragsliste als Nächstes tun soll (kommt aus der Menüleiste oder der Schnellsuche)
enum ListenBefehl: Equatable {
    case neu
    case importieren
    case zeigen(PersistentIdentifier, Date)
}

extension Notification.Name {
    static let cifNeuerAuftrag = Notification.Name("cifNeuerAuftrag")
    static let cifImport = Notification.Name("cifImport")
    static let cifSchnellsuche = Notification.Name("cifSchnellsuche")
    static let cifKundenImport = Notification.Name("cifKundenImport")
    static let cifLadestellenImport = Notification.Name("cifLadestellenImport")
    static let cifBCLesen = Notification.Name("cifBCLesen")
    static let cifAdressenBereinigen = Notification.Name("cifAdressenBereinigen")
}

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @State private var bereich: Bereich? = .heute
    @State private var auftragID: PersistentIdentifier?
    @State private var partnerID: PersistentIdentifier?
    @State private var rechnungID: PersistentIdentifier?
    /// Auftrag rechts ein- oder ausgeblendet (Heute und Aufträge)
    @AppStorage("wochenplanAuftragZeigen") private var auftragZeigen = true
    @State private var listenBefehl: ListenBefehl?
    @State private var schnellsuche = false
    @State private var werFragen = false
    /// Einstellung „Bedienung“: Aufträge in einem eigenen Fenster statt rechts neben der Liste öffnen
    @AppStorage(AuftragFenster.einstellung) private var imFenster = false

    /// Schritte aus vorhandenen Feldern ableiten (z. B. bei früher importierten Aufträgen)
    private func schritteNachziehen() {
        let alle = (try? context.fetch(FetchDescriptor<Auftrag>())) ?? []
        for a in alle {
            AuftragsImport.zielBereinigen(a)
            a.automatischeSchritte(von: "Import")
        }
        try? context.save()
    }

    /// Der Auftrag, der gerade rechts offen ist (für die Menüleiste)
    private var gewaehlterAuftrag: Auftrag? {
        guard bereich == .heute || bereich == .auftraege, let id = auftragID else { return nil }
        let a: Auftrag? = context.registeredModel(for: id)
        return a
    }

    var body: some View {
        NavigationSplitView {
            List(Bereich.allCases, selection: $bereich) { b in
                Label(b.rawValue, systemImage: b.symbol)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    MitarbeiterMenue()
                        .help("Wer arbeitet an diesem Mac? Der Name steht bei jedem erledigten Schritt.")
                    Text("C.I.F GmbH · Speditionssoftware").font(.caption2).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            }
        } detail: {
            detail
        }
        .toolbar {
            if bereich == .heute || bereich == .auftraege {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        withAnimation { auftragZeigen.toggle() }
                    } label: {
                        Label(auftragZeigen ? "Auftrag ausblenden" : "Auftrag einblenden", systemImage: "sidebar.right")
                    }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                    .help("Auftrag rechts aus- bzw. einblenden – dann hast du die ganze Breite (⌥⌘I)")
                }
            }
        }
        .focusedSceneValue(\.aktuellerAuftrag, gewaehlterAuftrag)
        .onReceive(NotificationCenter.default.publisher(for: .cifNeuerAuftrag)) { _ in
            bereich = .auftraege
            listenBefehl = .neu
        }
        .onReceive(NotificationCenter.default.publisher(for: .cifImport)) { _ in
            bereich = .auftraege
            listenBefehl = .importieren
        }
        .onReceive(NotificationCenter.default.publisher(for: .cifSchnellsuche)) { _ in
            schnellsuche = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .cifKundenImport)) { _ in
            bereich = .partner
            // erst nach dem Neuzeichnen, weil der Import mit der Dateiauswahl beginnt
            DispatchQueue.main.async { kundenImportieren() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .cifLadestellenImport)) { _ in
            bereich = .partner
            DispatchQueue.main.async { ladestellenImportieren() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .cifAdressenBereinigen)) { _ in
            adressenBereinigen()
        }
        .onReceive(NotificationCenter.default.publisher(for: .cifBCLesen)) { _ in
            Task { await buchungsnummernLesen() }
        }
        .sheet(isPresented: $schnellsuche) {
            Schnellsuche { a in
                bereich = .auftraege
                listenBefehl = .zeigen(a.persistentModelID, a.abholdatum)
            }
        }
        .sheet(isPresented: $werFragen) {
            MitarbeiterWahl()
        }
        .task {
            schritteNachziehen()
            Stammadressen.anlegenFallsNoetig(context)
            Kundennummern.vergeben(context)
            // einmal fragen, wer an diesem Mac arbeitet – danach steht der Name automatisch bei jedem Schritt
            if Team.aktuell.isEmpty && !Team.mitarbeiter.isEmpty { werFragen = true }
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch bereich ?? .heute {
        case .heute:
            // Aufgabenliste über die ganze Breite, Auftrag rechts als ausblendbare Seitenleiste
            mitAuftrag(HeuteView(auswahl: $auftragID))
        case .auftraege:
            // Auftragstabelle über die ganze Breite, Auftrag rechts als ausblendbare Seitenleiste
            mitAuftrag(AuftragListe(auswahl: $auftragID, befehl: $listenBefehl))
        case .partner:
            HSplitView {
                PartnerListe(auswahl: $partnerID)
                    .frame(minWidth: 300, idealWidth: 380, maxWidth: 560, maxHeight: .infinity)
                Group {
                    if let id = partnerID, let p: Partner = context.registeredModel(for: id) {
                        PartnerDetail(partner: p).id(id)
                    } else {
                        ContentUnavailableView("Kein Partner ausgewählt", systemImage: "person.2")
                    }
                }
                .frame(minWidth: 400, maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .rechnungen:
            HSplitView {
                RechnungListe(auswahl: $rechnungID)
                    .frame(minWidth: 280, idealWidth: 340, maxWidth: 480)
                Group {
                    if let id = rechnungID, let r: Rechnung = context.registeredModel(for: id) {
                        RechnungDetail(rechnung: r).id(id)
                    } else {
                        ContentUnavailableView("Keine Rechnung ausgewählt", systemImage: "doc.text",
                                               description: Text("Rechnungen erstellst du im Auftrag beim Schritt „Abgerechnet“."))
                    }
                }
                .frame(minWidth: 400, maxWidth: .infinity)
            }
        }
    }

    /// Kunden aus dem Kontakte-Export von sevDesk übernehmen (Menü „Ablage“)
    private func kundenImportieren() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Importieren"
        panel.message = "Die Kontakte-Datei aus sevDesk wählen (in sevDesk: Kontakte › Exportieren › CSV (Excel))."
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Downloads")
        guard panel.runModal() == .OK, let datei = panel.url else { return }
        let alert = NSAlert()
        alert.messageText = "Kunden aus sevDesk"
        alert.informativeText = AuftragsImport.kundenImportieren(aus: datei, in: context)
        alert.runModal()
    }

    /// Ladestellen, Leerdepots und Terminals aus einer CSV-Liste übernehmen (Menü „Ablage“)
    private func ladestellenImportieren() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Importieren"
        panel.message = "Die Gesamtliste wählen (CSV mit Kategorie, Name, Straße, PLZ, Ort …)."
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Downloads")
        guard panel.runModal() == .OK, let datei = panel.url else { return }
        let alert = NSAlert()
        alert.messageText = "Adressen importiert"
        alert.informativeText = AuftragsImport.gesamtlisteImportieren(aus: datei, in: context)
        alert.runModal()
    }

    /// Doppelte Ladestellen (gleiche Firma und Adresse wie ein Kunde oder Partner) zeigen und nach Rückfrage löschen
    private func adressenBereinigen() {
        let doppelte = AuftragsImport.doppelteAdressen(in: context)
        let alert = NSAlert()
        if doppelte.isEmpty {
            alert.messageText = "Keine doppelten Adressen gefunden"
            alert.informativeText = "Alles in Ordnung – es gibt keine Ladestellen, die nur eine Kopie eines Kunden oder Partners sind."
            alert.runModal()
            return
        }
        alert.alertStyle = .warning
        alert.messageText = "\(doppelte.count) doppelte Einträge löschen?"
        let namen = doppelte.prefix(15).map { "• \($0.name)" }.joined(separator: "\n")
        alert.informativeText = "Diese Ladestellen sind dieselbe Firma mit derselben Adresse wie ein Kunde oder Partner und hängen an keinem Auftrag. Der Kunde bzw. Partner bleibt erhalten.\n\n"
            + namen + (doppelte.count > 15 ? "\n… und \(doppelte.count - 15) weitere" : "")
        alert.addButton(withTitle: "Löschen")
        alert.addButton(withTitle: "Abbrechen")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        for p in doppelte { context.delete(p) }
        try? context.save()
    }

    /// Buchungsnummern aus den BC-Dateien in den Auftragsordnern lesen (Menü „Ablage“)
    private func buchungsnummernLesen() async {
        let text = await AuftragsImport.bcNummernLesen(in: context)
        let alert = NSAlert()
        alert.messageText = "Buchungsnummern gelesen"
        alert.informativeText = text
        alert.runModal()
    }

    /// Liste links, der gewählte Auftrag rechts
    private func mitAuftrag<Inhalt: View>(_ inhalt: Inhalt) -> some View {
        inhalt
            .inspector(isPresented: $auftragZeigen) {
                auftragDetail
                    .inspectorColumnWidth(min: 380, ideal: 480, max: 760)
            }
            .onChange(of: auftragID) {
                // im Fenster-Modus bleibt die Liste über die ganze Breite stehen
                if auftragID != nil && !imFenster { auftragZeigen = true }
            }
    }

    @ViewBuilder
    private var auftragDetail: some View {
        if let id = auftragID, let a: Auftrag = context.registeredModel(for: id) {
            AuftragDetail(auftrag: a).id(id)
        } else {
            ContentUnavailableView("Kein Auftrag ausgewählt", systemImage: "shippingbox",
                                   description: Text("Klicke auf einen Auftrag oder lege mit ⌘N einen neuen an. Ein Doppelklick öffnet den Auftrag in einem eigenen Fenster."))
        }
    }
}

// MARK: - Auftrag in einem eigenen Fenster

struct AuftragFenster: View {
    static let kennung = "auftrag"
    /// Schlüssel der Einstellung „Aufträge in einem eigenen Fenster öffnen“
    static let einstellung = "auftragImFenster"

    @Environment(\.modelContext) private var context
    let id: PersistentIdentifier?

    private var auftrag: Auftrag? {
        guard let id else { return nil }
        if let a: Auftrag = context.registeredModel(for: id) { return a }
        return context.model(for: id) as? Auftrag
    }

    var body: some View {
        if let a = auftrag, !a.isDeleted {
            AuftragDetail(auftrag: a, breit: true)
                .focusedSceneValue(\.aktuellerAuftrag, a)
        } else {
            ContentUnavailableView("Auftrag nicht mehr vorhanden", systemImage: "shippingbox",
                                   description: Text("Dieses Fenster kannst du schließen."))
        }
    }
}
