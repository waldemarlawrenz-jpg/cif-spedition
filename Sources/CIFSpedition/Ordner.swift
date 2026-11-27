import Foundation
import AppKit
import UniformTypeIdentifiers

// MARK: - Nummernkreise

enum Nummernkreis {
    static var trennzeichen: String { Einstellung.nummerTrennzeichen.wert }
    static var stellen: Int { max(1, Int(Einstellung.nummerStellen.wert) ?? 3) }

    static var beispiel: String { stamm(fuer: Date()) + String(repeating: "0", count: stellen - 1) + "1" }

    /// z. B. "2026-09-"
    static func stamm(fuer datum: Date) -> String {
        let k = Calendar.current.dateComponents([.year, .month], from: datum)
        return String(format: "%04ld", k.year ?? 0) + trennzeichen + String(format: "%02ld", k.month ?? 0) + trennzeichen
    }

    /// Nächste Auftragsnummer: Jahr-Monat-Laufnummer, Laufnummer beginnt jeden Monat bei 1.
    /// Berücksichtigt auch Ordner, die schon im iCloud-Ordner liegen (z. B. von Kollegen angelegt).
    static func naechsteAuftragsnummer(vorhandene: [String], datum: Date = Date()) -> String {
        let s = stamm(fuer: datum)
        let ausOrdnern = AuftragsOrdner.vorhandeneNummern(fuer: datum)
        let hoechste = (vorhandene + ausOrdnern)
            .filter { $0.hasPrefix(s) }
            .compactMap { Int($0.dropFirst(s.count).prefix(while: { $0.isNumber })) }
            .max() ?? 0
        return s + String(format: "%0\(stellen)ld", hoechste + 1)
    }

    /// Rechnungsnummer: R-Jahr-Laufnummer (fortlaufend über das Jahr)
    static func naechsteRechnungsnummer(vorhandene: [String], datum: Date = Date()) -> String {
        let jahr = Calendar.current.component(.year, from: datum)
        let s = "R-\(jahr)-"
        let hoechste = vorhandene
            .filter { $0.hasPrefix(s) }
            .compactMap { Int($0.dropFirst(s.count)) }
            .max() ?? 0
        return s + String(format: "%04ld", hoechste + 1)
    }
}

// MARK: - Auftragsordner im iCloud-Laufwerk

enum AuftragsOrdner {
    static var basis: URL? {
        let pfad = Einstellung.ordnerBasis.wert
        return pfad.isEmpty ? nil : URL(fileURLWithPath: pfad, isDirectory: true)
    }

    static var unterordner: [String] {
        Einstellung.ordnerUnterordner.wert
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// Unterordner, der mit der gegebenen Nummer beginnt, z. B. "5)" → "5) Frachtpapiere"
    static func unterordnerName(beginntMit nr: String) -> String? {
        unterordner.first { $0.hasPrefix(nr) }
    }

    static func basisWaehlen() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Als Basisordner wählen"
        let icloud = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Mobile Documents/com~apple~CloudDocs")
        if FileManager.default.fileExists(atPath: icloud.path) { panel.directoryURL = icloud }
        return panel.runModal() == .OK ? panel.url : nil
    }

    private static let monateDE = ["januar", "februar", "märz", "april", "mai", "juni", "juli",
                                   "august", "september", "oktober", "november", "dezember"]
    private static let monateEN = ["january", "february", "march", "april", "may", "june", "july",
                                   "august", "september", "october", "november", "december"]

    /// Nutzt einen vorhandenen Ordner, wenn er passt ("11", "11 November", "November" …), sonst "11"
    private static func passenderOrdner(in dir: URL, kurz: String, namen: [String]) -> URL {
        let inhalt = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        let treffer = inhalt.first { n in
            if n == kurz { return true }
            if n.hasPrefix(kurz), let naechstes = n.dropFirst(kurz.count).first, !naechstes.isNumber { return true }
            let klein = n.lowercased()
            return namen.contains { klein.contains($0) }
        }
        return dir.appending(path: treffer ?? kurz, directoryHint: .isDirectory)
    }

    static func monatsOrdner(fuer datum: Date) -> URL? {
        guard let basis else { return nil }
        let k = Calendar.current.dateComponents([.year, .month], from: datum)
        let jahr = passenderOrdner(in: basis, kurz: String(format: "%04ld", k.year ?? 0), namen: [])
        let m = (k.month ?? 1) - 1
        let namen = (0..<12).contains(m) ? [monateDE[m], monateEN[m]] : []
        return passenderOrdner(in: jahr, kurz: String(format: "%02ld", k.month ?? 0), namen: namen)
    }

    static func vorhandeneNummern(fuer datum: Date) -> [String] {
        guard let monat = monatsOrdner(fuer: datum),
              let inhalt = try? FileManager.default.contentsOfDirectory(atPath: monat.path)
        else { return [] }
        return inhalt
    }

