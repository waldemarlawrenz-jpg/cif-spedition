import SwiftUI
import SwiftData

// MARK: - Neuen Auftrag erfassen (⌘N)
//
// Das Wichtigste zuerst: Kunde, Ladedatum, Ladestelle, Containertyp, Bestimmungshafen.
// Die Auftragsnummer kommt gleich aus dem Monat des Ladedatums.
// Sobald der Kunde gewählt ist, schlägt die App Ladestelle, Reederei, Container und Ziel
// aus seinem letzten Auftrag vor – die meisten Kunden verschiffen immer gleich.

struct NeuerAuftragDaten {
    var kunde: Partner?
    var ladedatum: Date
    var ladestelle: Partner?
    var containertyp: String
    var anzahl: Int
    var bestimmungshafen: String
    var reederei: Partner?
    var transportart: Transportart
    var richtung: Richtung
    /// Wie viele gleiche Aufträge (fortlaufende Nummern)
    var auftragsAnzahl: Int = 1
}

struct NeuerAuftragSheet: View {
    @Environment(\.dismiss) private var dismiss
    var anlegen: (NeuerAuftragDaten) -> Void

    @State private var kunde: Partner?
    @State private var ladedatum = Calendar.current.startOfDay(for: Date())
    @State private var ladestelle: Partner?
    @State private var containertyp = ""
    @State private var anzahl = 1
    @State private var bestimmungshafen = ""
    @State private var reederei: Partner?
    @State private var transportart: Transportart = .seeFCL
    @State private var richtung: Richtung = .ausfuhr
    @State private var auftragsAnzahl = 1
    /// Auftragsnummer, aus der die Vorschläge stammen (leer = nichts vorgeschlagen)
    @State private var vorschlagAus = ""

    private var mitContainer: Bool { transportart == .seeFCL }

    /// Leere Felder aus dem letzten Auftrag dieses Kunden (gleiche Transportart) füllen
    private func vorschlagen() {
        // frühere Vorschläge (z. B. vom vorher gewählten Kunden) zurücknehmen
        if !vorschlagAus.isEmpty { vorschlagLeeren() }
        guard let k = kunde else { return }
        let letzter = (k.auftraegeAlsKunde ?? [])
            .filter { $0.transportart == transportart && $0.status != .storniert }
            .max { $0.abholdatum < $1.abholdatum }
        guard let l = letzter else { return }
        var uebernommen = false
        if ladestelle == nil, let s = l.ladestelle {
            ladestelle = s
            uebernommen = true
        }
        if reederei == nil, transportart != .lkw, let r = l.frachtfuehrer {
            reederei = r
            uebernommen = true
        }
        if mitContainer, containertyp.isEmpty, Containertypen.alle.contains(l.containertyp) {
            containertyp = l.containertyp
            anzahl = max(1, l.containerAnzahl)
            uebernommen = true
        }
        if bestimmungshafen.isEmpty, !l.zielort.isEmpty {
            bestimmungshafen = l.zielort
            uebernommen = true
        }
        vorschlagAus = uebernommen ? l.nummer : ""
    }

    private func vorschlagLeeren() {
        ladestelle = nil
        reederei = nil
        containertyp = ""
        anzahl = 1
        bestimmungshafen = ""
        vorschlagAus = ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Neuer Auftrag").font(.title2.bold())
            Form {
                Picker("Art", selection: $transportart) {
                    Text("See FCL").tag(Transportart.seeFCL)
                    Text("See LCL").tag(Transportart.seeLCL)
                    Text("LKW").tag(Transportart.lkw)
                    Text("Luft").tag(Transportart.luft)
                }
                .pickerStyle(.segmented)
                Picker("Richtung", selection: $richtung) {
                    ForEach(Richtung.allCases) { r in
                        Text(r.rawValue).tag(r)
                    }
                }
                .pickerStyle(.segmented)
                LabeledContent("1. Kunde") { KundenWahl(auswahl: $kunde) }
                DatePicker("2. Ladedatum", selection: $ladedatum, displayedComponents: .date)
                LabeledContent("3. Ladestelle") {
                    AdressWahl(rolle: .ladestelle, auswahl: $ladestelle, zusatz: kunde)
                }
                if mitContainer {
                    LabeledContent("Containertyp") {
                        HStack(spacing: 6) {
                            Picker("Containertyp", selection: $containertyp) {
                                Text("– später –").tag("")
                                ForEach(Containertypen.alle, id: \.self) { t in
                                    Text(t).tag(t)
                                }
                            }
                            .labelsHidden()
                            .fixedSize()
                            Text("\(anzahl) ×").monospacedDigit()
                            Stepper("Anzahl", value: $anzahl, in: 1...99)
                                .labelsHidden()
                        }
                    }
                }
                TextField(transportart == .lkw ? "Zielort" : "Bestimmungshafen", text: $bestimmungshafen)
                if transportart != .lkw {
                    LabeledContent(transportart == .luft ? "Airline" : "Reederei") {
                        AdressWahl(rolle: .frachtfuehrer, auswahl: $reederei, weitereRollen: [.agent, .sonstige])
                    }
                }
            }
            .formStyle(.grouped)
            .onChange(of: kunde?.persistentModelID) { vorschlagen() }
            .onChange(of: transportart) { vorschlagen() }
            if !vorschlagAus.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "wand.and.stars").foregroundStyle(Color.accentColor)
                    Text("Ladestelle, Reederei, Container und Ziel aus dem letzten Auftrag \(vorschlagAus) vorgeschlagen – bitte kurz prüfen.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button("Leeren") { vorschlagLeeren() }
                        .controlSize(.small)
                }
                .padding(.horizontal, 4)
            }
            HStack(spacing: 8) {
                Text("Anzahl Aufträge")
                Text("\(auftragsAnzahl)")
                    .font(.headline)
                    .monospacedDigit()
                    .frame(minWidth: 22)
                Stepper("Anzahl Aufträge", value: $auftragsAnzahl, in: 1...30)
                    .labelsHidden()
                Text(auftragsAnzahl == 1 ? "" : "gleiche Aufträge mit fortlaufenden Nummern")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)
            Text("Die Auftragsnummer richtet sich nach dem Monat des Ladedatums.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Abbrechen") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(auftragsAnzahl == 1 ? "Auftrag anlegen" : "\(auftragsAnzahl) Aufträge anlegen") {
                    anlegen(NeuerAuftragDaten(
                        kunde: kunde, ladedatum: ladedatum, ladestelle: ladestelle,
                        containertyp: mitContainer ? containertyp : "", anzahl: anzahl,
                        bestimmungshafen: bestimmungshafen.trimmingCharacters(in: .whitespaces),
                        reederei: transportart == .lkw ? nil : reederei,
                        transportart: transportart, richtung: richtung,
                        auftragsAnzahl: auftragsAnzahl))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(kunde == nil)
            }
        }
        .padding(20)
        .frame(width: 560)
    }
}
