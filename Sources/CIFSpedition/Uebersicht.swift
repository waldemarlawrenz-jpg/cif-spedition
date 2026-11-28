import SwiftUI
import SwiftData

// Die Startseite „Heute“ steht in Heute.swift. Hier: Kennzahl-Kachel und Beispieldaten.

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
