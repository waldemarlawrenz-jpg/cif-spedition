import SwiftUI
import SwiftData

struct UebersichtView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Auftrag.abholdatum) private var auftraege: [Auftrag]
    @Query private var rechnungen: [Rechnung]
    @Query private var partner: [Partner]
    var oeffneAuftrag: (Auftrag) -> Void

    private var offeneAuftraege: [Auftrag] { auftraege.filter { $0.status.istOffen } }
    private var unterwegs: Int { auftraege.filter { $0.status == .geladen }.count }
    private var offeneRechnungen: [Rechnung] { rechnungen.filter { !$0.bezahlt && !$0.storniert } }
    private var ueberfaellig: [Rechnung] { rechnungen.filter(\.ueberfaellig) }

    private var margeMonat: Double {
        auftraege
            .filter { $0.status != .storniert && Calendar.current.isDate($0.datum, equalTo: Date(), toGranularity: .month) }
            .reduce(0) { $0 + $1.marge }
    }

    private var naechsteAbholungen: [Auftrag] {
        let heute = Calendar.current.startOfDay(for: Date())
        return offeneAuftraege.filter { $0.abholdatum >= heute }.prefix(10).map { $0 }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Übersicht").font(.largeTitle.bold())

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 14)], spacing: 14) {
                    Kachel(titel: "Offene Aufträge", wert: "\(offeneAuftraege.count)", symbol: "shippingbox", farbe: .blue)
                    Kachel(titel: "Geladen", wert: "\(unterwegs)", symbol: "truck.box", farbe: .orange)
                    Kachel(titel: "Offene Rechnungen",
                           wert: offeneRechnungen.reduce(0) { $0 + $1.brutto }.euro,
                           symbol: "eurosign.circle", farbe: .teal)
                    Kachel(titel: "Überfällig", wert: "\(ueberfaellig.count)",
                           symbol: "exclamationmark.triangle", farbe: ueberfaellig.isEmpty ? .gray : .red)
                    Kachel(titel: "Marge diesen Monat", wert: margeMonat.euro,
                           symbol: "chart.line.uptrend.xyaxis", farbe: margeMonat < 0 ? .red : .green)
                }

                Text("Nächste Abholungen").font(.title2.bold())
                if naechsteAbholungen.isEmpty {
                    Text("Keine anstehenden Abholungen.").foregroundStyle(.secondary)
                }
                ForEach(naechsteAbholungen) { a in
                    Button { oeffneAuftrag(a) } label: {
                        HStack {
                            Text(a.abholdatum.deutsch).monospacedDigit().frame(width: 90, alignment: .leading)
                            Text(a.nummer).monospacedDigit().bold()
                            Text(a.kunde?.name ?? "–")
                            Text(a.route).foregroundStyle(.secondary)
                            Spacer()
                            StatusBadge(text: a.status.rawValue, farbe: a.status.farbe)
                        }
                        .padding(10)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }

                if auftraege.isEmpty && partner.isEmpty {
                    GroupBox {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Noch keine Daten vorhanden.").bold()
                            Text("Zum Ausprobieren kannst du Beispieldaten laden. Vorher in den Einstellungen (⌘ ,) den iCloud-Basisordner wählen, wenn auch Ordner angelegt werden sollen.")
                                .foregroundStyle(.secondary)
                            Button("Beispieldaten laden") { BeispielDaten.erzeugen(in: context) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                    }
                }
            }
            .padding(24)
        }
    }
}

struct Kachel: View {
    let titel: String
    let wert: String
    let symbol: String
    let farbe: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(titel, systemImage: symbol)
                .font(.callout)
                .foregroundStyle(farbe)
            Text(wert)
                .font(.title.bold())
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(farbe.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }
}

enum BeispielDaten {
    static func erzeugen(in context: ModelContext) {
        let kunde = Partner(name: "Muster Maschinenbau GmbH", rolle: .kunde)
        kunde.strasse = "Industriestraße 12"
        kunde.plz = "28197"
        kunde.ort = "Bremen"
        kunde.ansprechpartner = "Frau Beispiel"
        kunde.email = "einkauf@example.com"
        kunde.ustId = "DE000000000"

        let reederei = Partner(name: "Beispiel-Reederei", rolle: .frachtfuehrer)
        reederei.ort = "Hamburg"

        let lkw = Partner(name: "Nordsee Transporte", rolle: .frachtfuehrer)
        lkw.ort = "Bremerhaven"

        [kunde, reederei, lkw].forEach { context.insert($0) }

        let a = Auftrag(nummer: Nummernkreis.naechsteAuftragsnummer(vorhandene: []))
        context.insert(a)
        a.kunde = kunde
        a.frachtfuehrer = reederei
        a.transportart = .seeFCL
        a.incoterm = "CFR"
        a.kundenReferenz = "PO-4711"
        a.status = .gebuchtReeder
        a.absender = kunde.adresseMehrzeilig
        a.empfaenger = "Exemplo Lda.\nRua Exemplo 1\nLuanda\nAngola"
        a.abholort = "Bremerhaven"
        a.zielort = "Luanda"
        a.abholdatum = Calendar.current.date(byAdding: .day, value: 3, to: Date()) ?? Date()
        a.zustelldatum = Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()
        a.warenbeschreibung = "Ersatzteile für Baumaschinen"

        let p = Packstueck()
        context.insert(p)
        p.auftrag = a
        p.anzahl = 1
        p.art = "Container 40' HC"
        p.inhalt = "Ersatzteile"
        p.gewichtKg = 18_500
        p.laengeCm = 1203
        p.breiteCm = 235
        p.hoeheCm = 269

        for (text, ek, vk, mwst) in [("Vorlauf Bremen–Bremerhaven", 280.0, 380.0, 0.0),
                                     ("Seefracht Bremerhaven–Luanda", 3200.0, 3750.0, 0.0),
                                     ("THC Bremerhaven", 290.0, 320.0, 0.0),
                                     ("B/L-Gebühr / Dokumentation", 60.0, 95.0, 0.0)] {
            let k = Kostenposition(bezeichnung: text)
            context.insert(k)
            k.auftrag = a
            k.einkauf = ek
            k.verkauf = vk
            k.mwstSatz = mwst
        }
        AuftragsOrdner.anlegenOderAktualisieren(a)
        try? context.save()
    }
}
