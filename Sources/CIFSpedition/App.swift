import SwiftUI
import SwiftData
import AppKit

@main
struct CIFSpeditionApp: App {
    let container: ModelContainer

    init() {
        do {
            let ordner = URL.applicationSupportDirectory
                .appending(path: "CIFSpedition", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
            let config = ModelConfiguration(url: ordner.appending(path: "Daten.store"))
            container = try ModelContainer(
                for: Partner.self, Auftrag.self, Packstueck.self, Kostenposition.self, Rechnung.self,
                configurations: config
            )
        } catch {
            fatalError("Datenbank konnte nicht geöffnet werden: \(error)")
        }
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
        }

        Settings {
            EinstellungenView()
        }
    }
}

enum Bereich: String, CaseIterable, Identifiable, Hashable {
    case uebersicht = "Übersicht"
    case auftraege = "Aufträge"
    case wochenplan = "Wochenplan"
    case partner = "Kunden & Partner"
    case rechnungen = "Rechnungen"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .uebersicht: "square.grid.2x2"
        case .auftraege: "shippingbox"
        case .wochenplan: "calendar"
        case .partner: "person.2"
        case .rechnungen: "doc.text"
        }
    }
}

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @State private var bereich: Bereich? = .auftraege
    @State private var auftragID: PersistentIdentifier?
    @State private var partnerID: PersistentIdentifier?
    @State private var rechnungID: PersistentIdentifier?
    /// Wochenplan: Auftrag rechts ein- oder ausgeblendet
    @AppStorage("wochenplanAuftragZeigen") private var auftragZeigen = true

    /// Schritte aus vorhandenen Feldern ableiten (z. B. bei früher importierten Aufträgen)
    private func schritteNachziehen() {
        let alle = (try? context.fetch(FetchDescriptor<Auftrag>())) ?? []
        for a in alle {
            AuftragsImport.zielBereinigen(a)
            a.automatischeSchritte(von: "Import")
        }
        try? context.save()
    }

    var body: some View {
        NavigationSplitView {
            List(Bereich.allCases, selection: $bereich) { b in
                Label(b.rawValue, systemImage: b.symbol)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("C.I.F GmbH").font(.caption.bold())
                    Text("Speditionssoftware · Prototyp").font(.caption2).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            }
        } detail: {
            switch bereich ?? .auftraege {
            case .uebersicht:
                UebersichtView(oeffneAuftrag: { a in
                    bereich = .auftraege
                    auftragID = a.persistentModelID
                })
            case .auftraege:
                // Auftragstabelle über die ganze Breite, Auftrag rechts als ausblendbare Seitenleiste
                AuftragListe(auswahl: $auftragID)
                    .inspector(isPresented: $auftragZeigen) {
                        auftragDetail
                            .inspectorColumnWidth(min: 380, ideal: 480, max: 760)
                    }
                    .onChange(of: auftragID) {
                        if auftragID != nil { auftragZeigen = true }
                    }
            case .wochenplan:
                // Wochenplan über die ganze Breite, Auftrag rechts als ausblendbare Seitenleiste
                WochenplanView(auswahl: $auftragID)
                    .inspector(isPresented: $auftragZeigen) {
                        auftragDetail
                            .inspectorColumnWidth(min: 380, ideal: 480, max: 760)
                    }
                    .onChange(of: auftragID) {
                        if auftragID != nil { auftragZeigen = true }
                    }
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
                                                   description: Text("Rechnungen erstellst du im Auftrag unter „Dokumente“."))
                        }
                    }
                    .frame(minWidth: 400, maxWidth: .infinity)
                }
            }
        }
        .toolbar {
            if bereich == .wochenplan || bereich == .auftraege {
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
        .task {
            schritteNachziehen()
            Stammadressen.anlegenFallsNoetig(context)
            Kundennummern.vergeben(context)
        }
    }

    @ViewBuilder
    private var auftragDetail: some View {
        if let id = auftragID, let a: Auftrag = context.registeredModel(for: id) {
            AuftragDetail(auftrag: a).id(id)
        } else {
            ContentUnavailableView("Kein Auftrag ausgewählt", systemImage: "shippingbox",
                                   description: Text("Klicke auf einen Auftrag oder lege mit + einen neuen an."))
        }
    }
}
