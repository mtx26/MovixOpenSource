import SwiftUI

/// Ce que le profil peut encore demander (`/api/wishboard/limits`), sur 48 h.
nonisolated struct RequestLimits: Decodable, Sendable {
    var limit: Int
    var remaining: Int
    var isVip: Bool
}

nonisolated enum RequestKind: CaseIterable, Sendable {
    case movie, series, season

    var type: MediaType { self == .movie ? .movie : .tv }

    /// Corps attendu par le serveur ; aucune saison veut dire toute la série.
    func body(id: Int, seasons: Set<Int>) -> [String: Any] {
        var body: [String: Any] = ["tmdb_id": id, "media_type": type.rawValue]
        if type == .tv { body["season_numbers"] = self == .season ? seasons.sorted() : [] }
        return body
    }
}

/// Demander un titre, en trois étapes comme sur le site : le type, le titre, la confirmation.
struct NewRequestScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    @State private var kind = RequestKind.movie
    @State private var limits: RequestLimits?
    @State private var query = ""
    @State private var results: [MediaItem]?
    @State private var searchFailed = false
    @State private var attempt = 0
    @State private var chosen: MediaItem?
    @State private var seasons: [Int]?
    @State private var seasonsFailed = false
    /// Vide : toutes les saisons.
    @State private var picked: Set<Int> = []
    @State private var sending = false
    @State private var problem: LocalizedStringKey?
    @State private var sent = false

    private struct Search: Hashable { var text: String, kind: RequestKind, attempt: Int, revision: Int }
    private struct Listing: Hashable { var id: Int?, attempt: Int }

    private var text: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Page(title: "Nouvelle demande") {
            if model.accounts.account == nil {
                StateView(icon: "person.crop.circle", title: "Connecte-toi pour demander un titre.", action: "Se connecter") { router.overlay = .link }
            } else if sent {
                StateView(icon: "checkmark", title: "Demande envoyée", detail: "Suis-la dans « Mes demandes ».", action: "Terminé") { dismiss() }
            } else {
                progress
                switch step {
                case 0: kinds
                case 1: search
                default: confirmation
                }
            }
        }
        .sensoryFeedback(.success, trigger: sent) { $1 }
        .task(id: model.accounts.account?.profileId) { await loadLimits() }
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { Capsule().fill($0 <= step ? Theme.accent : .white.opacity(0.2)).frame(height: 4) }
            }
            .accessibilityHidden(true)
            Text("Étape \(step + 1) sur 3").font(.subheadline).foregroundStyle(Ink.muted)
        }
        .padding(.horizontal, Ink.side)
    }

    // MARK: Le type

    private var kinds: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let limits {
                Text("Demandes restantes : \(limits.remaining) sur \(limits.limit) (48 h)").font(.subheadline)
                if !limits.isVip { Text("Le VIP donne 3 demandes toutes les 48 h.").font(.subheadline).foregroundStyle(Ink.muted) }
            }
            choice(.movie, "Film", "film", "Un seul film")
            choice(.series, "Série", "tv", "La série entière")
            choice(.season, "Saison", "calendar", "Une ou plusieurs saisons")
        }
        .disabled(limits?.remaining == 0)
        .padding(.horizontal, Ink.side)
    }

    private func choice(_ value: RequestKind, _ title: LocalizedStringKey, _ icon: String, _ detail: LocalizedStringKey) -> some View {
        Button {
            if value != kind { (chosen, results) = (nil, nil) }
            picked = []
            (kind, step) = (value, 1)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 20, weight: .medium)).frame(width: 28).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(detail).font(.subheadline).foregroundStyle(Ink.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Ink.muted).accessibilityHidden(true)
            }
            .foregroundStyle(.white)
            .padding(14)
            .frame(minHeight: 64)
            .background(Ink.card, in: RoundedRectangle(cornerRadius: Ink.corner))
            .opacity(limits?.remaining == 0 ? 0.45 : 1)
        }
        .buttonStyle(PressStyle())
    }

    // MARK: Le titre

    @ViewBuilder
    private var search: some View {
        if kind == .season, let chosen {
            seasonChoice(chosen)
        } else {
            VStack(alignment: .leading, spacing: 20) {
                if searchFailed {
                    StateView(icon: "wifi.slash", title: "La recherche n'a pas abouti.", action: "Réessayer") { attempt += 1 }
                } else if let results {
                    if results.isEmpty { StateView(icon: "magnifyingglass", title: "Aucun résultat pour « \(text) ».") }
                    LazyVStack(spacing: 4) {
                        ForEach(results, id: \.key) { item in
                            Button { choose(item) } label: { row(item, arrow: true) }.buttonStyle(PressStyle())
                        }
                    }
                    .padding(.horizontal, Ink.side)
                } else if !text.isEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding(40)
                }
                previous
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text(kind == .movie ? "Rechercher un film" : "Rechercher une série"))
            .autocorrectionDisabled()
            .task(id: Search(text: text, kind: kind, attempt: attempt, revision: model.catalogRevision)) { await find() }
        }
    }

    private func row(_ item: MediaItem, arrow: Bool = false) -> some View {
        HStack(spacing: 14) {
            RemoteImage(url: TmdbImage.poster(item.posterPath), maxPixel: 342, placeholder: Ink.waiting)
                .frame(width: 60, height: 90).clipShape(RoundedRectangle(cornerRadius: 8)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: item.title).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                if let year = item.year { Text(verbatim: year).font(.subheadline).foregroundStyle(Ink.muted) }
            }
            Spacer(minLength: 0)
            if arrow { Image(systemName: "chevron.right").foregroundStyle(Ink.muted).accessibilityHidden(true) }
        }
        .foregroundStyle(.white)
        .padding(.vertical, 6)
        .contentShape(.rect)
    }

    private func seasonChoice(_ item: MediaItem) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            row(item)
            if seasonsFailed {
                StateView(icon: "wifi.slash", title: "Saisons injoignables", action: "Réessayer") { attempt += 1 }
            } else if let seasons {
                BlockTitle("Quelles saisons veux-tu ?")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], alignment: .leading, spacing: 8) {
                    Chip(label: Text("Toutes"), selected: picked.isEmpty) { picked = [] }
                    ForEach(seasons, id: \.self) { season in
                        Chip(label: Text("Saison \(season)"), selected: picked.contains(season)) { picked.formSymmetricDifference([season]) }
                    }
                }
                Button("Continuer") { step = 2 }.buttonStyle(WideButtonStyle())
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(40)
            }
            Button("Précédent") { chosen = nil }.buttonStyle(WideButtonStyle(primary: false))
        }
        .padding(.horizontal, Ink.side)
        .task(id: Listing(id: item.id, attempt: attempt)) { await loadSeasons(item) }
    }

    private var previous: some View {
        Button("Précédent") { step = 0 }.buttonStyle(WideButtonStyle(primary: false)).padding(.horizontal, Ink.side)
    }

    // MARK: La confirmation

    @ViewBuilder
    private var confirmation: some View {
        if let chosen {
            VStack(alignment: .leading, spacing: 16) {
                row(chosen)
                summary.font(.subheadline).foregroundStyle(Ink.soft)
                Text("Une demande pour un titre déjà sur Movix est refusée automatiquement.").font(.footnote).foregroundStyle(Ink.muted)
                if let problem { Text(problem).font(.subheadline).foregroundStyle(Theme.error) }
                Button { Task { await send(chosen) } } label: { if sending { ProgressView() } else { Text("Envoyer la demande") } }
                    .buttonStyle(WideButtonStyle()).disabled(sending)
                Button("Précédent") {
                    problem = nil
                    if kind != .season { self.chosen = nil }
                    step = 1
                }
                .buttonStyle(WideButtonStyle(primary: false)).disabled(sending)
            }
            .padding(.horizontal, Ink.side)
        }
    }

    private var summary: Text {
        if kind == .movie { return Text("Film") }
        guard kind == .season, !picked.isEmpty else { return Text("Toute la série") }
        return Text("Saisons : \(picked.sorted().map(String.init).joined(separator: ", "))")
    }

    // MARK: Serveur

    private func loadLimits() async {
        limits = nil
        guard let account = model.accounts.account else { return }
        do {
            let data = try await model.accounts.api.send("GET", "api/wishboard/limits", body: nil, token: account.token, headers: ["X-Profile-ID": account.profileId])
            let answer = try JSONDecoder().decode(RequestLimits.self, from: data)
            if !Task.isCancelled { limits = answer }
        } catch {
            // Compte illisible : on peut quand même essayer, le serveur tranche à l'envoi.
            if !Task.isCancelled { model.accounts.leaveIfRevoked(error, token: account.token) }
        }
    }

    private func find() async {
        (results, searchFailed) = (nil, false)
        guard !text.isEmpty else { return }
        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled else { return }
        do {
            let found = try await model.catalog.searchResults(text).items.filter { $0.type == kind.type }
            if !Task.isCancelled { results = Array(found.prefix(10)) }
        } catch {
            if !Task.isCancelled { searchFailed = true }
        }
    }

    private func choose(_ item: MediaItem) {
        chosen = item
        (seasons, picked, problem) = (nil, [], nil)
        if kind != .season { step = 2 }
    }

    private func loadSeasons(_ item: MediaItem) async {
        seasonsFailed = false
        guard seasons == nil else { return }
        do {
            let found = try await model.catalog.details(type: .tv, id: item.id).seasonNumbers
            if !Task.isCancelled { seasons = found }
        } catch {
            if !Task.isCancelled { seasonsFailed = true }
        }
    }

    private func send(_ item: MediaItem) async {
        guard !sending, let account = model.accounts.account else { return }
        (sending, problem) = (true, nil)
        defer { sending = false }
        do {
            _ = try await model.accounts.api.send("POST", "api/wishboard", body: kind.body(id: item.id, seasons: picked), token: account.token,
                                                  headers: ["X-Profile-ID": account.profileId])
            sent = true
        } catch {
            model.accounts.leaveIfRevoked(error, token: account.token)
            problem = switch error as? AccountError {
            case .http(409): "Cette demande existe déjà."
            case .http(429): "Tu n'as plus de demande pour le moment. Réessaie dans 48 h au plus."
            default: "Le serveur Movix ne répond pas. Vérifie ta connexion, puis réessaie."
            }
        }
    }
}
