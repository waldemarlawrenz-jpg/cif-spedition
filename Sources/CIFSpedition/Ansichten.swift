import SwiftUI
import SwiftData

// MARK: - Kopf im Auftrag: alles Wichtige auf einen Blick, Status mit einem Klick

struct AuftragKopf: View {
    let auftrag: Auftrag

    private let hauptStatus: [AuftragStatus] = [.angelegt, .angeboten, .gebucht, .unterwegs, .zugestellt, .abgerechnet]

    private var kw: Int { Zeitraeume.kalender.component(.weekOfYear, from: auftrag.abholdatum) }

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 28) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Auftrag · KW \(kw)").font(.caption).foregroundStyle(.secondary)
                        Text(auftrag.nummer)
                            .font(.system(size: 26, weight: .bold))
                            .monospacedDigit()
                            .textSelection(.enabled)
                    }
                    info("Kunde", auftrag.kunde?.name ?? "–")
                    info("Route", auftrag.route)
                    info("Verladung", auftrag.abholdatum.deutsch)
                    info("Trucker", auftrag.trucker?.name ?? "noch offen")
                    Spacer(minLength: 0)
                }

                // Status: ein Klick genügt
                HStack(spacing: 6) {
                    ForEach(hauptStatus) { s in
                        let aktiv = auftrag.status == s
                        Button {
                            auftrag.status = s
                        } label: {
                            Text(s.rawValue)
                                .font(.callout.weight(aktiv ? .semibold : .regular))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(aktiv ? s.farbe.opacity(0.2) : Color.secondary.opacity(0.08), in: Capsule())
                                .foregroundStyle(aktiv ? s.farbe : Color.primary)
                        }
                        .buttonStyle(.plain)
                        .help("Status auf „\(s.rawValue)“ setzen")
                    }
                    Menu("Mehr") {
                        Button("Storniert") { auftrag.status = .storniert }
                        Button("Archiviert") { auftrag.status = .archiviert }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    if auftrag.status == .storniert || auftrag.status == .archiviert {
                        StatusBadge(text: auftrag.status.rawValue, farbe: auftrag.status.farbe)
                    }
                }

                // Fortschritt der Arbeitsschritte
                HStack(spacing: 4) {
                    ForEach(auftrag.ablauf) { v in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(auftrag.istErledigt(v.id) ? Color.green
                                  : (v.id == auftrag.naechsterSchritt?.id ? v.kategorie.farbe : Color.secondary.opacity(0.2)))
                            .frame(height: 7)
                            .help(v.titel)
                    }
                }
                HStack(spacing: 6) {
                    Text("\(auftrag.erledigteSchritte) von \(auftrag.ablauf.count) erledigt")
                    if let n = auftrag.naechsterSchritt {
                        Text("· Als Nächstes:")
                        Text(n.titel).bold().foregroundStyle(n.kategorie.farbe)
                        Button("Erledigt") { auftrag.setzeSchritt(n.id, erledigt: true) }
                            .controlSize(.small)
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
        }
    }

    private func info(_ titel: String, _ wert: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(titel).font(.caption).foregroundStyle(.secondary)
            Text(wert).font(.title3.weight(.semibold)).lineLimit(1)
        }
    }
}

// MARK: - Rechtsklick-Menü für Aufträge (Liste und Wochenplan)

struct StatusMenue: View {
    let auftrag: Auftrag

