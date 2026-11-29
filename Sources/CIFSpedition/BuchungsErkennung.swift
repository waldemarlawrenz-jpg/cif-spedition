import Foundation
import PDFKit
import Vision
import SwiftData

/// Liest die Buchungsnummer aus den Buchungsbestätigungen (BC) der Reeder.
/// Der Dateiname wird nicht gebraucht: gelesen wird der Text im PDF bzw. in der Mail,
/// bei Scans per Texterkennung. Gespeichert wird nur in der App – die Ordner bleiben unverändert.
struct BCFund: Sendable {
    var nummer: String
    var reeder: String
    /// true = Format und Beschriftung passen zu einem bekannten Reeder
    var sicher: Bool
    var datei: String
}

enum BuchungsErkennung {

    /// (Reeder, Muster). Die Nummer steht jeweils in Gruppe 1.
    private static let sichereMuster: [(String, String)] = [
        ("ONE", #"Booking No\s*:\s*([A-Z]{4}\d{8})"#),
        ("ONE", #"\bONEY([A-Z]{4}\d{8})"#),
        ("COSCO", #"BOOKING NUMBER:?\s*(\d{10})"#),
        ("MSC", #"(?:BOOKING REFERENCE|CARRIER BOOKING NO\.?:?)\s+(EBKG\d{8})"#),
        ("MSC", #"\b(EBKG\d{8})\b"#),
        ("Hapag-Lloyd", #"CARRIER BOOKING NO\.?:?\s*(\d{8})\b"#),
        ("Maersk", #"Booking No\.?:?\s*(\d{9})\b"#),
        ("HMM", #"Booking Number\s*:\s*([A-Z]{4}\d{8})"#),
        ("CMA CGM", #"Booking (?:Ref|Number|No)[^:\n]{0,20}:\s*([A-Z]{3}\d{7})\b"#),
    ]

    /// Allgemeine Beschriftung – nur ein Vorschlag, wird nie automatisch übernommen
    private static let allgemein = #"(?:Booking\s*(?:No\.?|Number|Ref(?:erence)?)\.?|Buchungs-?(?:nr|nummer)\.?)\s*[:#]?\s*([A-Z0-9][A-Z0-9\-]{6,16})"#

    // MARK: Text lesen

    static func text(aus url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "pdf": return pdfText(url)
        case "eml": return mailText(url)
        default: return ""
        }
    }

    private static func pdfText(_ url: URL) -> String {
        guard let doc = PDFDocument(url: url) else { return "" }
        var t = ""
        for i in 0..<min(doc.pageCount, 2) { t += (doc.page(at: i)?.string ?? "") + "\n" }
        if t.trimmingCharacters(in: .whitespacesAndNewlines).count >= 30 { return t }
        // Scan ohne Text: Texterkennung auf der ersten Seite
        guard let seite = doc.page(at: 0) else { return "" }
        let gross = seite.bounds(for: .mediaBox).size
        let bild = seite.thumbnail(of: CGSize(width: gross.width * 2, height: gross.height * 2), for: .mediaBox)
        guard let cg = bild.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return "" }
        let anfrage = VNRecognizeTextRequest()
        anfrage.recognitionLevel = .accurate
        anfrage.recognitionLanguages = ["en-US", "de-DE"]
        try? VNImageRequestHandler(cgImage: cg).perform([anfrage])
        return (anfrage.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    private static func mailText(_ url: URL) -> String {
        guard let daten = try? Data(contentsOf: url) else { return "" }
        var s = String(data: daten.prefix(200_000), encoding: .utf8)
            ?? String(data: daten.prefix(200_000), encoding: .isoLatin1) ?? ""
        // Quoted-Printable: Zeilenumbrüche und =3D auflösen
        s = s.replacingOccurrences(of: "=\r\n", with: "").replacingOccurrences(of: "=\n", with: "")
            .replacingOccurrences(of: "=3D", with: "=")
        return s
    }

    // MARK: Nummern finden

    static func finde(in text: String, datei: String) -> [BCFund] {
        var funde: [BCFund] = []
        func suche(_ muster: String, _ reeder: String, sicher: Bool) {
            guard let re = try? NSRegularExpression(pattern: muster, options: [.caseInsensitive]) else { return }
            let ns = text as NSString
            for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges > 1 {
                let nr = ns.substring(with: m.range(at: 1)).uppercased()
                if !sicher && !nr.contains(where: \.isNumber) { continue }
                funde.append(BCFund(nummer: nr, reeder: reeder, sicher: sicher, datei: datei))
            }
        }
        for (reeder, muster) in sichereMuster { suche(muster, reeder, sicher: true) }
        if !funde.contains(where: \.sicher) { suche(allgemein, "?", sicher: false) }
        return funde
    }

    /// Alle Dateien in den Unterordnern „2) …“ eines Auftragsordners durchsuchen
    static func suche(ordner: URL) -> [BCFund] {
        let fm = FileManager.default
        let inhalt = (try? fm.contentsOfDirectory(at: ordner, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        var funde: [BCFund] = []
        for sub in inhalt.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
        where sub.lastPathComponent.hasPrefix("2)") {
            let dateien = (try? fm.contentsOfDirectory(at: sub, includingPropertiesForKeys: nil)) ?? []
            for d in dateien.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let name = d.lastPathComponent
                guard ["pdf", "eml"].contains(d.pathExtension.lowercased()), !name.contains("Broschüre") else { continue }
                funde += finde(in: text(aus: d), datei: name)
            }
        }
        return funde
    }

    // MARK: Für alle Aufträge ohne Buchungsnummer

    @MainActor
    static func nummernLesen(in context: ModelContext) async -> String {
        let alle = (try? context.fetch(FetchDescriptor<Auftrag>())) ?? []
        let offen = alle.filter {
            !$0.ordnerPfad.isEmpty && $0.bookingNummer.trimmingCharacters(in: .whitespaces).isEmpty
        }
        let pfade = offen.map(\.ordnerPfad)
        let ergebnisse = await Task.detached(priority: .userInitiated) {
            pfade.map { suche(ordner: URL(fileURLWithPath: $0)) }
        }.value

        var gesetzt = 0, mehrere: [String] = [], unsicher: [String] = [], nichts = 0
        var proReeder: [String: Int] = [:]
        for (a, funde) in zip(offen, ergebnisse) {
            let sichere = funde.filter(\.sicher)
            let nummern = Set(sichere.map(\.nummer))
            if nummern.count == 1, let f = sichere.first {
                a.bookingNummer = f.nummer
                a.automatischeSchritte(von: "BC-Erkennung")
                gesetzt += 1
                proReeder[f.reeder, default: 0] += 1
            } else if nummern.count > 1 {
                mehrere.append("\(a.nummer): " + nummern.sorted().joined(separator: ", "))
            } else if let f = funde.first {
                unsicher.append("\(a.nummer): \(f.nummer)?")
            } else {
                nichts += 1
            }
        }
        try? context.save()

        var z = ["\(gesetzt) von \(offen.count) Aufträgen ohne Buchungsnummer ergänzt."]
        if !proReeder.isEmpty {
            z.append(proReeder.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        }
        if !mehrere.isEmpty {
            z.append("\nMehrere Nummern im Ordner (bitte selbst wählen):")
            z += mehrere.prefix(10)
            if mehrere.count > 10 { z.append("… und \(mehrere.count - 10) weitere") }
        }
        if !unsicher.isEmpty {
            z.append("\nUnsicherer Vorschlag, nicht übernommen: \(unsicher.count)")
            z += unsicher.prefix(8)
        }
        if nichts > 0 { z.append("\nKeine BC gefunden oder lesbar: \(nichts)") }
        return z.joined(separator: "\n")
    }
}
