import SwiftUI
import SwiftData

// MARK: - Kundennummern

enum Kundennummern {
    static let start = 1001

    /// Gibt allen Kunden ohne Nummer die nächste freie Nummer (ältere/alphabetisch zuerst)
    static func vergeben(_ context: ModelContext) {
        let alle = (try? context.fetch(FetchDescriptor<Partner>())) ?? []
        let kunden = alle.filter { $0.rolle == .kunde }
        var naechste = max(start - 1, kunden.map(\.kundennummer).max() ?? 0) + 1
        let ohne = kunden.filter { $0.kundennummer == 0 }
            .sorted { ($0.erstelltAm, $0.name) < ($1.erstelltAm, $1.name) }
        guard !ohne.isEmpty else { return }
        for k in ohne {
            k.kundennummer = naechste
            naechste += 1
        }
        try? context.save()
    }
}

// MARK: - Leerdepots und Terminals (einmalig angelegt, im Bereich Kunden & Partner änderbar)

enum Stammadressen {
    private static let schluessel = "stammadressenAngelegtV1"

    private struct Eintrag {
        let name: String
        let ort: String
        let land: String
        let rolle: PartnerRolle
        /// Woran ein schon vorhandener Eintrag erkannt wird (z. B. "cosco" für "COSCO Shipping Lines")
        var suche: String? = nil
    }

    private static func reederei(_ name: String, _ suche: String) -> Eintrag {
        Eintrag(name: name, ort: "", land: "", rolle: .frachtfuehrer, suche: suche)
    }

    /// Bei Schiffen steht die Reederei im Feld "Ort" (wird in den Listen davor angezeigt)
    private static func schiff(_ name: String, _ reederei: String) -> Eintrag {
        Eintrag(name: name, ort: reederei, land: "", rolle: .schiff)
    }

