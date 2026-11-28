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

struct WochenplanView: View {
    @Query(sort: \Auftrag.abholdatum) private var auftraege: [Auftrag]
    @Binding var auswahl: PersistentIdentifier?
    @State private var wochenOffset = 0
    @State private var filter: SchrittKategorie?

    private var kalender: Calendar { Zeitraeume.kalender }

    private var wochenBeginn: Date {
        let diese = kalender.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
        return kalender.date(byAdding: .weekOfYear, value: wochenOffset, to: diese) ?? diese
    }

    private func liste(am tag: Date) -> [Auftrag] {
        auftraege.filter { a in
            kalender.isDate(a.abholdatum, inSameDayAs: tag)
                && a.status != .storniert
                && (filter == nil || (a.status.istOffen && a.naechsteKategorie == filter))
        }
    }

    /// Mo–Fr immer, Sa/So nur wenn dort etwas geladen wird
    private var tage: [Date] {
        (0..<7).compactMap { i -> Date? in
            guard let tag = kalender.date(byAdding: .day, value: i, to: wochenBeginn) else { return nil }
            return (i < 5 || !liste(am: tag).isEmpty) ? tag : nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button { wochenOffset -= 1 } label: { Image(systemName: "chevron.left") }
                    .help("Vorherige Woche")
                Text(Zeitraeume.zeitraum(fuer: wochenBeginn, nach: .kw).titel)
                    .font(.headline)
                    .lineLimit(1)
                Button { wochenOffset += 1 } label: { Image(systemName: "chevron.right") }
                    .help("Nächste Woche")
                if wochenOffset != 0 {
                    Button("Heute") { wochenOffset = 0 }
                }
                Spacer(minLength: 12)
                Picker("Wartet auf", selection: $filter) {
                    Text("Alle").tag(nil as SchrittKategorie?)
                    ForEach(SchrittKategorie.filterbar) { k in
                        Text(k.kurz).tag(k as SchrittKategorie?)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .help("Nur Aufträge zeigen, die auf diesen Schritt warten")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(tage, id: \.self) { tag in
                        TagesSpalte(tag: tag, auftraege: liste(am: tag), auswahl: $auswahl)
                    }
                }
                .padding(10)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .navigationTitle("Wochenplan")
    }
}

private struct TagesSpalte: View {
    let tag: Date
    let auftraege: [Auftrag]
    @Binding var auswahl: PersistentIdentifier?

    private var istHeute: Bool { Calendar.current.isDateInToday(tag) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tag.formatted(.dateTime.weekday(.abbreviated).day().month(.twoDigits).locale(deLocale)))
                    .font(.headline)
                    .foregroundStyle(istHeute ? Color.accentColor : Color.primary)
                Spacer()
                Text("\(auftraege.count)")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 1)
                    .background(Color.secondary.opacity(0.15), in: Capsule())
                    .foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(auftraege) { a in
                        Button {
                            auswahl = a.persistentModelID
                        } label: {
                            PlanKarte(auftrag: a, gewaehlt: auswahl == a.persistentModelID)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { StatusMenue(auftrag: a) }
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

    var body: some View {
        let k = auftrag.naechsteKategorie
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(auftrag.kunde?.name ?? "Kein Kunde")
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if auftrag.bcFehlt {
                    Text("BC fehlt")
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
            Text(auftrag.route)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            HStack(spacing: 5) {
                Circle().fill(k.farbe).frame(width: 7, height: 7)
                Text(auftrag.naechsterText)
                    .font(.caption)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 8)
                .fill(k.farbe)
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
