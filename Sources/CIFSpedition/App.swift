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
    @State private var spalten: NavigationSplitViewVisibility = .all

    /// Schritte aus vorhandenen Feldern ableiten (z. B. bei früher importierten Aufträgen)
    private func schritteNachziehen() {
        let alle = (try? context.fetch(FetchDescriptor<Auftrag>())) ?? []
        for a in alle { a.automatischeSchritte(von: "Import") }
        try? context.save()
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $spalten) {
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
        } content: {
            switch bereich ?? .auftraege {
            case .uebersicht:
                UebersichtView(oeffneAuftrag: { a in
                    bereich = .auftraege
                    auftragID = a.persistentModelID
                })
                .navigationSplitViewColumnWidth(min: 500, ideal: 700)
            case .auftraege:
                AuftragListe(auswahl: $auftragID)
                    .navigationSplitViewColumnWidth(min: 280, ideal: 340)
            case .wochenplan:
                WochenplanView(auswahl: $auftragID)
                    .navigationSplitViewColumnWidth(min: 520, ideal: 760)
            case .partner:
                PartnerListe(auswahl: $partnerID)
                    .navigationSplitViewColumnWidth(min: 260, ideal: 300)
            case .rechnungen:
                RechnungListe(auswahl: $rechnungID)
                    .navigationSplitViewColumnWidth(min: 280, ideal: 340)
            }
        } detail: {
            switch bereich ?? .auftraege {
            case .uebersicht:
                ContentUnavailableView("Übersicht", systemImage: "square.grid.2x2",
                                       description: Text("Wähle links einen Bereich oder klicke auf eine Abholung."))
            case .auftraege, .wochenplan:
                if let id = auftragID, let a: Auftrag = context.registeredModel(for: id) {
                    AuftragDetail(auftrag: a).id(id)
                } else {
                    ContentUnavailableView("Kein Auftrag ausgewählt", systemImage: "shippingbox",
                                           description: Text("Mit + legst du einen neuen Auftrag an."))
                }
            case .partner:
                if let id = partnerID, let p: Partner = context.registeredModel(for: id) {
                    PartnerDetail(partner: p).id(id)
                } else {
                    ContentUnavailableView("Kein Partner ausgewählt", systemImage: "person.2")
                }
            case .rechnungen:
                if let id = rechnungID, let r: Rechnung = context.registeredModel(for: id) {
                    RechnungDetail(rechnung: r).id(id)
                } else {
                    ContentUnavailableView("Keine Rechnung ausgewählt", systemImage: "doc.text",
                                           description: Text("Rechnungen erstellst du im Auftrag unter „Dokumente“."))
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    withAnimation { spalten = spalten == .detailOnly ? .all : .detailOnly }
                } label: {
                    Label(spalten == .detailOnly ? "Listen einblenden" : "Nur Auftrag zeigen",
                          systemImage: spalten == .detailOnly ? "sidebar.left" : "rectangle.inset.filled")
                }
                .keyboardShortcut("l", modifiers: [.command, .option])
                .help("Liste und Seitenleiste aus- bzw. einblenden (⌥⌘L)")
            }
        }
        .task { schritteNachziehen() }
    }
}