    private static let liste: [Eintrag] = [
        // Reedereien
        reederei("MSC Mediterranean Shipping Company", "msc"),
        reederei("Maersk", "maersk"),
        reederei("CMA CGM", "cma"),
        reederei("COSCO Shipping Lines", "cosco"),
        reederei("Hapag-Lloyd", "hapag"),
        reederei("ONE Ocean Network Express", "ocean network"),
        reederei("Evergreen Line", "evergreen"),
        reederei("HMM Hyundai Merchant Marine", "hmm"),
        reederei("Yang Ming", "yang ming"),
        reederei("ZIM", "zim"),
        reederei("OOCL", "oocl"),
        reederei("PIL Pacific International Lines", "pacific international"),
        reederei("Wan Hai Lines", "wan hai"),
        reederei("KMTC", "kmtc"),
        reederei("SM Line", "sm line"),
        reederei("Sealand (Maersk)", "sealand"),
        reederei("Arkas Line", "arkas"),
        reederei("Turkon Line", "turkon"),
        reederei("Grimaldi", "grimaldi"),
        reederei("X-Press Feeders", "x-press"),
        reederei("Unifeeder", "unifeeder"),
        // Terminals Hamburg
        .init(name: "HHLA Container Terminal Altenwerder (CTA)", ort: "Hamburg", land: "Deutschland", rolle: .terminal),
        .init(name: "HHLA Container Terminal Burchardkai (CTB)", ort: "Hamburg", land: "Deutschland", rolle: .terminal),
        .init(name: "HHLA Container Terminal Tollerort (CTT)", ort: "Hamburg", land: "Deutschland", rolle: .terminal),
        .init(name: "EUROGATE Container Terminal Hamburg (CTH)", ort: "Hamburg", land: "Deutschland", rolle: .terminal),
        // Terminals Bremerhaven
        .init(name: "EUROGATE Container Terminal Bremerhaven (CTB)", ort: "Bremerhaven", land: "Deutschland", rolle: .terminal),
        .init(name: "North Sea Terminal Bremerhaven (NTB)", ort: "Bremerhaven", land: "Deutschland", rolle: .terminal),
        .init(name: "MSC Gate Bremerhaven", ort: "Bremerhaven", land: "Deutschland", rolle: .terminal),
        // Terminal Wilhelmshaven
        .init(name: "EUROGATE Container Terminal Wilhelmshaven (CTW)", ort: "Wilhelmshaven", land: "Deutschland", rolle: .terminal),
        // Terminals Rotterdam
        .init(name: "ECT Delta Terminal (Maasvlakte)", ort: "Rotterdam", land: "Niederlande", rolle: .terminal),
        .init(name: "ECT Euromax Terminal (Maasvlakte)", ort: "Rotterdam", land: "Niederlande", rolle: .terminal),
        .init(name: "APM Terminals Maasvlakte II", ort: "Rotterdam", land: "Niederlande", rolle: .terminal),
        .init(name: "APM Terminals Rotterdam (Maasvlakte I)", ort: "Rotterdam", land: "Niederlande", rolle: .terminal),
        .init(name: "Rotterdam World Gateway (RWG)", ort: "Rotterdam", land: "Niederlande", rolle: .terminal),
        .init(name: "Rotterdam Short Sea Terminals (RST, Waalhaven)", ort: "Rotterdam", land: "Niederlande", rolle: .terminal),
        // Terminals Antwerpen
        .init(name: "MSC PSA European Terminal (MPET, Deurganckdok)", ort: "Antwerpen", land: "Belgien", rolle: .terminal),
        .init(name: "PSA Europa Terminal", ort: "Antwerpen", land: "Belgien", rolle: .terminal),
        .init(name: "PSA Noordzee Terminal", ort: "Antwerpen", land: "Belgien", rolle: .terminal),
        .init(name: "DP World Antwerp Gateway (Deurganckdok)", ort: "Antwerpen", land: "Belgien", rolle: .terminal),
        // Terminals Zeebrügge
        .init(name: "CSP Zeebrugge Terminal", ort: "Zeebrügge", land: "Belgien", rolle: .terminal),
        .init(name: "PSA Zeebrugge", ort: "Zeebrügge", land: "Belgien", rolle: .terminal),
        // Schiffe (Startliste – jedes neu eingetippte Schiff kommt automatisch dazu)
        schiff("MSC Irina", "MSC"), schiff("MSC Loreto", "MSC"), schiff("MSC Tessa", "MSC"),
        schiff("MSC Gülsün", "MSC"), schiff("MSC Mina", "MSC"), schiff("MSC Isabella", "MSC"),
        schiff("MSC Samar", "MSC"), schiff("MSC Leni", "MSC"), schiff("MSC Mia", "MSC"),
        schiff("MSC Nela", "MSC"), schiff("MSC Sixin", "MSC"), schiff("MSC Feng", "MSC"),
        schiff("MSC Oscar", "MSC"), schiff("MSC Zoe", "MSC"), schiff("MSC Maya", "MSC"),
        schiff("Madrid Maersk", "Maersk"), schiff("Munich Maersk", "Maersk"), schiff("Mumbai Maersk", "Maersk"),
        schiff("Mærsk Mc-Kinney Møller", "Maersk"), schiff("Majestic Maersk", "Maersk"),
        schiff("Mary Maersk", "Maersk"), schiff("Emma Maersk", "Maersk"), schiff("Ane Maersk", "Maersk"),
        schiff("Laura Maersk", "Maersk"),
        schiff("CMA CGM Jacques Saadé", "CMA CGM"), schiff("CMA CGM Champs Elysées", "CMA CGM"),
        schiff("CMA CGM Palais Royal", "CMA CGM"), schiff("CMA CGM Antoine de Saint Exupéry", "CMA CGM"),
        schiff("CMA CGM Marco Polo", "CMA CGM"), schiff("CMA CGM Bougainville", "CMA CGM"),
        schiff("Berlin Express", "Hapag-Lloyd"), schiff("Hamburg Express", "Hapag-Lloyd"),
        schiff("Barzan", "Hapag-Lloyd"), schiff("Al Zubara", "Hapag-Lloyd"),
        schiff("Al Muraykh", "Hapag-Lloyd"), schiff("Sajir", "Hapag-Lloyd"),
        schiff("COSCO Shipping Universe", "COSCO"), schiff("COSCO Shipping Nebula", "COSCO"),
        schiff("COSCO Shipping Galaxy", "COSCO"), schiff("COSCO Shipping Aries", "COSCO"),
        schiff("OOCL Hong Kong", "OOCL"), schiff("OOCL Spain", "OOCL"), schiff("OOCL Germany", "OOCL"),
        schiff("OOCL Japan", "OOCL"),
        schiff("Ever Ace", "Evergreen"), schiff("Ever Given", "Evergreen"), schiff("Ever Golden", "Evergreen"),
        schiff("Ever Alot", "Evergreen"),
        schiff("HMM Algeciras", "HMM"), schiff("HMM Oslo", "HMM"), schiff("HMM Copenhagen", "HMM"),
        schiff("HMM Dublin", "HMM"), schiff("HMM Gdansk", "HMM"), schiff("HMM Hamburg", "HMM"),
        schiff("HMM Rotterdam", "HMM"), schiff("HMM Southampton", "HMM"), schiff("HMM Le Havre", "HMM"),
        schiff("ONE Innovation", "ONE"), schiff("ONE Stork", "ONE"), schiff("ONE Apus", "ONE"),
        schiff("ONE Triumph", "ONE"),
        schiff("YM Warranty", "Yang Ming"), schiff("YM Wellness", "Yang Ming"),
        schiff("ZIM Sammy Ofer", "ZIM"),
        // Leerdepots
        .init(name: "HCCR Hamburger Container- und Chassis-Reparatur", ort: "Hamburg", land: "Deutschland", rolle: .leerdepot),
        .init(name: "CMR Container Maintenance Repair Hamburg", ort: "Hamburg", land: "Deutschland", rolle: .leerdepot),
        .init(name: "EKB Container Logistik Hamburg", ort: "Hamburg", land: "Deutschland", rolle: .leerdepot),
        .init(name: "EKB Container Logistik Bremerhaven", ort: "Bremerhaven", land: "Deutschland", rolle: .leerdepot),
        .init(name: "CMR Container Maintenance Repair Bremerhaven", ort: "Bremerhaven", land: "Deutschland", rolle: .leerdepot),
        .init(name: "Medrepair Rotterdam", ort: "Rotterdam", land: "Niederlande", rolle: .leerdepot),
        .init(name: "Kramer Group Maasvlakte", ort: "Rotterdam", land: "Niederlande", rolle: .leerdepot),
        .init(name: "Kramer Group Waalhaven", ort: "Rotterdam", land: "Niederlande", rolle: .leerdepot),
        .init(name: "Medrepair Antwerpen", ort: "Antwerpen", land: "Belgien", rolle: .leerdepot)
    ]

