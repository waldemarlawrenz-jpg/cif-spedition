import Foundation
import AppKit

// MARK: - Selbst-Update ohne Administrator-Passwort
//
// Die App liegt in ~/Applications (gehört dem Benutzer). Neue Versionen holt sie sich
// aus dem neuesten GitHub-Release (wird bei jedem Push automatisch gebaut) und ersetzt
// sich selbst. Die Daten (Application Support) bleiben dabei unverändert.

enum Updater {
    static let repo = "waldemarlawrenz-jpg/cif-spedition"
    static var dmgURL: URL { URL(string: "https://github.com/\(repo)/releases/latest/download/CIF-Spedition.dmg")! }
    static var versionURL: URL { URL(string: "https://github.com/\(repo)/releases/latest/download/version.txt")! }

    enum Fehler: LocalizedError {
        case download
        case befehl(String)
        var errorDescription: String? {
            switch self {
            case .download: "Die neue Version konnte nicht geladen werden."
            case .befehl(let b): "Installation fehlgeschlagen (\(b))."
            }
        }
    }

    /// Build-Nummer dieser App (CFBundleVersion, = Nummer des GitHub-Builds)
    static var eigenerBuild: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
    }

    /// ~/Applications – der eigene Programme-Ordner des Benutzers
    static var benutzerProgramme: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications", directoryHint: .isDirectory)
    }
    static var ziel: URL { benutzerProgramme.appending(path: "CIF Spedition.app", directoryHint: .isDirectory) }

    static var istAppPaket: Bool { Bundle.main.bundleURL.pathExtension == "app" }
    static var laeuftAusBenutzerProgramme: Bool {
        Bundle.main.bundleURL.resolvingSymlinksInPath().path == ziel.resolvingSymlinksInPath().path
    }

    static func neuesterBuild() async -> Int? {
        var anfrage = URLRequest(url: versionURL)
        anfrage.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (daten, antwort) = try? await URLSession.shared.data(for: anfrage),
              (antwort as? HTTPURLResponse)?.statusCode == 200,
              let text = String(data: daten, encoding: .utf8) else { return nil }
        return Int(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Kopiert ein App-Paket nach ~/Applications und ersetzt die alte Version
    static func installieren(von quelle: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: benutzerProgramme, withIntermediateDirectories: true)
        let neu = benutzerProgramme.appending(path: "CIF Spedition (neu).app", directoryHint: .isDirectory)
        if fm.fileExists(atPath: neu.path) { try fm.removeItem(at: neu) }
        try ausfuehren("/usr/bin/ditto", [quelle.path, neu.path])
        try? ausfuehren("/usr/bin/xattr", ["-dr", "com.apple.quarantine", neu.path])
        if fm.fileExists(atPath: ziel.path) {
            _ = try fm.replaceItemAt(ziel, withItemAt: neu)
        } else {
            try fm.moveItem(at: neu, to: ziel)
        }
    }

    /// Neueste Version aus dem GitHub-Release laden und installieren
    static func updateLadenUndInstallieren() async throws {
        let fm = FileManager.default
        let (datei, antwort) = try await URLSession.shared.download(from: dmgURL)
        guard (antwort as? HTTPURLResponse)?.statusCode == 200 else { throw Fehler.download }
        let tmp = fm.temporaryDirectory
        let dmg = tmp.appending(path: "CIF-Spedition-\(UUID().uuidString).dmg")
        try fm.moveItem(at: datei, to: dmg)
        let mount = tmp.appending(path: "cif-update-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fm.createDirectory(at: mount, withIntermediateDirectories: true)
        try ausfuehren("/usr/bin/hdiutil", ["attach", dmg.path, "-nobrowse", "-readonly", "-mountpoint", mount.path])
        defer {
            try? ausfuehren("/usr/bin/hdiutil", ["detach", mount.path, "-force"])
            try? fm.removeItem(at: dmg)
        }
        try installieren(von: mount.appending(path: "CIF Spedition.app", directoryHint: .isDirectory))
    }

    /// Startet die installierte Version neu (kurz nachdem sich diese beendet hat)
    static func neuStarten() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", ziel.path]
        try? p.run()
        NSApp.terminate(nil)
    }

    private static func ausfuehren(_ programm: String, _ argumente: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: programm)
        p.arguments = argumente
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else {
            throw Fehler.befehl(URL(fileURLWithPath: programm).lastPathComponent)
        }
    }
}

// MARK: - Dialoge

@MainActor
enum UpdateDialog {
    /// Beim Start: erst in ~/Applications umziehen, dann still nach Updates schauen
    static func beimStart() async {
        guard Updater.istAppPaket else { return }
        if !Updater.laeuftAusBenutzerProgramme {
            umziehenAnbieten()
            return
        }
        await pruefen(stumm: true)
    }

    static func umziehenAnbieten() {
        let a = NSAlert()
        a.messageText = "CIF Spedition in deinen Programme-Ordner installieren?"
        a.informativeText = "Dann installierst du neue Versionen mit einem Klick – ohne Administrator-Passwort. Die App liegt danach unter „Benutzer › Programme“. Tipp: nach dem Neustart im Dock behalten."
        a.addButton(withTitle: "Installieren")
        a.addButton(withTitle: "Später")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        do {
            try Updater.installieren(von: Bundle.main.bundleURL)
            Updater.neuStarten()
        } catch {
            hinweis("Installation fehlgeschlagen", error.localizedDescription)
        }
    }

    static func pruefen(stumm: Bool) async {
        guard let neu = await Updater.neuesterBuild() else {
            if !stumm { hinweis("Keine Verbindung", "Der Update-Server ist gerade nicht erreichbar.") }
            return
        }
        guard neu > Updater.eigenerBuild || !Updater.laeuftAusBenutzerProgramme else {
            if !stumm { hinweis("Alles aktuell", "Du hast die neueste Version (Build \(Updater.eigenerBuild)).") }
            return
        }
        let a = NSAlert()
        a.messageText = "Neue Version verfügbar"
        a.informativeText = "Build \(neu) ist da (installiert: Build \(Updater.eigenerBuild)). Jetzt aktualisieren? Die App startet danach neu, deine Daten bleiben erhalten."
        a.addButton(withTitle: "Aktualisieren")
        a.addButton(withTitle: "Später")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        do {
            try await Updater.updateLadenUndInstallieren()
            Updater.neuStarten()
        } catch {
            hinweis("Update fehlgeschlagen", error.localizedDescription)
        }
    }

    private static func hinweis(_ titel: String, _ text: String) {
        let a = NSAlert()
        a.messageText = titel
        a.informativeText = text
        a.runModal()
    }
}
