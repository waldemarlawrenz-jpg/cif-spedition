import SwiftUI
import AppKit

// MARK: - Dateien im Auftragsordner und Entwürfe zur Prüfung
//
// Liegt im Auftragsordner eine Datei mit „Draft“, „Entwurf“ oder „Proforma“ im Namen,
// wird sie als Entwurf erkannt. Mit einem Klick geht sie als Anhang an den Kunden zur Prüfung.
// Kommt nach 2 Tagen keine Freigabe, wird der Auftrag orange markiert.

struct AuftragsDatei: Identifiable, Hashable {
    var id: URL { url }
    let url: URL
    let name: String
    /// z. B. "4) Dokumente" – leer, wenn die Datei direkt im Auftragsordner liegt
    let unterordner: String
    let datum: Date

    var istEntwurf: Bool {
        let n = name.lowercased()
        return ["draft", "entwurf", "proforma", "pro forma"].contains { n.contains($0) }
    }
}

enum AuftragsDateien {
    /// Zwischenspeicher, damit die Liste nicht bei jedem Neuzeichnen die Festplatte liest
    private static var cache: [String: (zeit: Date, dateien: [AuftragsDatei])] = [:]

    /// Alle Dateien im Auftragsordner und eine Ebene darunter (neueste zuerst)
    static func lesen(_ a: Auftrag, frisch: Bool = false) -> [AuftragsDatei] {
        guard !a.ordnerPfad.isEmpty else { return [] }
        if !frisch, let c = cache[a.ordnerPfad], Date().timeIntervalSince(c.zeit) < 60 {
            return c.dateien
        }
        let fm = FileManager.default
        let haupt = URL(fileURLWithPath: a.ordnerPfad, isDirectory: true)
        var ergebnis: [AuftragsDatei] = []
        let schluessel: [URLResourceKey] = [.isDirectoryKey, .contentModificationDateKey]
        func eintraege(_ ordner: URL) -> [URL] {
            (try? fm.contentsOfDirectory(at: ordner, includingPropertiesForKeys: schluessel,
                                         options: [.skipsHiddenFiles])) ?? []
        }
        for url in eintraege(haupt) {
            let werte = try? url.resourceValues(forKeys: Set(schluessel))
            if werte?.isDirectory == true {
                for datei in eintraege(url) {
                    let w = try? datei.resourceValues(forKeys: Set(schluessel))
                    guard w?.isDirectory != true else { continue }
                    ergebnis.append(AuftragsDatei(url: datei, name: datei.lastPathComponent,
                                                  unterordner: url.lastPathComponent,
                                                  datum: w?.contentModificationDate ?? .distantPast))
                }
            } else if url.lastPathComponent != "Auftragsinfo.txt" {
                ergebnis.append(AuftragsDatei(url: url, name: url.lastPathComponent, unterordner: "",
                                              datum: werte?.contentModificationDate ?? .distantPast))
            }
        }
        ergebnis.sort { $0.datum > $1.datum }
        cache[a.ordnerPfad] = (Date(), ergebnis)
        return ergebnis
    }
}

extension Auftrag {
    static let entwurfMailArt = "Entwurf zur Prüfung"

    /// Dateinamen, die schon zur Prüfung an den Kunden gingen
    var gesendeteEntwuerfe: Set<String> {
        Set(mails.filter { $0.art == Auftrag.entwurfMailArt }.flatMap { $0.dateien ?? [] })
    }

    /// Entwürfe im Ordner, die noch nicht an den Kunden geschickt wurden
    var offeneEntwuerfe: [AuftragsDatei] {
        guard status.istOffen else { return [] }
        let gesendet = gesendeteEntwuerfe
        return AuftragsDateien.lesen(self).filter { $0.istEntwurf && !gesendet.contains($0.name) }
    }

    /// Entwurf ist beim Kunden, Freigabe steht noch aus
    var wartetAufFreigabe: Bool {
        letzteMail(Auftrag.entwurfMailArt) != nil && !istErledigt("blEntwurf") && status.istOffen
    }

    /// Seit mehr als 2 Tagen keine Freigabe
    var freigabeOffen: Bool {
        guard wartetAufFreigabe, let m = letzteMail(Auftrag.entwurfMailArt) else { return false }
        return Date().timeIntervalSince(m.am) > 2 * 24 * 3600
    }
}

// MARK: - Kleine Hinweise in Liste und Karten

struct EntwurfSymbole: View {
    let auftrag: Auftrag

