import Foundation
import SwiftUI

// MARK: - Einstellungsfelder (gespeichert in den Benutzereinstellungen des Mac)

enum Einstellung: String, CaseIterable, Identifiable {
    // Firma
    case firmaName, firmaZusatz, firmaStrasse, firmaPlzOrt, firmaLand
    case firmaTelefon, firmaEmail, firmaWeb, firmaUstId, firmaHandelsregister, firmaGeschaeftsfuehrer
    case bankName, bankIban, bankBic, zahlungszielTage
    // Auftragsnummern & Ordner
    case nummerTrennzeichen, nummerStellen
    case ordnerBasis, ordnerUnterordner
    // Team
    case mitarbeiter

    var id: Self { self }

    var titel: String {
        switch self {
        case .firmaName: "Firmenname"
        case .firmaZusatz: "Zusatz"
        case .firmaStrasse: "Straße"
        case .firmaPlzOrt: "PLZ / Ort"
        case .firmaLand: "Land"
        case .firmaTelefon: "Telefon"
        case .firmaEmail: "E-Mail"
        case .firmaWeb: "Website"
        case .firmaUstId: "USt-IdNr."
        case .firmaHandelsregister: "Handelsregister"
        case .firmaGeschaeftsfuehrer: "Geschäftsführer"
        case .bankName: "Bank"
        case .bankIban: "IBAN"
        case .bankBic: "BIC"
        case .zahlungszielTage: "Zahlungsziel (Tage)"
        case .nummerTrennzeichen: "Trennzeichen in Auftragsnummer (leer = 202601001)"
        case .nummerStellen: "Stellen der Laufnummer"
        case .ordnerBasis: "Basisordner (iCloud)"
        case .ordnerUnterordner: "Unterordner je Auftrag (mit Komma getrennt)"
        case .mitarbeiter: "Mitarbeiter (mit Komma getrennt)"
        }
    }

    var standard: String {
        switch self {
        case .firmaName: "C.I.F GmbH"
        case .firmaZusatz: "Certa International Forwarding"
        case .firmaPlzOrt: "Bremen"
        case .firmaLand: "Deutschland"
        case .firmaWeb: "www.cifgmbh.com"
        case .zahlungszielTage: "14"
        case .mitarbeiter: "Waldemar, Viktor, Manuel"
        case .nummerTrennzeichen: ""
        case .nummerStellen: "3"
        case .ordnerUnterordner:
            "1) Auftrag & Angebot, 2) BC Reederei, 3) BC Kunde, 4) Zoll, 5) Frachtpapiere, 6) Rechnungen"
        default: ""
        }
    }

    var wert: String {
        UserDefaults.standard.string(forKey: rawValue) ?? standard
    }

    static let firmenFelder: [Einstellung] = [
        .firmaName, .firmaZusatz, .firmaStrasse, .firmaPlzOrt, .firmaLand,
        .firmaTelefon, .firmaEmail, .firmaWeb, .firmaUstId, .firmaHandelsregister, .firmaGeschaeftsfuehrer
    ]
    static let bankFelder: [Einstellung] = [.bankName, .bankIban, .bankBic, .zahlungszielTage]
}

/// Momentaufnahme der Firmendaten für Dokumente
struct Firma {
    var name = Einstellung.firmaName.wert
    var zusatz = Einstellung.firmaZusatz.wert
    var strasse = Einstellung.firmaStrasse.wert
    var plzOrt = Einstellung.firmaPlzOrt.wert
    var land = Einstellung.firmaLand.wert
    var telefon = Einstellung.firmaTelefon.wert
    var email = Einstellung.firmaEmail.wert
    var web = Einstellung.firmaWeb.wert
    var ustId = Einstellung.firmaUstId.wert
    var handelsregister = Einstellung.firmaHandelsregister.wert
    var geschaeftsfuehrer = Einstellung.firmaGeschaeftsfuehrer.wert
    var bank = Einstellung.bankName.wert
    var iban = Einstellung.bankIban.wert
    var bic = Einstellung.bankBic.wert

    static var aktuell: Firma { Firma() }

    static var zahlungszielTage: Int {
        Int(Einstellung.zahlungszielTage.wert.trimmingCharacters(in: .whitespaces)) ?? 14
    }

    var absenderzeile: String {
        [name, strasse, plzOrt].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

// MARK: - Einstellungsfenster (⌘ ,)

struct EinstellungsFeld: View {
    let feld: Einstellung
    @AppStorage private var wert: String

    init(_ feld: Einstellung) {
        self.feld = feld
        _wert = AppStorage(wrappedValue: feld.standard, feld.rawValue)
    }

    var body: some View {
        TextField(feld.titel, text: $wert)
    }
}

struct EinstellungenView: View {
    var body: some View {
        TabView {
            Form {
                Section("Firma") {
                    ForEach(Einstellung.firmenFelder) { EinstellungsFeld($0) }
                }
                Section("Bank & Zahlung") {
                    ForEach(Einstellung.bankFelder) { EinstellungsFeld($0) }
                }
                Section {
                    EinstellungsFeld(.mitarbeiter)
                } header: {
                    Text("Team")
                } footer: {
                    Text("Diese Namen stehen im Auftrag unter „Bearbeitungsstand → Ich bin“ zur Auswahl.")
                }
            }
            .formStyle(.grouped)
            .tabItem { Label("Firma", systemImage: "building.2") }

            OrdnerEinstellungen()
                .tabItem { Label("Nummern & Ordner", systemImage: "folder") }
        }
        .frame(width: 560, height: 560)
    }
}

struct OrdnerEinstellungen: View {
    @AppStorage(Einstellung.ordnerBasis.rawValue) private var basis = Einstellung.ordnerBasis.standard

    var body: some View {
        Form {
            Section("Auftragsnummer") {
                EinstellungsFeld(.nummerTrennzeichen)
                EinstellungsFeld(.nummerStellen)
                LabeledContent("Beispiel", value: Nummernkreis.beispiel)
            }
            Section {
                LabeledContent("Basisordner") {
                    Text(basis.isEmpty ? "nicht gewählt" : basis)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .foregroundStyle(basis.isEmpty ? Color.red : Color.primary)
                }
                Button("Ordner wählen …") {
                    if let url = AuftragsOrdner.basisWaehlen() { basis = url.path }
                }
                EinstellungsFeld(.ordnerUnterordner)
            } header: {
                Text("Auftragsordner")
            } footer: {
                Text("Struktur: Basisordner / Jahr / Monat / 202601001 – Abholort TT.MM.JJ. Wähle als Basisordner den gemeinsamen Ordner im iCloud-Laufwerk. In jedem Auftragsordner legt die App außerdem „Auftragsinfo.txt“ mit Kunde, BC, Z-Nummer, Container und Kundenauftragsnummer ab.")
            }
        }
        .formStyle(.grouped)
    }
}
