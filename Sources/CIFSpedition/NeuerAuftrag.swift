import SwiftUI
import SwiftData

// MARK: - Neuen Auftrag erfassen (⌘N)
//
// Das Wichtigste zuerst: Kunde, Ladedatum, Ladestelle, Containertyp, Bestimmungshafen.
// Die Auftragsnummer kommt gleich aus dem Monat des Ladedatums.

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

    private var mitContainer: Bool { transportart == .seeFCL }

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
            Text("Die Auftragsnummer richtet sich nach dem Monat des Ladedatums.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Abbrechen") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Auftrag anlegen") {
                    anlegen(NeuerAuftragDaten(
                        kunde: kunde, ladedatum: ladedatum, ladestelle: ladestelle,
                        containertyp: mitContainer ? containertyp : "", anzahl: anzahl,
                        bestimmungshafen: bestimmungshafen.trimmingCharacters(in: .whitespaces),
                        reederei: transportart == .lkw ? nil : reederei,
                        transportart: transportart, richtung: richtung))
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