    static func anlegenFallsNoetig(_ context: ModelContext) {
        guard !UserDefaults.standard.bool(forKey: schluessel) else { return }
        let vorhanden = ((try? context.fetch(FetchDescriptor<Partner>())) ?? [])
            .filter { $0.rolle != .kunde }
            .map { $0.name.lowercased() }
        for e in liste {
            let kennung = e.suche ?? e.name.lowercased()
            if vorhanden.contains(where: { $0 == e.name.lowercased() || $0.contains(kennung) }) { continue }
            let p = Partner(name: e.name, rolle: e.rolle)
            p.ort = e.ort
            p.land = e.land
            switch e.rolle {
            case .frachtfuehrer: p.notizen = "Vorlage – Kontakt und Buchungs-Mail bitte ergänzen."
            case .schiff: p.notizen = ""
            default: p.notizen = "Vorlage – Straße und Öffnungszeiten bitte prüfen und ergänzen."
            }
            context.insert(p)
        }
        try? context.save()
        UserDefaults.standard.set(true, forKey: schluessel)
    }
}

// MARK: - BC fehlt

extension Auftrag {
    /// Auftrag ist da, aber die Buchungsbestätigung der Reederei (BC) noch nicht → rot hervorheben
    var bcFehlt: Bool {
        status.istOffen && transportart != .lkw
            && bookingNummer.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

// MARK: - Auftragsnummer folgt dem Ladedatum

extension Auftrag {
    /// Liegt das Ladedatum in einem anderen Monat als die Auftragsnummer, bekommt der Auftrag
    /// eine Nummer aus dem Ladedatum-Monat. Nur bei neuen Aufträgen (Status „Angelegt“, von der App angelegt).
    func nummerNachLadedatum(vorhandene: [String]) {
        guard ordnerVerwaltet, status == .angelegt else { return }
        let stamm = Nummernkreis.stamm(fuer: abholdatum)
        guard !nummer.hasPrefix(stamm) else { return }
        nummer = Nummernkreis.naechsteAuftragsnummer(vorhandene: vorhandene.filter { $0 != nummer },
                                                      datum: abholdatum)
    }
}

// MARK: - Adresse wählen oder neu anlegen (Ladestelle, Leerdepot, Terminal)

struct AdressWahl: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Partner.name) private var partner: [Partner]
    let rolle: PartnerRolle
    @Binding var auswahl: Partner?
    /// Weitere Rollen, die ebenfalls in der Liste stehen (z. B. Agenten bei Reedereien)
    var weitereRollen: [PartnerRolle] = []
    /// Zusätzlich oben in der Liste (z. B. der Kunde selbst als Ladestelle)
    var zusatz: Partner? = nil
    @State private var neu = false
    @State private var suche = ""
    @FocusState private var fokus: Bool

