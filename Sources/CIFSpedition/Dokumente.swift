import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - PDF-Export (A4, eine Seite)

@MainActor
enum PDFExport {
    static var a4: CGSize { a4Format }

    /// Speichert das Dokument als PDF. Ist „ziel“ gesetzt (Auftragsordner), wird direkt dort gespeichert,
    /// sonst fragt ein Sichern-Dialog nach dem Speicherort. Danach wird das PDF geöffnet.
    static func speichern<V: View>(_ dokument: V, dateiname: String, ziel: URL? = nil) {
        var url = ziel
        if url == nil {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.pdf]
            panel.nameFieldStringValue = dateiname
            guard panel.runModal() == .OK, let gewaehlt = panel.url else { return }
            url = gewaehlt
        }
        guard let url else { return }

        let renderer = ImageRenderer(content: dokument.frame(width: a4.width, height: a4.height))
        renderer.proposedSize = ProposedViewSize(a4)
        renderer.render { _, zeichnen in
            var box = CGRect(origin: .zero, size: a4)
            guard let pdf = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
            pdf.beginPDFPage(nil)
            zeichnen(pdf)
            pdf.endPDFPage()
            pdf.closePDF()
        }
        NSWorkspace.shared.open(url)
    }
}

// MARK: - Bausteine

let a4Format = CGSize(width: 595, height: 842)
private let cifBlau = Color(red: 0.05, green: 0.22, blue: 0.45)

struct DokumentRahmen<Inhalt: View>: View {
    let titel: String
    let nummer: String
    let datum: Date
    let firma: Firma
    @ViewBuilder let inhalt: Inhalt

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(firma.name).font(.system(size: 17, weight: .bold)).foregroundStyle(cifBlau)
                    Text(firma.zusatz).font(.system(size: 8.5))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    ForEach([firma.strasse, firma.plzOrt, firma.telefon, firma.email, firma.web]
                        .filter { !$0.isEmpty }, id: \.self) { Text($0) }
                }
                .font(.system(size: 7.5))
            }
            Rectangle().fill(cifBlau).frame(height: 1.5)
            HStack(alignment: .firstTextBaseline) {
                Text(titel).font(.system(size: 14, weight: .semibold))
                Spacer()
                Text("Nr. \(nummer)   ·   \(datum.deutsch)").font(.system(size: 9))
            }
            inhalt
            Spacer(minLength: 0)
            Rectangle().fill(Color.gray.opacity(0.5)).frame(height: 0.5)
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(firma.name)
                    if !firma.handelsregister.isEmpty { Text(firma.handelsregister) }
                    if !firma.geschaeftsfuehrer.isEmpty { Text("Geschäftsführer: \(firma.geschaeftsfuehrer)") }
                }
                Spacer()
                VStack(alignment: .leading, spacing: 1) {
                    if !firma.ustId.isEmpty { Text("USt-IdNr.: \(firma.ustId)") }
                    Text("Es gelten die ADSp in der jeweils neuesten Fassung.")
                }
                Spacer()
                VStack(alignment: .leading, spacing: 1) {
                    if !firma.bank.isEmpty { Text(firma.bank) }
                    if !firma.iban.isEmpty { Text("IBAN: \(firma.iban)") }
                    if !firma.bic.isEmpty { Text("BIC: \(firma.bic)") }
                }
            }
            .font(.system(size: 6.5))
            .foregroundStyle(Color.gray)
        }
        .font(.system(size: 9))
        .padding(36)
        .frame(width: a4Format.width, height: a4Format.height, alignment: .topLeading)
        .background(Color.white)
        .foregroundStyle(Color.black)
        .environment(\.colorScheme, .light)
    }
}

struct Feld: View {
    var nr: String? = nil
    let titel: String
    let wert: String
    var minHoehe: CGFloat = 52

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                if let nr { Text(nr).bold() }
                Text(titel)
            }
            .font(.system(size: 6.5))
            .foregroundStyle(Color.gray)
            Text(wert.isEmpty ? " " : wert).font(.system(size: 9))
        }
        .frame(maxWidth: .infinity, minHeight: minHoehe, alignment: .topLeading)
        .padding(5)
        .overlay(Rectangle().stroke(Color.black.opacity(0.6), lineWidth: 0.5))
    }
}