    static func bereinigt(_ text: String) -> String {
        let verboten = CharacterSet(charactersIn: "/\\:*?\"<>|")
        return text.components(separatedBy: verboten).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "202601001 – Ehrenkirchen 15.01.26" (Abholort + Abholdatum, wie bisher bei CIF)
    static func ordnerName(fuer auftrag: Auftrag) -> String {
        let ort = bereinigt(auftrag.abholort)
        guard !ort.isEmpty else { return auftrag.nummer }
        return "\(auftrag.nummer) – \(ort) \(auftrag.abholdatum.kurz)"
    }

    /// Inhalt von "Auftragsinfo.txt" – damit Kollegen die Eckdaten auch ohne App im Ordner sehen
    static func infoText(_ a: Auftrag) -> String {
        let zeilen: [(String, String)] = [
            ("Auftragsnummer", a.nummer),
            ("Kunde", a.kunde?.name ?? ""),
            ("Auftragsnummer Kunde", a.kundenReferenz),
            ("Route", a.route),
            ("Abholung", a.abholdatum.deutsch),
            ("Transportart", "\(a.transportart.rawValue), \(a.incoterm)"),
            ("Reederei / Frachtführer", a.frachtfuehrer?.name ?? ""),
            ("BC / Booking", a.bookingNummer),
            ("Z-Nummer", a.zNummer),
            ("Container", a.containerNummer),
            ("B/L", a.blNummer),
            ("Ware", a.warenbeschreibung),
            ("Status", a.status.rawValue)
        ]
        return zeilen.filter { !$0.1.isEmpty }.map { "\($0.0): \($0.1)" }.joined(separator: "\n")
            + "\n\n(automatisch erstellt von CIF Spedition – Änderungen bitte in der App)\n"
    }

    static func infoSchreiben(_ a: Auftrag) {
        guard a.ordnerVerwaltet, !a.ordnerPfad.isEmpty, FileManager.default.fileExists(atPath: a.ordnerPfad) else { return }
        let url = URL(fileURLWithPath: a.ordnerPfad).appending(path: "Auftragsinfo.txt")
        let neu = infoText(a)
        if (try? String(contentsOf: url, encoding: .utf8)) == neu { return }
        try? neu.write(to: url, atomically: true, encoding: .utf8)
    }

    /// Legt den Ordner an oder benennt ihn um, wenn sich Kunde/Referenz geändert haben.
    @discardableResult
    static func anlegenOderAktualisieren(_ auftrag: Auftrag) -> String? {
        // importierte Ordner nie verändern
        if !auftrag.ordnerVerwaltet { return nil }
        guard let monat = monatsOrdner(fuer: auftrag.datum) else {
            return "Kein Basisordner gewählt (Einstellungen → Nummern & Ordner)."
        }
        let fm = FileManager.default
        let ziel = monat.appending(path: ordnerName(fuer: auftrag), directoryHint: .isDirectory)
        do {
            if !auftrag.ordnerPfad.isEmpty, auftrag.ordnerPfad != ziel.path,
               fm.fileExists(atPath: auftrag.ordnerPfad), !fm.fileExists(atPath: ziel.path) {
                try fm.createDirectory(at: monat, withIntermediateDirectories: true)
                try fm.moveItem(atPath: auftrag.ordnerPfad, toPath: ziel.path)
            } else {
                try fm.createDirectory(at: ziel, withIntermediateDirectories: true)
            }
            for name in unterordner {
                try fm.createDirectory(at: ziel.appending(path: name, directoryHint: .isDirectory),
                                       withIntermediateDirectories: true)
            }
            auftrag.ordnerPfad = ziel.path
            infoSchreiben(auftrag)
            return nil
        } catch {
            return "Ordner konnte nicht angelegt werden: \(error.localizedDescription)"
        }
    }

    static func oeffnen(_ auftrag: Auftrag, unterordner nr: String? = nil) {
        guard !auftrag.ordnerPfad.isEmpty else { return }
        var url = URL(fileURLWithPath: auftrag.ordnerPfad, isDirectory: true)
        if let nr, let name = unterordnerName(beginntMit: nr) { url.append(path: name) }
        NSWorkspace.shared.open(url)
    }

    /// Ziel-URL für ein Dokument im passenden Unterordner, falls der Auftragsordner existiert
    static func dokumentZiel(_ auftrag: Auftrag?, unterordner nr: String, dateiname: String) -> URL? {
        guard let auftrag, !auftrag.ordnerPfad.isEmpty,
              FileManager.default.fileExists(atPath: auftrag.ordnerPfad) else { return nil }
        var url = URL(fileURLWithPath: auftrag.ordnerPfad, isDirectory: true)
        let vorhanden = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        if !auftrag.ordnerVerwaltet {
            // alter Auftragsordner: in "4) Dokumente" ablegen, sonst direkt in den Auftragsordner
            if let doku = vorhanden.first(where: { $0.localizedCaseInsensitiveContains("dokument") }) {
                url.append(path: doku, directoryHint: .isDirectory)
            }
        } else if let name = vorhanden.first(where: { $0.hasPrefix(nr) }) {
            // passender Unterordner existiert schon
            url.append(path: name, directoryHint: .isDirectory)
        } else if let name = unterordnerName(beginntMit: nr) {
            url.append(path: name, directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url.appending(path: dateiname)
    }

    /// Dateien je Unterordner zählen (für die Anzeige im Auftrag)
    static func inhalt(_ auftrag: Auftrag) -> [(name: String, anzahl: Int)] {
        guard !auftrag.ordnerPfad.isEmpty else { return [] }
        let fm = FileManager.default
        let haupt = URL(fileURLWithPath: auftrag.ordnerPfad, isDirectory: true)
        guard let eintraege = try? fm.contentsOfDirectory(atPath: haupt.path) else { return [] }
        return eintraege.filter { !$0.hasPrefix(".") && !$0.hasSuffix(".txt") }.sorted().map { name in
            let sub = haupt.appending(path: name)
            let n = (try? fm.contentsOfDirectory(atPath: sub.path))?.filter { !$0.hasPrefix(".") }.count ?? 0
            return (name: name, anzahl: n)
        }
    }
}