    private var liste: [Partner] {
        partner.filter { $0.rolle == rolle || weitereRollen.contains($0.rolle) }
            .sorted { ($0.ort, $0.name) < ($1.ort, $1.name) }
    }

    /// Suche nach Firma, Ort, PLZ oder Straße. Eine Ladestelle kann jede Firma sein
    /// (auch ein Kunde), deshalb wird dort in allen Adressen gesucht.
    private var treffer: [Partner] {
        let t = suche.trimmingCharacters(in: .whitespaces)
        guard fokus, !t.isEmpty else { return [] }
        let kandidaten = rolle == .ladestelle ? partner.filter { $0.rolle != .schiff } : liste
        func passt(_ p: Partner, _ w: String) -> Bool {
            p.name.localizedStandardContains(w) || p.ort.localizedStandardContains(w)
                || p.plz.hasPrefix(w) || p.strasse.localizedStandardContains(w)
        }
        let worte = t.split(separator: " ").map(String.init)
        let gefunden = kandidaten.filter { p in worte.allSatisfy { passt(p, $0) } }
        return Array(gefunden.sorted { ($0.ort, $0.name) < ($1.ort, $1.name) }.prefix(10))
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 6) {
                TextField("Firma oder Ort suchen …", text: $suche)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 70, idealWidth: 130, maxWidth: .infinity)
                    .focused($fokus)
                    .onSubmit { if let p = treffer.first { waehlen(p) } }
                Picker(rolle.rawValue, selection: $auswahl) {
                    Text("– bitte wählen –").tag(nil as Partner?)
                    if let zusatz {
                        Text("\(zusatz.name) (Kundenadresse)").tag(zusatz as Partner?)
                    }
                    if let a = auswahl, a.persistentModelID != zusatz?.persistentModelID,
                       !liste.contains(where: { $0.persistentModelID == a.persistentModelID }) {
                        Text(a.ort.isEmpty ? a.name : "\(a.ort) · \(a.name)").tag(a as Partner?)
                    }
                    ForEach(liste) { p in
                        Text(p.ort.isEmpty ? p.name : "\(p.ort) · \(p.name)").tag(p as Partner?)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 190)
                Button {
                    neu = true
                } label: {
                    Image(systemName: "plus")
                }
                .help("\(rolle.rawValue) neu anlegen")
            }
            ForEach(treffer) { p in
                Button { waehlen(p) } label: {
                    HStack(spacing: 6) {
                        Text(p.name)
                        Text([p.plz, p.ort].filter { !$0.isEmpty }.joined(separator: " "))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 6)
            }
            if fokus, !suche.trimmingCharacters(in: .whitespaces).isEmpty, treffer.isEmpty {
                Text("Nichts gefunden – mit + neu anlegen")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $neu) {
            NeueAdresseSheet(rolle: rolle) { p in
                context.insert(p)
                auswahl = p
                try? context.save()
            }
        }
    }

