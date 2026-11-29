import Foundation
import SwiftData

// MARK: - Aufzählungen

enum PartnerRolle: String, CaseIterable, Identifiable, Codable {
    case kunde = "Kunde"
    case frachtfuehrer = "Frachtführer / Reederei"
    case trucker = "Trucker"
    case agent = "Agent"
    case sonstige = "Sonstige"
    case ladestelle = "Ladestelle"
    case leerdepot = "Leerdepot"
    case terminal = "Terminal"
    case schiff = "Schiff"
    var id: Self { self }
}

enum AuftragStatus: String, CaseIterable, Identifiable, Codable {
    case angelegt = "Angelegt"
    case gebuchtReeder = "Gebucht Reeder"
    case gebuchtTrucker = "Vorlauf gebucht"
    case geladen = "Geladen"
    case zolldocs = "Zolldocs erledigt"
    case blVersendet = "BL versendet"
    case abgerechnet = "Abgerechnet"
    case storniert = "Storniert"
    case archiviert = "Archiviert"
    var id: Self { self }

    var istOffen: Bool {
        [.angelegt, .gebuchtReeder, .gebuchtTrucker, .geladen, .zolldocs, .blVersendet].contains(self)
    }

    /// Gespeicherte Werte älterer Versionen übernehmen
    static func ausGespeichert(_ text: String) -> AuftragStatus {
        if let s = AuftragStatus(rawValue: text) { return s }
        switch text {
        case "Gebucht": return .gebuchtReeder
        case "Gebucht Trucker": return .gebuchtTrucker
        case "Unterwegs": return .geladen
        case "Zugestellt": return .blVersendet
        default: return .angelegt   // u. a. "Angeboten"
        }
    }
}

enum Transportart: String, CaseIterable, Identifiable, Codable {
    case lkw = "LKW"
    case seeFCL = "Seefracht FCL"
    case seeLCL = "Seefracht LCL"
    case luft = "Luftfracht"
    case kombiniert = "Kombiniert"
    var id: Self { self }
}

/// Export oder Import – gleiche Schritte, nur die Bezeichnungen passen sich an
enum Richtung: String, CaseIterable, Identifiable, Codable {
    case ausfuhr = "Export"
    case einfuhr = "Import"
    var id: Self { self }
}

enum Vorlagen {
    static let incoterms = ["EXW", "FCA", "FAS", "FOB", "CFR", "CIF", "CPT", "CIP", "DAP", "DPU", "DDP"]

    static let packstueckArten = [
        "Palette", "Europalette", "Karton", "Kiste", "Fass", "Sack",
        "Container 20'", "Container 40'", "Container 40' HC", "Fahrzeug", "Sonstiges"
    ]

    static let kostenpositionen = [
        "Vorlauf", "Hauptlauf", "Nachlauf", "Seefracht", "Luftfracht",
        "THC Abgangshafen", "THC Zielhafen", "Zollabfertigung Export", "Zollabfertigung Import",
        "B/L-Gebühr / Dokumentation", "Versicherung", "Lagerung", "Verpackung"
    ]
}

// MARK: - Partner (Kunden, Frachtführer, Agenten)

@Model
final class Partner {
    var name: String = ""
    var rolleRaw: String = PartnerRolle.kunde.rawValue
    var strasse: String = ""
    var plz: String = ""
    var ort: String = ""
    var land: String = "Deutschland"
    var ansprechpartner: String = ""
    var telefon: String = ""
    var email: String = ""
    var ustId: String = ""
    var notizen: String = ""
    var erstelltAm: Date = Date()
    /// Kundennummer (nur bei Kunden, 0 = noch keine) – zum schnellen Eintippen im Auftrag
    var kundennummer: Int = 0

    @Relationship(deleteRule: .nullify, inverse: \Auftrag.kunde)
    var auftraegeAlsKunde: [Auftrag]? = []

    @Relationship(deleteRule: .nullify, inverse: \Auftrag.frachtfuehrer)
    var auftraegeAlsFrachtfuehrer: [Auftrag]? = []

    @Relationship(deleteRule: .nullify, inverse: \Auftrag.trucker)
    var auftraegeAlsTrucker: [Auftrag]? = []

    @Relationship(deleteRule: .nullify, inverse: \Auftrag.agent)
    var auftraegeAlsAgent: [Auftrag]? = []

    @Relationship(deleteRule: .nullify, inverse: \Auftrag.trucker2)
    var auftraegeAlsTrucker2: [Auftrag]? = []

    @Relationship(deleteRule: .nullify, inverse: \Auftrag.ladestelle)
    var auftraegeAlsLadestelle: [Auftrag]? = []

    @Relationship(deleteRule: .nullify, inverse: \Auftrag.leerdepot)
    var auftraegeAlsLeerdepot: [Auftrag]? = []

    @Relationship(deleteRule: .nullify, inverse: \Auftrag.abgabeTerminal)
    var auftraegeAlsTerminal: [Auftrag]? = []

    init(name: String = "", rolle: PartnerRolle = .kunde) {
        self.name = name
        self.rolleRaw = rolle.rawValue
    }

