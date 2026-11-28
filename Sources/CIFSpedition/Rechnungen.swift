import SwiftUI
import SwiftData

struct RechnungListe: View {
    @Query(sort: \Rechnung.nummer, order: .reverse) private var rechnungen: [Rechnung]
    @Binding var auswahl: PersistentIdentifier?

    enum Filter: String, CaseIterable, Identifiable {
        case alle = "Alle", offen = "Offen", ueberfaellig = "Überfällig", bezahlt = "Bezahlt"
        var id: Self { self }
    }

    @State private var filter: Filter = .alle
    @State private var suche = ""

    private var gefiltert: [Rechnung] {
        rechnungen.filter { r in
            let passt: Bool
            switch filter {
            case .alle: passt = true
            case .offen: passt = !r.bezahlt && !r.storniert
            case .ueberfaellig: passt = r.ueberfaellig
            case .bezahlt: passt = r.bezahlt
            }
            return passt && (suche.isEmpty || [r.nummer, r.empfaengerName, r.auftragNummer, r.kundenReferenz]
                .joined(separator: " ").localizedCaseInsensitiveContains(suche))
        }
    }

    private var summeOffen: Double {
        rechnungen.filter { !$0.bezahlt && !$0.storniert }.reduce(0) { $0 + $1.brutto }
    }

    var body: some View {
        List(gefiltert, selection: $auswahl) { r in
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(r.nummer).font(.headline).monospacedDigit()
                    Spacer()
                    Text(r.brutto.euro).monospacedDigit()
                }
                HStack {
                    Text(r.empfaengerName).lineLimit(1)
                    Spacer()
                    if r.storniert {
                        StatusBadge(text: "Storniert", farbe: .red)
                    } else if r.bezahlt {
                        StatusBadge(text: "Bezahlt", farbe: .green)
                    } else {
                        StatusBadge(text: r.ueberfaellig ? "Überfällig" : "fällig \(r.faelligAm.deutsch)",
                                    farbe: r.ueberfaellig ? .red : .orange)
                    }
                }
                .font(.caption)
            }
            .padding(.vertical, 2)
        }
        .searchable(text: $suche, prompt: "Nummer, Kunde, Auftrag …")
        .navigationTitle("Rechnungen")
        .safeAreaInset(edge: .bottom) {
            Text("Offen gesamt: \(summeOffen.euro)")
                .font(.callout.bold())
                .frame(maxWidth: .infinity)
                .padding(8)
                .background(.bar)
        }
        .toolbar {
            ToolbarItem {
                Picker("Filter", selection: $filter) {
                    ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.menu)
            }
        }
    }
}

struct RechnungDetail: View {
    @Bindable var rechnung: Rechnung

    var body: some View {
        Form {
            Section("Rechnung") {
                LabeledContent("Rechnungsnummer", value: rechnung.nummer)
                LabeledContent("Rechnungsdatum", value: rechnung.datum.deutsch)
                LabeledContent("Leistungsdatum", value: rechnung.leistungsdatum.deutsch)
                DatePicker("Fällig am", selection: $rechnung.faelligAm, displayedComponents: .date)
                LabeledContent("Auftrag", value: rechnung.auftragNummer)
                if !rechnung.kundenReferenz.isEmpty {
                    LabeledContent("Ihre Referenz", value: rechnung.kundenReferenz)
                }
            }
            Section("Empfänger") {
                Text(rechnung.empfaengerAdresse).textSelection(.enabled)
                if !rechnung.empfaengerUstId.isEmpty {
                    LabeledContent("USt-IdNr.", value: rechnung.empfaengerUstId)
                }
            }
            Section("Positionen") {
                ForEach(rechnung.zeilen) { z in
                    HStack {
                        Text(z.bezeichnung)
                        Spacer()
                        Text("\(z.mwstSatz.zahl(0)) %").foregroundStyle(.secondary)
                        Text(z.netto.euro).monospacedDigit().frame(width: 110, alignment: .trailing)
                    }
                }
                LabeledContent("Netto", value: rechnung.netto.euro)
                ForEach(rechnung.mwstNachSatz, id: \.satz) { m in
                    LabeledContent("MwSt \(m.satz.zahl(0)) %", value: m.betrag.euro)
                }
                LabeledContent("Gesamtbetrag") {
                    Text(rechnung.brutto.euro).bold()
                }
            }
            Section("Zahlung") {
                Toggle("Bezahlt", isOn: Binding(
                    get: { rechnung.bezahlt },
                    set: { neu in
                        rechnung.bezahlt = neu
                        rechnung.bezahltAm = neu ? Date() : nil
                        rechnung.auftrag?.setzeSchritt("bezahlt", erledigt: neu, notiz: neu ? rechnung.nummer : nil)
                    }
                ))
                if let am = rechnung.bezahltAm {
                    LabeledContent("Bezahlt am", value: am.deutsch)
                }
                Toggle("Storniert", isOn: $rechnung.storniert)
            }
            Section("Hinweis auf der Rechnung") {
                TextEditor(text: $rechnung.notiz).frame(minHeight: 60)
            }
            Section {
                Button {
                    let name = "Rechnung_\(rechnung.nummer).pdf"
                    PDFExport.speichern(RechnungDokument(rechnung: rechnung, firma: .aktuell),
                                        dateiname: name,
                                        ziel: AuftragsOrdner.dokumentZiel(rechnung.auftrag, unterordner: "6)",
                                                                          dateiname: name))
                } label: {
                    Label("Rechnung als PDF", systemImage: "arrow.down.doc")
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(rechnung.nummer)
    }
}