    private func waehlen(_ p: Partner) {
        // vorhandene Firma als Ladestelle: eigene Adresse wird bei Bedarf mit der Rolle verwendet
        auswahl = p
        suche = ""
        fokus = false
    }
}

struct NeueAdresseSheet: View {
    @Environment(\.dismiss) private var dismiss
    let rolle: PartnerRolle
    var anlegen: (Partner) -> Void

    @State private var name = ""
    @State private var strasse = ""
    @State private var plz = ""
    @State private var ort = ""
    @State private var land = "Deutschland"
    @State private var ansprechpartner = ""
    @State private var telefon = ""
    @State private var notizen = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("\(rolle.rawValue) anlegen").font(.title2.bold())
            Form {
                TextField("Name / Firma", text: $name)
                TextField("Straße", text: $strasse)
                HStack {
                    TextField("PLZ", text: $plz).frame(width: 110)
                    TextField("Ort", text: $ort)
                }
                TextField("Land", text: $land)
                TextField("Ansprechpartner", text: $ansprechpartner)
                TextField("Telefon", text: $telefon)
                TextField("Notiz (z. B. Öffnungszeiten, Rampe)", text: $notizen, axis: .vertical)
                    .lineLimit(1...3)
            }
            HStack {
                Spacer()
                Button("Abbrechen") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Anlegen") {
                    let p = Partner(name: name.trimmingCharacters(in: .whitespaces), rolle: rolle)
                    p.strasse = strasse
                    p.plz = plz
                    p.ort = ort
                    p.land = land
                    p.ansprechpartner = ansprechpartner
                    p.telefon = telefon
                    p.notizen = notizen
                    anlegen(p)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}

// MARK: - Kunde per Nummer oder Liste wählen

struct KundenWahl: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Partner.name) private var partner: [Partner]
    @Binding var auswahl: Partner?
    @State private var nummerText = ""
    @FocusState private var fokus: Bool

    private var kunden: [Partner] {
        partner.filter { $0.rolle == .kunde }.sorted { $0.kundennummer < $1.kundennummer }
    }

    /// Eingabe ist Text (keine Nummer) → passende Kunden nach Name, Ort oder Nummer
    private var treffer: [Partner] {
        let t = nummerText.trimmingCharacters(in: .whitespaces)
        guard fokus, !t.isEmpty, Int(t) == nil else { return [] }
        func passt(_ k: Partner, _ suche: String) -> Bool {
            k.name.localizedStandardContains(suche) || k.ort.localizedStandardContains(suche)
        }
        var gefunden = kunden.filter { k in t.split(separator: " ").allSatisfy { passt(k, String($0)) } }
        // Tippfehler tolerieren: ab dem Wortanfang suchen („Westfelsich“ findet „Westfälische …“)
        if gefunden.isEmpty, t.count >= 5 {
            gefunden = kunden.filter { passt($0, String(t.prefix(4))) }
        }
        return Array(gefunden.prefix(8))
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 6) {
                TextField("Nr. oder Name", text: $nummerText)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 130)
                    .focused($fokus)
                    .onSubmit {
                        if let k = treffer.first { waehlen(k) } else { uebernehmen() }
                    }
                    .onChange(of: nummerText) { uebernehmen() }
                    .help("Kundennummer oder Teil des Namens eintippen")
                Picker("Kunde", selection: $auswahl) {
                    Text("– bitte wählen –").tag(nil as Partner?)
                    ForEach(kunden) { k in
                        Text(k.kundennummer > 0 ? "\(k.kundennummer) · \(k.name)" : k.name).tag(k as Partner?)
                    }
                }
                .labelsHidden()
            }
            ForEach(treffer) { k in
                Button { waehlen(k) } label: {
                    HStack(spacing: 6) {
                        if k.kundennummer > 0 {
                            Text("\(k.kundennummer)").monospacedDigit().foregroundStyle(.secondary)
                        }
                        Text(k.name)
                        if !k.ort.isEmpty { Text(k.ort).foregroundStyle(.secondary) }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 6)
            }
        }
        .onAppear {
            Kundennummern.vergeben(context)
            if let k = auswahl, k.kundennummer > 0 { nummerText = "\(k.kundennummer)" }
        }
        .onChange(of: auswahl?.kundennummer) {
            if let n = auswahl?.kundennummer, n > 0, Int(nummerText) != n { nummerText = "\(n)" }
        }
    }

    private func waehlen(_ k: Partner) {
        auswahl = k
        nummerText = k.kundennummer > 0 ? "\(k.kundennummer)" : k.name
        fokus = false
    }

    private func uebernehmen() {
        guard let n = Int(nummerText.trimmingCharacters(in: .whitespaces)),
              let k = kunden.first(where: { $0.kundennummer == n }),
              auswahl?.persistentModelID != k.persistentModelID else { return }
        auswahl = k
    }
}

