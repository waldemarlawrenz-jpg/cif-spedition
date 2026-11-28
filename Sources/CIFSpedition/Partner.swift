import SwiftUI
import SwiftData

/// Bereiche in „Kunden & Partner“
enum PartnerGruppe: String, CaseIterable, Identifiable {
    case kunden = "Kunden"
    case reedereien = "Reedereien"
    case trucker = "Trucker"
    case terminals = "Terminals"
    case depots = "Leerdepots"
    case ladestellen = "Ladestellen"
    case schiffe = "Schiffe"
    case sonstige = "Sonstige"
    var id: Self { self }

    var rollen: [PartnerRolle] {
        switch self {
        case .kunden: return [.kunde]
        case .reedereien: return [.frachtfuehrer, .agent]
        case .trucker: return [.trucker]
        case .terminals: return [.terminal]
        case .depots: return [.leerdepot]
        case .ladestellen: return [.ladestelle]
        case .schiffe: return [.schiff]
        case .sonstige: return [.sonstige]
        }
    }

    var symbol: String {
        switch self {
        case .kunden: return "person.2"
        case .reedereien: return "ferry"
        case .trucker: return "truck.box"
        case .terminals: return "building.2"
        case .depots: return "shippingbox"
        case .ladestellen: return "mappin.and.ellipse"
        case .schiffe: return "water.waves"
        case .sonstige: return "ellipsis.circle"
        }
    }
}

struct PartnerListe: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Partner.name) private var partner: [Partner]
    @Binding var auswahl: PersistentIdentifier?

    @State private var suche = ""
    @AppStorage("partnerGruppe") private var gruppeRaw = PartnerGruppe.kunden.rawValue
    @State private var loeschKandidat: Partner?

    private var gruppe: PartnerGruppe { PartnerGruppe(rawValue: gruppeRaw) ?? .kunden }

    private func anzahl(_ g: PartnerGruppe) -> Int {
        partner.filter { g.rollen.contains($0.rolle) }.count
    }

    private var gefiltert: [Partner] {
        let liste = partner.filter { p in
            gruppe.rollen.contains(p.rolle) &&
            (suche.isEmpty || [p.name, p.ort, p.land, p.ansprechpartner, p.email,
                               p.kundennummer > 0 ? String(p.kundennummer) : ""]
                .joined(separator: " ")
                .localizedCaseInsensitiveContains(suche))
        }
        switch gruppe {
        case .kunden:
            return liste.sorted { ($0.kundennummer == 0 ? Int.max : $0.kundennummer) < ($1.kundennummer == 0 ? Int.max : $1.kundennummer) }
        case .terminals, .depots, .schiffe, .ladestellen:
            return liste.sorted { ($0.ort, $0.name) < ($1.ort, $1.name) }
        default:
            return liste
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 6)], spacing: 6) {
                ForEach(PartnerGruppe.allCases) { g in
                    Button {
                        gruppeRaw = g.rawValue
                        auswahl = nil
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: g.symbol)
                            Text(g.rawValue).lineLimit(1)
                            Spacer(minLength: 2)
                            Text(String(anzahl(g)))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .font(.callout)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6)
                            .fill(g == gruppe ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.08)))
                        .foregroundStyle(g == gruppe ? Color.accentColor : Color.primary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(10)
            Divider()

            List(gefiltert, selection: $auswahl) { p in
                HStack(spacing: 8) {
                    if p.rolle == .kunde {
                        Text(p.kundennummer > 0 ? String(p.kundennummer) : "–")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .leading)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.name.isEmpty ? "Neuer Eintrag" : p.name).font(.headline).lineLimit(1)
                        let unter = [gruppe == .reedereien && p.rolle == .agent ? "Agent" : "",
                                     gruppe == .schiffe ? (p.ort.isEmpty ? "" : "Reederei \(p.ort)") : p.ort,
                                     gruppe == .schiffe ? "" : p.land == "Deutschland" ? "" : p.land]
                            .filter { !$0.isEmpty }
                            .joined(separator: " · ")
                        if !unter.isEmpty {
                            Text(unter)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(.vertical, 2)
                .contextMenu {
                    Button("Löschen …", role: .destructive) { loeschKandidat = p }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .searchable(text: $suche, prompt: "\(gruppe.rawValue) durchsuchen …")
        .navigationTitle("Kunden & Partner")
        .toolbar {
            ToolbarItem {
                Button {
                    neu(gruppe.rollen[0])
                } label: {
                    Label("Neu in \(gruppe.rawValue)", systemImage: "plus")
                }
                .help("Neuer Eintrag in \(gruppe.rawValue)")
            }
        }
        .confirmationDialog(
            "\(loeschKandidat?.name ?? "Eintrag") löschen?",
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
        if rolle == .schiff || rolle == .frachtfuehrer { p.land = "" }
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
