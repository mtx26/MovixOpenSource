import SwiftUI

/// « Changer le contenu » : l'hôte cherche un autre titre, et tout le salon le suit.
struct PartyContentScreen: View {
    let controller: PlayerController
    let close: () -> Void
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var results: [MediaItem] = []
    @State private var status = Status.idle

    private enum Status { case idle, searching, done, failed }

    var body: some View {
        ScrollView {
            switch status {
            case .idle: StateView(icon: "magnifyingglass", title: "Cherche un film ou une série", detail: "Tout le salon passera au titre choisi.")
            case .searching where results.isEmpty: ProgressView().frame(maxWidth: .infinity).padding(60)
            case .failed: StateView(icon: "wifi.slash", title: "Recherche impossible", detail: "Vérifie ta connexion, puis réessaie.", action: "Réessayer") { Task { await search() } }
            case .done where results.isEmpty: StateView(icon: "magnifyingglass", title: "Aucun résultat pour « \(query) »")
            case .searching, .done:
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible())], spacing: 16) {
                    ForEach(results, id: \.key) { item in
                        if item.type == .tv {
                            NavigationLink { PartyEpisodesScreen(item: item) { play($0) } } label: { PosterCard(item: item, width: nil) }
                        } else {
                            Button { play(PlayTarget(request: PlayRequest(type: .movie, tmdbId: item.id), title: item.title, backdropPath: item.backdropPath)) } label: {
                                PosterCard(item: item, width: nil)
                            }
                        }
                    }
                }
                .buttonStyle(PressStyle())
                .padding(Ink.side)
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle(Text("Changer le contenu"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Film ou série"))
        .autocorrectionDisabled()
        .task(id: query) { await search() }
    }

    private func play(_ target: PlayTarget) {
        controller.open(target)
        close()
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2 else { return (results, status) = ([], .idle) }
        // Lettre par lettre : une courte pause avant d'interroger TMDB.
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        status = .searching
        let found = try? await model.catalog.searchResults(text)
        guard !Task.isCancelled else { return }
        (results, status) = (found?.items ?? [], found == nil ? .failed : .done)
    }
}

/// Saison puis épisode de la série choisie.
private struct PartyEpisodesScreen: View {
    let item: MediaItem
    let play: (PlayTarget) -> Void
    @Environment(AppModel.self) private var model
    @State private var details: Details?
    @State private var season: Int?
    @State private var episodes: [Episode] = []
    @State private var failed = false
    /// Hausse à chaque « Réessayer ».
    @State private var tries = 0

    private struct LoadKey: Hashable { var season: Int?; var tries: Int }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let details {
                    ChipRow {
                        ForEach(details.listedSeasons, id: \.self) { value in
                            Chip(label: value == 0 ? Text("Épisodes spéciaux") : Text("Saison \(value)"), selected: value == season) { season = value }
                        }
                    }
                }
                if failed {
                    StateView(title: "Épisodes injoignables", action: "Réessayer") { tries += 1 }
                } else if episodes.isEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding(30)
                }
                LazyVStack(spacing: 0) { ForEach(episodes) { row($0) } }.padding(.horizontal, Ink.side)
            }
            .padding(.vertical, 12)
        }
        .foregroundStyle(.white)
        .navigationTitle(Text(verbatim: item.title))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: LoadKey(season: season, tries: tries)) { await load() }
    }

    private func row(_ raw: Episode) -> some View {
        let number = season ?? 1
        let seen = Library.watchedEpisodes(model.store.values, item.id).contains("S\(number)E\(raw.number)")
        let episode = AntiSpoiler.read(model.store.values).masked(raw, watched: seen)
        return Button {
            play(PlayTarget(request: PlayRequest(type: .tv, tmdbId: item.id, season: number, episode: raw.number), title: item.title, backdropPath: item.backdropPath,
                            episodeTitle: raw.title.isEmpty ? nil : raw.title, seasons: details?.listedSeasons ?? []))
        } label: {
            HStack {
                Text(verbatim: PlayerMenuRules.episodeTitle(episode)).font(.subheadline.weight(.medium)).multilineTextAlignment(.leading)
                Spacer(minLength: 12)
                if let date = ReleaseCalendar.scheduled(raw.airDate) { Text(verbatim: date).font(.caption).foregroundStyle(Ink.muted) }
            }
            .frame(minHeight: 52).contentShape(.rect)
            .overlay(alignment: .bottom) { Ink.line.frame(height: 0.5) }
        }
        .buttonStyle(PressStyle())
    }

    private func load() async {
        failed = false
        episodes = []
        if details == nil {
            let found = try? await model.catalog.series(item.id)
            guard !Task.isCancelled else { return }
            guard let found else { return failed = true }
            details = found
            // Changer de saison relance la lecture.
            season = Library.resumeEpisode(model.store.values, tvId: item.id).map(\.season).flatMap { found.listedSeasons.contains($0) ? $0 : nil } ?? found.listedSeasons.first
            guard season == nil else { return }
        }
        guard let season else { return failed = true }
        let found = try? await model.catalog.listedEpisodes(tvId: item.id, season: season)
        guard !Task.isCancelled else { return }
        if let found, !found.isEmpty { episodes = found } else { failed = true }
    }
}
