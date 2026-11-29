import SwiftUI
import SwiftData

// MARK: - Menü für Aufträge (Rechtsklick in Liste und Wochenplan, „…“ im Auftrag)
//
// Der Status ergibt sich aus den Schritten. Von Hand gibt es nur noch Stornieren,
// Archivieren und Wieder öffnen.

struct StatusMenue: View {
    let auftrag: Auftrag

    var body: some View {
        if auftrag.status.istOffen, let n = auftrag.naechsterSchritt {
            Button("Erledigt: \(n.titel)") { auftrag.setzeSchritt(n.id, erledigt: true) }
            Divider()
        }
        if auftrag.status == .storniert || auftrag.status == .archiviert {
            Button("Wieder öffnen") { auftrag.wiederOeffnen() }
        } else {
            Button("Archivieren") { auftrag.status = .archiviert }
            Button("Stornieren") { auftrag.status = .storniert }
        }
        Divider()
        Button("Ordner im Finder öffnen") { AuftragsOrdner.oeffnen(auftrag) }
            .disabled(auftrag.ordnerPfad.isEmpty)
    }
}

// MARK: - Wochenplan: Tage als Spalten, Aufträge als Karten am Ladetag
//
// Eine Darstellung der Auftragsliste (Zeilen · Karten · Woche). Woche, Filter und Suche
// kommen von dort – hier werden nur die Aufträge der Woche auf die Tage verteilt.

struct WochenplanView: View {
    /// Aufträge der Woche (schon gefiltert)
    let auftraege: [Auftrag]
    /// Irgendein Tag der gezeigten Woche
    let woche: Date
    @Binding var auswahl: PersistentIdentifier?
    /// Einzeilige Karten (für Tage mit sehr vielen Verladungen)
    var kompakt = false

    private var kalender: Calendar { Zeitraeume.kalender }

    private var wochenBeginn: Date {
        kalender.dateInterval(of: .weekOfYear, for: woche)?.start ?? woche
    }

    private func liste(am tag: Date) -> [Auftrag] {
        auftraege
            .filter { kalender.isDate($0.abholdatum, inSameDayAs: tag) }
            .sorted { $0.nummer < $1.nummer }
    }

    /// Mo–Fr immer, Sa/So nur wenn dort etwas geladen wird
    private var tage: [Date] {
        (0..<7).compactMap { i -> Date? in
            guard let tag = kalender.date(byAdding: .day, value: i, to: wochenBeginn) else { return nil }
            return (i < 5 || !liste(am: tag).isEmpty) ? tag : nil
        }
    }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(tage, id: \.self) { tag in
                    TagesSpalte(tag: tag, auftraege: liste(am: tag), auswahl: $auswahl, kompakt: kompakt)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct TagesSpalte: View {
    let tag: Date
    let auftraege: [Auftrag]
    @Binding var auswahl: PersistentIdentifier?
    var kompakt = false
    @AppStorage(AuftragFenster.einstellung) private var imFenster = false
    @Environment(\.openWindow) private var openWindow

    private var istHeute: Bool { Calendar.current.isDateInToday(tag) }

    /// Wie viele Aufträge an diesem Tag noch ohne Buchungsnummer sind
    private var bcFehlt: Int { auftraege.filter(\.bcFehlt).count }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tag.formatted(.dateTime.weekday(.abbreviated).day().month(.twoDigits).locale(deLocale)))
                    .font(.headline)
                    .foregroundStyle(istHeute ? Color.accentColor : Color.primary)
                Spacer()
                if bcFehlt > 0 {
                    Text("\(bcFehlt) BC")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Color.red.opacity(0.15), in: Capsule())
                        .foregroundStyle(.red)
                        .help("\(bcFehlt) Aufträge ohne Buchungsnummer (BC)")
                }
                Text("\(auftraege.count)")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 1)
                    .background(Color.secondary.opacity(0.15), in: Capsule())
                    .foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVStack(spacing: kompakt ? 3 : 6) {
                    ForEach(auftraege) { a in
                        PlanKarte(auftrag: a, gewaehlt: auswahl == a.persistentModelID, kompakt: kompakt)
                            .onTapGesture(count: 2) {
                                openWindow(id: AuftragFenster.kennung, value: a.persistentModelID)
                            }
                            .onTapGesture {
                                auswahl = a.persistentModelID
                                if imFenster { openWindow(id: AuftragFenster.kennung, value: a.persistentModelID) }
                            }
                            .contextMenu {
                                Button("In eigenem Fenster öffnen") {
                                    openWindow(id: AuftragFenster.kennung, value: a.persistentModelID)
                                }
                                Divider()
                                StatusMenue(auftrag: a)
                            }
                    }
                    if auftraege.isEmpty {
                        Text("Keine Verladung")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 6)
                    }
                }
            }
        }
        .padding(8)
        .frame(width: 200)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.secondary.opacity(istHeute ? 0.14 : 0.07), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct PlanKarte: View {
    let auftrag: Auftrag
    let gewaehlt: Bool
    /// Nur die erste Zeile (Kunde, BC-Hinweis, Nummer) – Route und nächster Schritt stehen im Tooltip
    var kompakt = false

    var body: some View {
        let farbe = auftrag.naechsteFarbe
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(auftrag.kunde?.name ?? "Kein Kunde")
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if auftrag.bcFehlt {
                    Text("BC fehlt")
                        .help("Die Buchungsnummer (BC) der Reederei fehlt noch")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.red, in: Capsule())
                }
                Text(String(auftrag.nummer.suffix(3)))
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .help(auftrag.nummer)
            }
            if !kompakt {
                Text(auftrag.route)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Circle().fill(farbe).frame(width: 7, height: 7)
                    Text(auftrag.naechsterText)
                        .font(.caption)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, kompakt ? 3 : 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(auftrag.status == .abgerechnet ? Color.green.opacity(0.2) : Color(nsColor: .controlBackgroundColor),
                    in: RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 8)
                .fill(farbe)
                .frame(width: 3)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(gewaehlt ? Color.accentColor : Color.secondary.opacity(0.18), lineWidth: gewaehlt ? 2 : 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .help(hilfe)
    }

    private var hilfe: String {
        var teile = [auftrag.nummer]
        if kompakt { teile += [auftrag.route, "Als Nächstes: " + auftrag.naechsterText] }
        if !auftrag.containerNummer.isEmpty { teile.append(auftrag.containerNummer) }
        if let t = auftrag.trucker { teile.append("Trucker: " + t.name) }
        return teile.joined(separator: " · ")
    }
}

struct NeuerTruckerSheet: View {
    @Environment(\.dismiss) private var dismiss
    var anlegen: (Partner) -> Void

    @State private var name = ""
    @State private var ansprechpartner = ""
    @State private var telefon = ""
    @State private var email = ""
    @State private var ort = ""
    @State private var notizen = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Neuer Trucker").font(.title2.bold())
            Form {
                TextField("Firma / Name", text: $name)
                TextField("Ansprechpartner / Disponent", text: $ansprechpartner)
                TextField("Telefon", text: $telefon)
                TextField("E-Mail", text: $email)
                TextField("Ort", text: $ort)
                TextField("Notizen (z. B. Kennzeichen, Preise, Fahrzeuge)", text: $notizen, axis: .vertical)
                    .lineLimit(2...4)
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Abbrechen") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Anlegen") {
                    let t = Partner(name: name.trimmingCharacters(in: .whitespaces), rolle: .trucker)
                    t.ansprechpartner = ansprechpartner
                    t.telefon = telefon
                    t.email = email
                    t.ort = ort
                    t.notizen = notizen
                    anlegen(t)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}
