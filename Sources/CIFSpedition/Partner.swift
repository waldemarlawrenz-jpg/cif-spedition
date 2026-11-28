import SwiftUI
import SwiftData

struct PartnerListe: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Partner.name) private var partner: [Partner]
    @Binding var auswahl: PersistentIdentifier?

    @State private var suche = ""
    @State private var rolleFilter: PartnerRolle?
    @State private var loeschKandidat: Partner?

    private var gefiltert: [Partner] {
        partner.filter { p in
            (rolleFilter == nil || p.rolle == rolleFilter) &&
            (suche.isEmpty || [p.name, p.ort, p.land, p.ansprechpartner, p.email, p.kundennummer > 0 ? "\(p.kundennummer)" : ""]
                .joined(separator: " ")
                .localizedCaseInsensitiveContains(suche))
        }
    }

    var body: some View {
        List(gefiltert, selection: $auswahl) { p in
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if p.rolle == .kunde, p.kundennummer > 0 {
                        Text("\(p.kundennummer)").monospacedDigit().foregroundStyle(.secondary)
                    }
                    Text(p.name.isEmpty ? "Neuer Partner" : p.name)
                }
                .font(.headline)
                HStack {
                    Text(p.rolle.rawValue)
                    if !p.ort.isEmpty { Text("· \(p.ort)") }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
            .contextMenu {
                Button("Löschen …", role: .destructive) { loeschKandidat = p }
            }
        }
        .searchable(text: $suche, prompt: "Name, Ort, Kontakt …")
        .navigationTitle("Kunden & Partner")
        .toolbar {
            ToolbarItem {
                Picker("Rolle", selection: $rolleFilter) {
                    Text("Alle").tag(nil as PartnerRolle?)
                    Divider()
                    ForEach(PartnerRolle.allCases) { r in Text(r.rawValue).tag(r as PartnerRolle?) }
                }
                .pickerStyle(.menu)
            }
            ToolbarItem {
                Menu {
                    ForEach(PartnerRolle.allCases) { r in
                        Button(r.rawValue) { neu(r) }
                    }
                } label: {
                    Label("Neuer Partner", systemImage: "plus")
                }
            }
        }
        .confirmationDialog(
            "\(loeschKandidat?.name ?? "Partner") löschen?",
            isPresented: Binding(get: { loeschKandidat != nil }, set: { if !$0 { loeschKandidat = nil } }),
            presenting: loeschKandidat
        ) { p in
            Button("Löschen", role: .destructive) {
                if auswahl == p.persistentModelID { auswahl = nil }
                context.delete(p)
                try? context.save()
            }
        } message: { _ in
            Text("Aufträge bleiben erhalten, verlieren aber die Zuordnung.")
        }
    }

    private func neu(_ rolle: PartnerRolle) {
        let p = Partner(name: "", rolle: rolle)
        context.insert(p)
        try? context.save()
        Kundennummern.vergeben(context)
        auswahl = p.persistentModelID
    }
}

struct PartnerDetail: View {
    @Bindable var partner: Partner

    var body: some View {
        Form {
            Section("Stammdaten") {
                TextField("Firmenname", text: $partner.name)
                if partner.rolle == .kunde {
                    TextField("Kundennummer", value: $partner.kundennummer, format: .number.grouping(.never))
                }
                Picker("Rolle", selection: $partner.rolle) {
                    ForEach(PartnerRolle.allCases) { Text($0.rawValue).tag($0) }
                }
                TextField("USt-IdNr.", text: $partner.ustId)
            }
            Section("Adresse") {
                TextField("Straße", text: $partner.strasse)
                TextField("PLZ", text: $partner.plz)
                TextField("Ort", text: $partner.ort)
                TextField("Land", text: $partner.land)
            }
            Section("Kontakt") {
                TextField("Ansprechpartner", text: $partner.ansprechpartner)
                TextField("Telefon", text: $partner.telefon)
                TextField("E-Mail", text: $partner.email)
                if let url = URL(string: "mailto:\(partner.email)"), partner.email.contains("@") {
                    Link("E-Mail schreiben", destination: url)
                }
            }
            Section("Notizen") {
                TextEditor(text: $partner.notizen).frame(minHeight: 70)
            }
            Section("Aufträge (\(partner.alleAuftraege.count))") {
                if partner.alleAuftraege.isEmpty {
                    Text("Noch keine Aufträge").foregroundStyle(.secondary)
                }
                ForEach(partner.alleAuftraege) { a in
                    HStack {
                        Text(a.nummer).monospacedDigit()
                        Text(a.route).foregroundStyle(.secondary)
                        Spacer()
                        Text(a.summeVerkauf.euro).monospacedDigit()
                        StatusBadge(text: a.status.rawValue, farbe: a.status.farbe)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(partner.name.isEmpty ? "Neuer Partner" : partner.name)
    }
}
