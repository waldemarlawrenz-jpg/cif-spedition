import SwiftUI
import SwiftData

// MARK: - Menüleiste, Schnellsuche und „Wer arbeitet an diesem Mac?“
//
// Alles, was man mit einem Auftrag tun kann, steht auch oben in der Menüleiste –
// dort sieht man die Tastenkürzel und findet Funktionen, ohne sie erklärt zu bekommen.

private struct AktuellerAuftragKey: FocusedValueKey {
    typealias Value = Auftrag
}

extension FocusedValues {
    /// Der Auftrag, der gerade rechts geöffnet ist
    var aktuellerAuftrag: Auftrag? {
        get { self[AktuellerAuftragKey.self] }
        set { self[AktuellerAuftragKey.self] = newValue }
    }
}

struct AuftragBefehle: Commands {
    @FocusedValue(\.aktuellerAuftrag) private var auftrag

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Neuer Auftrag …") {
                NotificationCenter.default.post(name: .cifNeuerAuftrag, object: nil)
            }
            .keyboardShortcut("n", modifiers: .command)
            Button("Auftrag suchen …") {
                NotificationCenter.default.post(name: .cifSchnellsuche, object: nil)
            }
            .keyboardShortcut("k", modifiers: .command)
            Divider()
            Button("Bestehende Aufträge importieren …") {
                NotificationCenter.default.post(name: .cifImport, object: nil)
            }
            Button("Kunden aus sevDesk importieren …") {
                NotificationCenter.default.post(name: .cifKundenImport, object: nil)
            }
            Button("Alle Adressen aus Liste importieren …") {
                NotificationCenter.default.post(name: .cifLadestellenImport, object: nil)
            }
            Button("Doppelte Adressen bereinigen …") {
                NotificationCenter.default.post(name: .cifAdressenBereinigen, object: nil)
            }
            Button("Buchungsnummern aus BC-Dateien lesen") {
                NotificationCenter.default.post(name: .cifBCLesen, object: nil)
            }
        }
        CommandMenu("Auftrag") {
            if let a = auftrag {
                AuftragMenue(auftrag: a)
            } else {
                Text("Kein Auftrag ausgewählt")
            }
        }
    }
}

/// Inhalt des Menüs „Auftrag“ für den gerade geöffneten Auftrag
private struct AuftragMenue: View {
    let auftrag: Auftrag

    var body: some View {
        let naechster = auftrag.status.istOffen ? auftrag.naechsterSchritt : nil
        Button(naechster.map { "Erledigt: \($0.titel)" } ?? "Alle Schritte erledigt") {
            if let n = naechster { auftrag.setzeSchritt(n.id, erledigt: true) }
        }
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(naechster == nil)
        Divider()
        Button("Auftragsbestätigung an Kunden …") { AuftragsMail.kunde(auftrag) }
        if auftrag.halblauf && auftrag.transportart != .lkw {
            Button("Transportauftrag Hinlauf …") { AuftragsMail.trucker(auftrag, lauf: .hin) }
            Button("Transportauftrag Rücklauf …") { AuftragsMail.trucker(auftrag, lauf: .rueck) }
        } else {
            Button("Transportauftrag an Trucker …") { AuftragsMail.trucker(auftrag, lauf: .rund) }
        }
        Divider()
        Button("Ordner im Finder öffnen") { AuftragsOrdner.oeffnen(auftrag) }
            .disabled(auftrag.ordnerPfad.isEmpty)
        Divider()
        if auftrag.status == .storniert || auftrag.status == .archiviert {
            Button("Wieder öffnen") { auftrag.wiederOeffnen() }
        } else {
            Button("Archivieren") { auftrag.status = .archiviert }
            Button("Stornieren …") { Storno.fragen([auftrag]) }
        }
    }
}

// MARK: - Schnellsuche (⌘K): Nummer, Container oder Kunde tippen, Enter öffnet den Auftrag

