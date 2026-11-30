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

    /// Monat aus einer Auftragsnummer wie "2026-12-003" (für den passenden Monatsordner)
    static func monat(aus nummer: String) -> Date? {
        let ziffern = nummer.filter(\.isNumber)
        guard ziffern.count >= 6,
              let jahr = Int(ziffern.prefix(4)),
              let m = Int(ziffern.dropFirst(4).prefix(2)),
              (1...12).contains(m), jahr > 2000 else { return nil }
        return Calendar.current.date(from: DateComponents(year: jahr, month: m, day: 1))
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
    /// Der Ordner, der beim Löschen eines Auftrags mitgehen darf: er muss existieren, mit der Auftragsnummer
    /// beginnen und darf keinem anderen Auftrag gehören.
    static func loeschbarerOrdner(_ a: Auftrag, alle: [Auftrag]) -> URL? {
        guard !a.ordnerPfad.isEmpty, !a.nummer.isEmpty else { return nil }
        let url = URL(fileURLWithPath: a.ordnerPfad, isDirectory: true)
        var istOrdner: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &istOrdner), istOrdner.boolValue,
              url.lastPathComponent.hasPrefix(a.nummer),
              !alle.contains(where: { $0.persistentModelID != a.persistentModelID && $0.ordnerPfad == a.ordnerPfad })
        else { return nil }
        return url
    }

    static func dateienZahl(_ url: URL) -> Int {
        let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey],
                                               options: [.skipsHiddenFiles])
        var n = 0
        while let f = e?.nextObject() as? URL {
            if (try? f.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true { n += 1 }
        }
        return n
    }

    /// Ordner in den Papierkorb legen (nicht endgültig löschen – im Papierkorb lässt er sich zurückholen)
    @MainActor
    static func inDenPapierkorb(_ ordner: [URL]) {
        var fehler: [String] = []
        for u in ordner {
            do { try FileManager.default.trashItem(at: u, resultingItemURL: nil) }
            catch { fehler.append(u.lastPathComponent) }
        }
        if !fehler.isEmpty {
            let a = NSAlert()
            a.alertStyle = .warning
            a.messageText = "Nicht alle Ordner konnten in den Papierkorb gelegt werden"
            a.informativeText = "Der Auftrag ist gelöscht, diese Ordner liegen noch da:\n" + fehler.joined(separator: "\n")
            a.runModal()
        }
    }

    static var basis: URL? {
        let pfad = Einstellung.ordnerBasis.wert
        return pfad.isEmpty ? nil : URL(fileURLWithPath: pfad, isDirectory: true)
    }

    /// CIF-Struktur der Unterordner. Ist ein Wert bekannt, steht er im Namen (wie bisher von Hand):
    ///   1) Kunde : Zielort   2) BC-Nummer   3) Z-/BHT-Nummer   4) Dokumente   5) Containernummer   6) Auftragsnummer Kunde
    /// (":" im Dateisystem wird im Finder als "/" angezeigt – genau wie bei den bestehenden Ordnern)
    static func unterordner(fuer a: Auftrag) -> [String] {
        func wert(_ text: String) -> String { bereinigt(text) }
        let kunde = wert(a.kunde?.name ?? "")
        let ziel = wert(a.zielort)
        let eins: String
        switch (kunde.isEmpty, ziel.isEmpty) {
        case (false, false): eins = "\(kunde) : \(ziel)"
        case (false, true): eins = kunde
        case (true, false): eins = "Kunde : \(ziel)"
        default: eins = "Kunde"
        }
        return [
            "1) " + eins,
            "2) " + (wert(a.bookingNummer).isEmpty ? "BC" : wert(a.bookingNummer)),
            "3) " + (wert(a.zNummer).isEmpty ? "Z:BHT Nummer" : wert(a.zNummer)),
            "4) Dokumente",
            "5) " + (wert(a.containerNummer).isEmpty ? "Containernummer" : wert(a.containerNummer)),
            "6) " + (wert(a.kundenReferenz).isEmpty ? "Auftragsnummer Kunde" : wert(a.kundenReferenz))
        ]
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
        let ohneNull = kurz.hasPrefix("0") ? String(kurz.dropFirst()) : kurz
        let treffer = inhalt.first { n in
            if n == kurz || n == ohneNull { return true }
            if n.hasPrefix(ohneNull + ")") { return true }
            if n.hasPrefix(kurz), let naechstes = n.dropFirst(kurz.count).first, !naechstes.isNumber { return true }
            let klein = n.lowercased()
            return namen.contains { klein.contains($0) }
        }
        return dir.appending(path: treffer ?? kurz, directoryHint: .isDirectory)
    }

    /// Ist der Ordner selbst schon ein Jahresordner (heißt "2026" oder enthält Monatsordner wie "11) November")?
    private static func istJahresordner(_ dir: URL, jahr: String) -> Bool {
        if dir.lastPathComponent == jahr { return true }
        let inhalt = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        // nur Ordner wie "11) November" oder "11 November" zählen (beginnen mit Ziffer + Monatsname)
        return inhalt.contains { n in
            guard n.first?.isNumber == true else { return false }
            let klein = n.lowercased()
            return (monateDE + monateEN).contains { klein.contains($0) }
        }
    }

    static func monatsOrdner(fuer datum: Date) -> URL? {
        guard let basis else { return nil }
        let k = Calendar.current.dateComponents([.year, .month], from: datum)
        let jahrText = String(format: "%04ld", k.year ?? 0)
        let jahr = istJahresordner(basis, jahr: jahrText)
            ? basis
            : passenderOrdner(in: basis, kurz: jahrText, namen: [])
        let m = (k.month ?? 1) - 1
        guard (0..<12).contains(m) else { return nil }
        let monat = passenderOrdner(in: jahr, kurz: String(format: "%02ld", m + 1), namen: [monateDE[m], monateEN[m]])
        if FileManager.default.fileExists(atPath: monat.path) { return monat }
        // neuer Monat im CIF-Stil: "12) Dezember"
        return jahr.appending(path: "\(m + 1)) \(monateDE[m].capitalized)", directoryHint: .isDirectory)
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

    /// "202601001 : Ehrenkirchen 15.01.26" – im Finder "202601001 / Ehrenkirchen 15.01.26", wie bisher bei CIF
    static func ordnerName(fuer auftrag: Auftrag) -> String {
        let ort = bereinigt(auftrag.abholort)
        return ort.isEmpty
            ? "\(auftrag.nummer) : \(auftrag.abholdatum.kurz)"
            : "\(auftrag.nummer) : \(ort) \(auftrag.abholdatum.kurz)"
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
            ("Trucker", a.trucker?.name ?? ""),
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
        guard let monat = monatsOrdner(fuer: Nummernkreis.monat(aus: auftrag.nummer) ?? auftrag.datum) else {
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
            // Unterordner anlegen bzw. umbenennen, wenn sich Kunde, BC, Z-Nummer usw. geändert haben
            let vorhanden = (try? fm.contentsOfDirectory(atPath: ziel.path)) ?? []
            for name in unterordner(fuer: auftrag) {
                let nr = String(name.prefix(while: { $0 != ")" })) + ")"
                let neu = ziel.appending(path: name, directoryHint: .isDirectory)
                if let alt = vorhanden.first(where: { $0.hasPrefix(nr) }) {
                    if alt != name, !fm.fileExists(atPath: neu.path) {
                        try fm.moveItem(at: ziel.appending(path: alt), to: neu)
                    }
                } else {
                    try fm.createDirectory(at: neu, withIntermediateDirectories: true)
                }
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
        let vorhanden = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        if let nr, let name = vorhanden.first(where: { $0.hasPrefix(nr) }) { url.append(path: name) }
        NSWorkspace.shared.open(url)
    }

    /// Ziel-URL für ein Dokument: immer in "4) Dokumente" (wie bei CIF), falls der Auftragsordner existiert
    static func dokumentZiel(_ auftrag: Auftrag?, unterordner nr: String, dateiname: String) -> URL? {
        guard let auftrag, !auftrag.ordnerPfad.isEmpty,
              FileManager.default.fileExists(atPath: auftrag.ordnerPfad) else { return nil }
        var url = URL(fileURLWithPath: auftrag.ordnerPfad, isDirectory: true)
        let vorhanden = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        if let doku = vorhanden.first(where: { $0.localizedCaseInsensitiveContains("dokument") }) {
            url.append(path: doku, directoryHint: .isDirectory)
        } else if auftrag.ordnerVerwaltet {
            url.append(path: "4) Dokumente", directoryHint: .isDirectory)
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