    var rolle: PartnerRolle {
        get { PartnerRolle(rawValue: rolleRaw) ?? .kunde }
        set { rolleRaw = newValue.rawValue }
    }

    var plzOrt: String {
        "\(plz) \(ort)".trimmingCharacters(in: .whitespaces)
    }

    var adresseMehrzeilig: String {
        [name, strasse, plzOrt, land].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    var adresseEinzeilig: String {
        [strasse, plzOrt, land].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    var alleAuftraege: [Auftrag] {
        ((auftraegeAlsKunde ?? []) + (auftraegeAlsFrachtfuehrer ?? []) + (auftraegeAlsTrucker ?? []))
            .sorted { $0.datum > $1.datum }
    }
}

// MARK: - Auftrag / Sendung

@Model
final class Auftrag {
    var nummer: String = ""
    var datum: Date = Date()
    var statusRaw: String = AuftragStatus.angelegt.rawValue
    var transportartRaw: String = Transportart.lkw.rawValue
    var incoterm: String = "DAP"
    var kundenReferenz: String = ""

    var kunde: Partner?
    var frachtfuehrer: Partner?
    /// Trucker für Vor-/Nachlauf bzw. LKW-Transport
    var trucker: Partner?
    /// Wo geladen wird (Ladeadresse, auch die Kundenadresse selbst möglich)
    var ladestelle: Partner?
    /// Wo der leere Container abgeholt wird
    var leerdepot: Partner?
    /// Wo der volle Container abgegeben wird
    var abgabeTerminal: Partner?
    /// "Export" oder "Import"
    var richtungRaw: String = Richtung.ausfuhr.rawValue
    /// true = Vor-/Nachlauf per Zug statt per Truck
    var vorlaufZug: Bool = false
    /// Halblauf: Hinlauf (leer zur Ladestelle) und Rücklauf (voll zum Terminal) an zwei verschiedene Trucker
    var halblauf: Bool = false
    /// Trucker für den Rücklauf beim Halblauf
    var trucker2: Partner?
    /// Buchung über einen Agenten bei der Reederei (Reederei bleibt der Frachtführer)
    var ueberAgent: Bool = false
    var agent: Partner?
    var agentReferenz: String = ""
    /// Referenzen für den Trucker
    var pickupReferenz: String = ""
    var ladeReferenz: String = ""
    var abgabeReferenz: String = ""
    /// Container und Schiffsdaten (distantPast = noch nicht eingetragen)
    var containertyp: String = ""
    var containerAnzahl: Int = 1
    var etd: Date = Date.distantPast
    var eta: Date = Date.distantPast
    var closing: Date = Date.distantPast
    /// Dokumenten-Closing (SI / VGM an die Reederei)
    var docClosing: Date = Date.distantPast

    var absender: String = ""
    var empfaenger: String = ""
    var abholort: String = ""
    var abholdatum: Date = Date()
    var zielort: String = ""
    var zustelldatum: Date = Date()

    var warenbeschreibung: String = ""
    var gefahrgut: Bool = false
    var blNummer: String = ""
    var containerNummer: String = ""
    /// Booking Confirmation der Reederei
    var bookingNummer: String = ""
    /// Schiff und Reise (aus der Buchungsbestätigung)
    var schiff: String = ""
    /// Abgangshafen (abholort ist der Ladeort, zielort der Bestimmungshafen)
    var abgangshafen: String = ""
    var reise: String = ""
    /// Z-Nummer (Zoll)
    var zNummer: String = ""
    var notizen: String = ""
    /// Storno: der Auftrag bleibt erhalten, der Mitarbeiter erklärt, was passiert ist
    var stornoGrund: String = ""
    var stornoAm: Date = Date.distantPast
    var stornoVon: String = ""

    /// Pfad des Auftragsordners im iCloud-Laufwerk (leer = noch kein Ordner)
    var ordnerPfad: String = ""
    /// false = Ordner stammt aus dem Import und wird von der App nie umbenannt oder verändert
    var ordnerVerwaltet: Bool = true
    /// Bearbeitungsstand: erledigte Arbeitsschritte mit Mitarbeiter und Zeitpunkt (siehe Bearbeitung.swift)
    var schritte: [Arbeitsschritt] = []
    /// Verschickte Mails (Auftragsbestätigung, Transportaufträge) – wer, wann, an wen
    var mails: [MailEintrag] = []

    @Relationship(deleteRule: .cascade, inverse: \Packstueck.auftrag)
    var packstuecke: [Packstueck]? = []

    @Relationship(deleteRule: .cascade, inverse: \Kostenposition.auftrag)
    var positionen: [Kostenposition]? = []

    @Relationship(deleteRule: .nullify, inverse: \Rechnung.auftrag)
    var rechnungen: [Rechnung]? = []

    init(nummer: String) {
        self.nummer = nummer
    }

    var status: AuftragStatus {
        get { AuftragStatus.ausGespeichert(statusRaw) }
        set { statusRaw = newValue.rawValue }
    }

    var richtung: Richtung {
        get { Richtung(rawValue: richtungRaw) ?? .ausfuhr }
        set { richtungRaw = newValue.rawValue }
    }

    var transportart: Transportart {
        get { Transportart(rawValue: transportartRaw) ?? .lkw }
        set { transportartRaw = newValue.rawValue }
    }

    var packstueckeSortiert: [Packstueck] {
        (packstuecke ?? []).sorted { $0.erstelltAm < $1.erstelltAm }
    }

    var positionenSortiert: [Kostenposition] {
        (positionen ?? []).sorted { $0.erstelltAm < $1.erstelltAm }
    }

    var rechnungenSortiert: [Rechnung] {
        (rechnungen ?? []).sorted { $0.datum < $1.datum }
    }

    var gesamtAnzahl: Int { packstueckeSortiert.reduce(0) { $0 + $1.anzahl } }
    var gesamtGewicht: Double { packstueckeSortiert.reduce(0) { $0 + $1.gewichtGesamt } }
    var gesamtVolumen: Double { packstueckeSortiert.reduce(0) { $0 + $1.volumenM3 } }

    var summeEinkauf: Double { positionenSortiert.reduce(0) { $0 + $1.einkauf } }
    var summeVerkauf: Double { positionenSortiert.reduce(0) { $0 + $1.verkauf } }
    var marge: Double { summeVerkauf - summeEinkauf }
    var margeProzent: Double { summeVerkauf == 0 ? 0 : marge / summeVerkauf * 100 }

    var route: String {
        let von = abholort.isEmpty ? "?" : abholort
        let nach = zielort.isEmpty ? "?" : zielort
        return "\(von) → \(nach)"
    }
}

// MARK: - Mail-Protokoll

struct MailEintrag: Codable, Hashable {
    /// z. B. "Auftragsbestätigung", "Rundlauf", "Hinlauf", "Rücklauf"
    var art: String
    var an: String
    var am: Date
    var von: String
    /// Angehängte Dateien (z. B. Entwürfe zur Prüfung)
    var dateien: [String]? = nil
}

// MARK: - Packstück

@Model
final class Packstueck {
    var anzahl: Int = 1
    var art: String = "Palette"
    var inhalt: String = ""
    var markierung: String = ""
    /// Gewicht je Stück in kg
    var gewichtKg: Double = 0
    var laengeCm: Double = 120
    var breiteCm: Double = 80
    var hoeheCm: Double = 100
    var erstelltAm: Date = Date()
    var auftrag: Auftrag?

    init() {}

    var gewichtGesamt: Double { Double(anzahl) * gewichtKg }
    var volumenM3: Double { Double(anzahl) * laengeCm * breiteCm * hoeheCm / 1_000_000 }
}

// MARK: - Kostenposition (Kalkulation Einkauf/Verkauf)

@Model
final class Kostenposition {
    var bezeichnung: String = ""
    var einkauf: Double = 0
    var verkauf: Double = 0
    var mwstSatz: Double = 19
    var erstelltAm: Date = Date()
    var auftrag: Auftrag?

    init(bezeichnung: String = "") {
        self.bezeichnung = bezeichnung
    }

    var marge: Double { verkauf - einkauf }
}

// MARK: - Rechnung

struct RechnungsZeile: Codable, Hashable, Identifiable {
    var id = UUID()
    var bezeichnung: String
    var netto: Double
    var mwstSatz: Double

    /// MwSt-Beträge je Steuersatz
    static func mwstAnteile(_ zeilen: [RechnungsZeile]) -> [(satz: Double, betrag: Double)] {
        var proSatz: [Double: Double] = [:]
        for z in zeilen { proSatz[z.mwstSatz, default: 0] += z.netto }
        return proSatz
            .map { eintrag in (satz: eintrag.key, betrag: eintrag.value * eintrag.key / 100) }
            .sorted { $0.satz > $1.satz }
    }
}

@Model
final class Rechnung {
    var nummer: String = ""
    var datum: Date = Date()
    var faelligAm: Date = Date()
    var leistungsdatum: Date = Date()
    var bezahlt: Bool = false
    var bezahltAm: Date?
    var storniert: Bool = false

    // Angaben werden beim Erstellen festgeschrieben, damit spätere
    // Änderungen am Auftrag die Rechnung nicht verändern.
    var empfaengerAdresse: String = ""
    var empfaengerUstId: String = ""
    var auftragNummer: String = ""
    var kundenReferenz: String = ""
    var leistungstext: String = ""
    var zeilen: [RechnungsZeile] = []
    var notiz: String = ""

    var auftrag: Auftrag?

    init(nummer: String) {
        self.nummer = nummer
    }

    var netto: Double { zeilen.reduce(0) { $0 + $1.netto } }

    var mwstNachSatz: [(satz: Double, betrag: Double)] {
        RechnungsZeile.mwstAnteile(zeilen)
    }

    var mwst: Double { mwstNachSatz.reduce(0) { $0 + $1.betrag } }
    var brutto: Double { netto + mwst }

    var ueberfaellig: Bool { !bezahlt && !storniert && faelligAm < Date() }

    var empfaengerName: String {
        empfaengerAdresse.components(separatedBy: "\n").first ?? ""
    }
}