struct PackstueckTabelle: View {
    let auftrag: Auftrag
    var mitMassen = true

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 4) {
            GridRow {
                Text("Anzahl"); Text("Art"); Text("Inhalt / Markierung")
                if mitMassen { Text("Maße (cm)") }
                Text("Gewicht kg").gridColumnAlignment(.trailing)
                Text("m³").gridColumnAlignment(.trailing)
            }
            .font(.system(size: 7.5, weight: .semibold))
            Divider().gridCellUnsizedAxes(.horizontal)
            ForEach(auftrag.packstueckeSortiert) { p in
                GridRow {
                    Text("\(p.anzahl)")
                    Text(p.art)
                    Text([p.inhalt, p.markierung].filter { !$0.isEmpty }.joined(separator: " · "))
                    if mitMassen {
                        Text("\(p.laengeCm.zahl(0)) × \(p.breiteCm.zahl(0)) × \(p.hoeheCm.zahl(0))")
                    }
                    Text(p.gewichtGesamt.zahl(1))
                    Text(p.volumenM3.zahl(3))
                }
            }
            Divider().gridCellUnsizedAxes(.horizontal)
            GridRow {
                Text("\(auftrag.gesamtAnzahl)").bold()
                Text("Gesamt").bold()
                Text("")
                if mitMassen { Text("") }
                Text(auftrag.gesamtGewicht.zahl(1)).bold()
                Text(auftrag.gesamtVolumen.zahl(3)).bold()
            }
        }
        .monospacedDigit()
    }
}

struct Unterschrift: View {
    let titel: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Spacer().frame(height: 34)
            Rectangle().fill(Color.black).frame(height: 0.5)
            Text(titel).font(.system(size: 6.5)).foregroundStyle(Color.gray)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Frachtbrief nach CMR-Gliederung

struct FrachtbriefDokument: View {
    let auftrag: Auftrag
    let firma: Firma

    var body: some View {
        DokumentRahmen(titel: "Frachtbrief (Gliederung nach CMR)", nummer: auftrag.nummer,
                       datum: auftrag.abholdatum, firma: firma) {
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    Feld(nr: "1", titel: "Absender (Name, Anschrift, Land)", wert: auftrag.absender, minHoehe: 70)
                    Feld(titel: "Auftragsnummer / Referenz",
                         wert: "\(auftrag.nummer)\nKunde: \(auftrag.kundenReferenz)", minHoehe: 70)
                }
                GridRow {
                    Feld(nr: "2", titel: "Empfänger (Name, Anschrift, Land)", wert: auftrag.empfaenger, minHoehe: 70)
                    Feld(nr: "16", titel: "Frachtführer (Name, Anschrift, Land)",
                         wert: auftrag.frachtfuehrer?.adresseMehrzeilig ?? "", minHoehe: 70)
                }
                GridRow {
                    Feld(nr: "3", titel: "Auslieferungsort des Gutes", wert: auftrag.zielort)
                    Feld(nr: "17", titel: "Nachfolgende Frachtführer", wert: "")
                }
                GridRow {
                    Feld(nr: "4", titel: "Ort und Tag der Übernahme des Gutes",
                         wert: "\(auftrag.abholort)\n\(auftrag.abholdatum.deutsch)")
                    Feld(nr: "18", titel: "Vorbehalte und Bemerkungen der Frachtführer", wert: "")
                }
                GridRow {
                    Feld(nr: "5", titel: "Beigefügte Dokumente", wert: "")
                    Feld(nr: "14", titel: "Frankatur / Incoterm", wert: auftrag.incoterm)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("6–12  Kennzeichen, Anzahl, Art der Verpackung, Bezeichnung des Gutes, Gewicht, Volumen")
                    .font(.system(size: 6.5)).foregroundStyle(Color.gray)
                if !auftrag.warenbeschreibung.isEmpty {
                    Text("Ware: \(auftrag.warenbeschreibung)")
                }
                PackstueckTabelle(auftrag: auftrag, mitMassen: false)
                if auftrag.gefahrgut {
                    Text("GEFAHRGUT – Angaben gemäß ADR beachten").bold().foregroundStyle(Color.red)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(Rectangle().stroke(Color.black.opacity(0.6), lineWidth: 0.5))

            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    Feld(nr: "13", titel: "Anweisungen des Absenders", wert: "", minHoehe: 40)
                    Feld(nr: "21", titel: "Ausgefertigt in / am",
                         wert: "\(firma.plzOrt), \(Date().deutsch)", minHoehe: 40)
                }
            }

            HStack(spacing: 18) {
                Unterschrift(titel: "22  Unterschrift und Stempel des Absenders")
                Unterschrift(titel: "23  Unterschrift und Stempel des Frachtführers")
                Unterschrift(titel: "24  Gut empfangen – Datum, Unterschrift Empfänger")
            }
        }
    }
}