    var body: some View {
        if let n = auftrag.naechsterSchritt {
            Button("Erledigt: \(n.titel)") { auftrag.setzeSchritt(n.id, erledigt: true) }
        }
        Menu("Status") {
            ForEach(AuftragStatus.allCases) { s in
                Button {
                    auftrag.status = s
                } label: {
                    if auftrag.status == s {
                        Label(s.rawValue, systemImage: "checkmark")
                    } else {
                        Text(s.rawValue)
                    }
                }
            }
        }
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
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { wochenOffset -= 1 } label: { Image(systemName: "chevron.left") }
                    .help("Vorherige Woche")
                Text(Zeitraeume.zeitraum(fuer: wochenBeginn, nach: .kw).titel)
                    .font(.headline)
                    .frame(minWidth: 230)
                Button { wochenOffset += 1 } label: { Image(systemName: "chevron.right") }
                    .help("Nächste Woche")
                Button("Heute") { wochenOffset = 0 }
                    .disabled(wochenOffset == 0)
                Spacer()
                Text("Wartet auf:").foregroundStyle(.secondary)
                Picker("Wartet auf", selection: $filter) {
                    Text("Alle").tag(nil as SchrittKategorie?)
                    ForEach(SchrittKategorie.filterbar) { k in
                        Text(k.rawValue).tag(k as SchrittKategorie?)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            .padding(12)
            .background(.bar)

            HStack(spacing: 16) {
                ForEach(SchrittKategorie.allCases) { k in
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 2).fill(k.farbe).frame(width: 10, height: 10)
                        Text(k == .fertig ? "Alles erledigt" : k.rawValue + " offen")
                    }
                }
                Spacer()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(tage, id: \.self) { tag in
                        TagesSpalte(tag: tag, auftraege: liste(am: tag), auswahl: $auswahl)
                    }
                }
                .padding([.horizontal, .bottom], 12)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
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
                Text(auftraege.count == 1 ? "1 Verladung" : "\(auftraege.count) Verladungen")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVStack(spacing: 8) {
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
        .padding(10)
        .frame(width: 230)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.secondary.opacity(istHeute ? 0.14 : 0.07), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct PlanKarte: View {
    let auftrag: Auftrag
    let gewaehlt: Bool

    var body: some View {
        let k = auftrag.naechsteKategorie
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(auftrag.nummer).font(.caption.bold()).monospacedDigit()
                Spacer()
                Text("\(auftrag.erledigteSchritte)/\(auftrag.ablauf.count)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(auftrag.kunde?.name ?? "Kein Kunde")
                .font(.callout.weight(.semibold))
                .lineLimit(1)
            Text(auftrag.route)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if !auftrag.containerNummer.isEmpty {
                Text(auftrag.containerNummer)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            if let t = auftrag.trucker {
                Label(t.name, systemImage: "truck.box")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(auftrag.naechsterSchritt?.titel ?? "Alles erledigt")
                .font(.caption.weight(.semibold))
                .foregroundStyle(k.farbe)
                .lineLimit(2)
        }
        .padding(10)
        .padding(.top, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
        .overlay(alignment: .top) {
            UnevenRoundedRectangle(topLeadingRadius: 9, topTrailingRadius: 9)
                .fill(k.farbe)
                .frame(height: 4)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 9)
                .stroke(gewaehlt ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: gewaehlt ? 2 : 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 9))
    }
}

// MARK: - Trucker auswählen oder direkt neu anlegen

struct TruckerAuswahl: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Partner.name) private var partner: [Partner]
    let auftrag: Auftrag
    @State private var neuAnlegen = false

    private var trucker: [Partner] { partner.filter { $0.rolle == .trucker } }

    var body: some View {
        LabeledContent("Trucker") {
            HStack {
                Picker("Trucker", selection: Binding(get: { auftrag.trucker }, set: { auftrag.trucker = $0 })) {
                    Text("– noch keiner –").tag(nil as Partner?)
                    ForEach(trucker) { t in
                        Text(t.ort.isEmpty ? t.name : "\(t.name) · \(t.ort)").tag(t as Partner?)
                    }
                }
                .labelsHidden()
                Button("Neuer Trucker …") { neuAnlegen = true }
            }
        }
        .sheet(isPresented: $neuAnlegen) {
            NeuerTruckerSheet { t in
                context.insert(t)
                auftrag.trucker = t
                try? context.save()
            }
        }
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