    var body: some View {
        HStack(spacing: 4) {
            if !auftrag.offeneEntwuerfe.isEmpty {
                Image(systemName: "doc.badge.plus")
                    .foregroundStyle(.orange)
                    .help("Neuer Entwurf im Ordner – noch nicht an den Kunden geschickt")
            }
            if auftrag.freigabeOffen {
                Text("Freigabe offen")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color.orange, in: Capsule())
                    .help("Entwurf seit mehr als 2 Tagen beim Kunden, noch keine Freigabe")
            } else if auftrag.wartetAufFreigabe {
                Image(systemName: "clock.badge.questionmark")
                    .foregroundStyle(.secondary)
                    .help("Entwurf beim Kunden zur Prüfung")
            }
        }
    }
}

// MARK: - Hinweis oben im Auftrag

struct EntwurfHinweis: View {
    let auftrag: Auftrag
    @State private var zaehler = 0

    var body: some View {
        let offen = auftrag.offeneEntwuerfe
        if !offen.isEmpty {
            Section {
                HStack(spacing: 10) {
                    Image(systemName: "doc.badge.plus")
                        .font(.title3)
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(offen.count == 1 ? "Neuer Entwurf im Ordner" : "\(offen.count) neue Entwürfe im Ordner")
                            .font(.headline)
                        Text(offen.map(\.name).joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer()
                    Button {
                        AuftragsMail.entwurfZurPruefung(auftrag, dateien: offen)
                        zaehler += 1
                    } label: {
                        Label("Zur Prüfung an Kunden …", systemImage: "envelope")
                    }
                    .buttonStyle(.borderedProminent)
                }
                .id(zaehler)
            }
        } else if auftrag.freigabeOffen {
            Section {
                Label("Entwurf seit mehr als 2 Tagen beim Kunden – Freigabe nachfassen", systemImage: "clock.badge.exclamationmark")
                    .foregroundStyle(.orange)
            }
        }
    }
}

// MARK: - Dateiliste im Bereich „Dokumente & Ordner“

struct DokumentListe: View {
    let auftrag: Auftrag
    @State private var dateien: [AuftragsDatei] = []
    @State private var markiert: Set<URL> = []

    var body: some View {
        Section {
            if auftrag.ordnerPfad.isEmpty {
                Text("Noch kein Auftragsordner verknüpft.").foregroundStyle(.secondary)
            } else if dateien.isEmpty {
                Text("Keine Dateien im Auftragsordner.").foregroundStyle(.secondary)
            }
            let gesendet = auftrag.gesendeteEntwuerfe
            ForEach(dateien) { d in
                HStack(spacing: 8) {
                    Toggle("Auswählen", isOn: Binding(
                        get: { markiert.contains(d.url) },
                        set: { neu in
                            if neu { _ = markiert.insert(d.url) } else { _ = markiert.remove(d.url) }
                        }
                    ))
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    Image(systemName: d.istEntwurf ? "doc.badge.clock" : "doc")
                        .foregroundStyle(d.istEntwurf ? Color.orange : Color.secondary)
                    Text(d.name).lineLimit(1).truncationMode(.middle)
                    if d.istEntwurf {
                        Text(gesendet.contains(d.name) ? "beim Kunden" : "Entwurf")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background((gesendet.contains(d.name) ? Color.secondary : Color.orange).opacity(0.18),
                                        in: Capsule())
                            .foregroundStyle(gesendet.contains(d.name) ? Color.secondary : Color.orange)
                    }
                    Spacer(minLength: 6)
                    Text(d.unterordner).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Text(d.datum.kurz).font(.caption).foregroundStyle(.tertiary).monospacedDigit()
                }
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { NSWorkspace.shared.open(d.url) }
                .help("Doppelklick: Datei öffnen")
            }
            if !dateien.isEmpty {
                HStack {
                    Button {
                        let auswahl = dateien.filter { markiert.contains($0.url) }
                        AuftragsMail.entwurfZurPruefung(auftrag, dateien: auswahl)
                        markiert = []
                    } label: {
                        Label(markiert.isEmpty ? "Zur Prüfung an Kunden …" : "Zur Prüfung an Kunden (\(markiert.count)) …",
                              systemImage: "envelope")
                    }
                    .disabled(markiert.isEmpty)
                    Spacer()
                    Button("Aktualisieren") { laden(frisch: true) }
                }
            }
        } header: {
            Text("Dateien im Auftragsordner")
        } footer: {
            Text("Doppelklick öffnet die Datei. Dateien mit „Draft“, „Entwurf“ oder „Proforma“ im Namen werden als Entwurf erkannt.")
        }
        .onAppear { laden(frisch: true) }
    }

    private func laden(frisch: Bool) {
        dateien = AuftragsDateien.lesen(auftrag, frisch: frisch)
        // noch nicht gesendete Entwürfe gleich vormerken
        let gesendet = auftrag.gesendeteEntwuerfe
        markiert = Set(dateien.filter { $0.istEntwurf && !gesendet.contains($0.name) }.map(\.url))
    }
}