// MARK: - Ladeliste

struct LadelisteDokument: View {
    let auftrag: Auftrag
    let firma: Firma

    var body: some View {
        DokumentRahmen(titel: "Ladeliste", nummer: auftrag.nummer, datum: auftrag.abholdatum, firma: firma) {
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    Feld(titel: "Ladestelle", wert: "\(auftrag.abholort)\n\(auftrag.abholdatum.deutsch)")
                    Feld(titel: "Entladestelle", wert: "\(auftrag.zielort)\n\(auftrag.zustelldatum.deutsch)")
                }
                GridRow {
                    Feld(titel: "Frachtführer", wert: auftrag.frachtfuehrer?.name ?? "")
                    Feld(titel: "Transportart / Container / B/L",
                         wert: [auftrag.transportart.rawValue, auftrag.containerNummer, auftrag.blNummer]
                            .filter { !$0.isEmpty }.joined(separator: " · "))
                }
                GridRow {
                    Feld(titel: "BC / Booking", wert: auftrag.bookingNummer, minHoehe: 30)
                    Feld(titel: "Z-Nummer", wert: auftrag.zNummer, minHoehe: 30)
                }
            }
            if !auftrag.warenbeschreibung.isEmpty {
                Text("Ware: \(auftrag.warenbeschreibung)")
            }
            PackstueckTabelle(auftrag: auftrag)
            if auftrag.gefahrgut {
                Text("GEFAHRGUT").bold().foregroundStyle(Color.red)
            }
            HStack(spacing: 18) {
                Unterschrift(titel: "Verladen – Datum, Unterschrift")
                Unterschrift(titel: "Fahrer / Kennzeichen")
            }
            .padding(.top, 20)
        }
    }
}

// MARK: - Angebot

struct AngebotDokument: View {
    let auftrag: Auftrag
    let firma: Firma

    private var positionen: [Kostenposition] { auftrag.positionenSortiert.filter { $0.verkauf != 0 } }

    var body: some View {
        DokumentRahmen(titel: "Angebot", nummer: auftrag.nummer, datum: Date(), firma: firma) {
            AdressBlock(firma: firma, adresse: auftrag.kunde?.adresseMehrzeilig ?? "")
            Text("Gerne bieten wir Ihnen folgenden Transport an:")
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    Feld(titel: "Route", wert: auftrag.route, minHoehe: 34)
                    Feld(titel: "Transportart / Incoterm",
                         wert: "\(auftrag.transportart.rawValue) · \(auftrag.incoterm)", minHoehe: 34)
                    Feld(titel: "Abholung", wert: auftrag.abholdatum.deutsch, minHoehe: 34)
                }
            }
            if !auftrag.packstueckeSortiert.isEmpty {
                PackstueckTabelle(auftrag: auftrag)
            }
            PositionsTabelle(zeilen: positionen.map {
                RechnungsZeile(bezeichnung: $0.bezeichnung, netto: $0.verkauf, mwstSatz: $0.mwstSatz)
            })
            Text("Dieses Angebot ist 14 Tage gültig. Preise zzgl. gesetzlicher MwSt., sofern anwendbar. Es gelten die ADSp in der jeweils neuesten Fassung.")
                .padding(.top, 6)
            Text("Mit freundlichen Grüßen\n\(firma.name)").padding(.top, 8)
        }
    }
}