extension Auftrag {
    /// Alles, wonach man einen Auftrag suchen kann, in einem Text
    var suchtext: String {
        let kundennummer = (kunde?.kundennummer ?? 0) > 0 ? String(kunde?.kundennummer ?? 0) : ""
        let teile: [String] = [
            nummer, kunde?.name ?? "", abholort, zielort, kundenReferenz,
            blNummer, containerNummer, bookingNummer, zNummer, trucker?.name ?? "",
            trucker2?.name ?? "", schiff, containertyp, frachtfuehrer?.name ?? "",
            ladestelle?.name ?? "", abgangshafen, agent?.name ?? "", agentReferenz, kundennummer
        ]
        return teile.joined(separator: " ")
    }
}

struct Schnellsuche: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Auftrag.nummer, order: .reverse) private var auftraege: [Auftrag]
    @State private var text = ""
    @FocusState private var imFeld: Bool
    var oeffnen: (Auftrag) -> Void

    private var treffer: [Auftrag] {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return [] }
        var ergebnis: [Auftrag] = []
        for a in auftraege where a.suchtext.localizedCaseInsensitiveContains(t) {
            ergebnis.append(a)
            if ergebnis.count == 8 { break }
        }
        return ergebnis
    }

    private func waehle(_ a: Auftrag) {
        oeffnen(a)
        dismiss()
    }

    var body: some View {
        let liste = treffer
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Nummer, Kunde, Container, BC, Schiff …", text: $text)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($imFeld)
                    .onSubmit {
                        if let erster = liste.first { waehle(erster) }
                    }
            }
            Divider()
            if liste.isEmpty {
                Text(text.isEmpty ? "Tippen, um einen Auftrag zu finden." : "Keine Treffer.")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            }
            ForEach(liste) { a in
                Button {
                    waehle(a)
                } label: {
                    HStack(spacing: 8) {
                        Text(a.nummer).fontWeight(.semibold).monospacedDigit()
                        Text(a.kunde?.name ?? "Kein Kunde").lineLimit(1)
                        Text(a.kurzzeile).foregroundStyle(.secondary).lineLimit(1)
                        Spacer(minLength: 6)
                        StatusBadge(text: a.statusText, farbe: a.status.farbe)
                    }
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            HStack {
                Text("↩ öffnet den ersten Treffer")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Schließen") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: 600)
        .onAppear { imFeld = true }
    }
}

// MARK: - Wer arbeitet an diesem Mac?

/// Wird beim ersten Start einmal gefragt – danach steht der Name automatisch bei jedem erledigten Schritt
struct MitarbeiterWahl: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Team.aktuellSchluessel) private var ich = ""
    @AppStorage(Einstellung.mitarbeiter.rawValue) private var teamText = Einstellung.mitarbeiter.standard

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.crop.circle")
                .font(.system(size: 44))
                .foregroundStyle(Color.accentColor)
            Text("Wer arbeitet an diesem Mac?").font(.title2.bold())
            Text("Dein Name steht dann automatisch bei jedem Schritt, den du erledigst. Ändern kannst du ihn jederzeit unten links.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Team.liste(teamText), id: \.self) { name in
                Button {
                    ich = name
                    dismiss()
                } label: {
                    Text(name).frame(maxWidth: .infinity)
                }
                .controlSize(.large)
            }
            Button("Später") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(24)
        .frame(width: 340)
    }
}

/// Kleines Menü mit dem aktuellen Mitarbeiter (unten links und im Schritt „Als Nächstes“)
struct MitarbeiterMenue: View {
    /// z. B. "als " → „als Viktor“
    var vorsatz = ""
    @AppStorage(Team.aktuellSchluessel) private var ich = ""
    @AppStorage(Einstellung.mitarbeiter.rawValue) private var teamText = Einstellung.mitarbeiter.standard

    var body: some View {
        Menu {
            ForEach(Team.liste(teamText), id: \.self) { name in
                Button {
                    ich = name
                } label: {
                    if name == ich {
                        Label(name, systemImage: "checkmark")
                    } else {
                        Text(name)
                    }
                }
            }
        } label: {
            Label(ich.isEmpty ? "Wer bist du?" : vorsatz + ich, systemImage: "person.crop.circle")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }
}