// MARK: - Schiff suchen (Tippen filtert die Liste, neue Schiffe werden gemerkt)

struct SchiffWahl: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Partner.name) private var partner: [Partner]
    @Binding var name: String
    /// Reederei des Auftrags – deren Schiffe stehen oben
    var reederei: Partner?
    @FocusState private var fokus: Bool

    private var schiffe: [Partner] { partner.filter { $0.rolle == .schiff } }

    private func gehoertZuReederei(_ s: Partner) -> Bool {
        guard let r = reederei?.name.lowercased(), !s.ort.isEmpty else { return false }
        let kurz = s.ort.lowercased()
        return r.contains(kurz) || kurz.contains(r)
    }

    private var treffer: [Partner] {
        let t = name.trimmingCharacters(in: .whitespaces)
        guard fokus, !t.isEmpty else { return [] }
        if schiffe.contains(where: { $0.name.caseInsensitiveCompare(t) == .orderedSame }) { return [] }
        let passend = schiffe.filter { $0.name.localizedCaseInsensitiveContains(t) }
        let sortiert = passend.sorted { a, b in
            let ra = gehoertZuReederei(a), rb = gehoertZuReederei(b)
            if ra != rb { return ra }
            return a.name < b.name
        }
        return Array(sortiert.prefix(6))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("Schiff suchen …", text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($fokus)
                .onSubmit(merken)
            ForEach(treffer) { s in
                Button {
                    name = s.name
                    fokus = false
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "ferry").foregroundStyle(.secondary)
                        Text(s.name)
                        if !s.ort.isEmpty {
                            Text(s.ort).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 6)
            }
        }
        .onChange(of: fokus) {
            if !fokus { merken() }
        }
    }

    /// Unbekanntes Schiff in die Liste aufnehmen
    private func merken() {
        let t = name.trimmingCharacters(in: .whitespaces)
        // nichts merken, wenn der Text nur ein Teil eines bekannten Schiffs ist (z. B. beim Antippen eines Vorschlags)
        guard !t.isEmpty,
              !schiffe.contains(where: { $0.name.localizedCaseInsensitiveContains(t) }) else { return }
        let p = Partner(name: t, rolle: .schiff)
        p.ort = reederei?.name ?? ""
        p.land = ""
        context.insert(p)
        try? context.save()
    }
}