// MARK: - Rechnung

struct AdressBlock: View {
    let firma: Firma
    let adresse: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(firma.absenderzeile).font(.system(size: 6.5)).underline().foregroundStyle(Color.gray)
            Text(adresse).font(.system(size: 10))
        }
        .frame(width: 250, height: 90, alignment: .topLeading)
        .padding(.vertical, 6)
    }
}

struct PositionsTabelle: View {
    let zeilen: [RechnungsZeile]

    private var netto: Double { zeilen.reduce(0) { $0 + $1.netto } }
    private var mwst: [(satz: Double, betrag: Double)] {
        RechnungsZeile.mwstAnteile(zeilen)
    }

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
            GridRow {
                Text("Pos.")
                Text("Leistung").frame(maxWidth: .infinity, alignment: .leading)
                Text("MwSt")
                Text("Netto €").gridColumnAlignment(.trailing)
            }
            .font(.system(size: 7.5, weight: .semibold))
            Divider().gridCellUnsizedAxes(.horizontal)
            ForEach(Array(zeilen.enumerated()), id: \.element.id) { i, z in
                GridRow {
                    Text("\(i + 1)")
                    Text(z.bezeichnung)
                    Text("\(z.mwstSatz.zahl(0)) %")
                    Text(z.netto.euro)
                }
            }
            Divider().gridCellUnsizedAxes(.horizontal)
            GridRow {
                Text(""); Text("Summe netto"); Text(""); Text(netto.euro)
            }
            ForEach(mwst, id: \.satz) { m in
                GridRow {
                    Text(""); Text("zzgl. MwSt \(m.satz.zahl(0)) %"); Text(""); Text(m.betrag.euro)
                }
            }
            GridRow {
                Text("")
                Text("Gesamtbetrag").bold()
                Text("")
                Text((netto + mwst.reduce(0) { $0 + $1.betrag }).euro).bold()
            }
        }
        .monospacedDigit()
    }
}

struct RechnungDokument: View {
    let rechnung: Rechnung
    let firma: Firma

    var body: some View {
        DokumentRahmen(titel: rechnung.storniert ? "Rechnung – STORNIERT" : "Rechnung",
                       nummer: rechnung.nummer, datum: rechnung.datum, firma: firma) {
            HStack(alignment: .top) {
                AdressBlock(firma: firma, adresse: rechnung.empfaengerAdresse)
                Spacer()
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 2) {
                    GridRow { Text("Rechnungsnr.:"); Text(rechnung.nummer).bold() }
                    GridRow { Text("Rechnungsdatum:"); Text(rechnung.datum.deutsch) }
                    GridRow { Text("Leistungsdatum:"); Text(rechnung.leistungsdatum.deutsch) }
                    GridRow { Text("Unser Auftrag:"); Text(rechnung.auftragNummer) }
                    if !rechnung.kundenReferenz.isEmpty {
                        GridRow { Text("Ihre Referenz:"); Text(rechnung.kundenReferenz) }
                    }
                    if !rechnung.empfaengerUstId.isEmpty {
                        GridRow { Text("Ihre USt-IdNr.:"); Text(rechnung.empfaengerUstId) }
                    }
                }
                .font(.system(size: 8.5))
            }
            if !rechnung.leistungstext.isEmpty {
                Text("Leistung: \(rechnung.leistungstext)")
            }
            PositionsTabelle(zeilen: rechnung.zeilen)
            if !rechnung.notiz.isEmpty {
                Text(rechnung.notiz).padding(.top, 4)
            }
            Text("Zahlbar ohne Abzug bis \(rechnung.faelligAm.deutsch) unter Angabe der Rechnungsnummer.")
                .padding(.top, 6)
            if !firma.iban.isEmpty {
                Text("Bankverbindung: \(firma.bank) · IBAN \(firma.iban) · BIC \(firma.bic)")
            }
        }
    }
}
