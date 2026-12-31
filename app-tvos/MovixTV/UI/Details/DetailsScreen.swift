import SwiftUI

/// Fiche d'un film ou d'une série (maquette 2).
struct DetailsScreen: View {
    let item: MediaItem

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    @State private var details: Details?
    @State private var failed = false
    /// Titre hors de la restriction d'âge du profil : la fiche n'est pas montrée.
    @State private var blocked: Access?
    @State private var season: Int?
    @State private var episodes: [Episode] = []
    /// Saison d'où viennent `episodes`.
    @State private var episodesSeason: SeasonKey?
    /// Œuvre d'anime-sama d'une série d'animation : ses saisons et épisodes remplacent ceux de TMDB.
    @State private var anime: AnimeWork?
    /// Œuvre encore demandée : ni saisons TMDB ni saisons anime, pour ne pas les voir basculer.
    @State private var animePending = false
    /// Choix fait avec le bouton « Mode anime » ; `nil` : celui du site par défaut.
    @State private var animeChoice: Bool?
    /// Vidéos YouTube de la fiche (TMDB), bande-annonce d'abord.
    @State private var clips: [VideoClip] = []
    /// Épisode choisi avant sa sortie, le temps de la question.
    private struct Upcoming { var day: String; var target: PlayTarget }
    @State private var upcoming: Upcoming?
    @State private var askingUpcoming = false
    @State private var trailer: VideoClip?
    @FocusState private var focusedPlay: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            Theme.background.ignoresSafeArea()
            if blocked == nil {
                HeroBackdrop(path: details?.item.backdropPath ?? item.backdropPath)
            }

            if case .blocked(let age, let limit)? = blocked {
                MessageView(title: "Pas pour ce profil", message: blockedMessage(age: age, limit: limit), action: "Retour") {
                    if !router.path.isEmpty { router.path.removeLast() }
                }
                .padding(.leading, 120)
            } else if let details {
                content(details)
                    .dialog("Épisode à venir",
                            message: "\(upcoming?.day ?? ""). Les lecteurs peuvent être indisponibles. Vous pouvez tout de même essayer de lancer la lecture.",
                            isPresented: $askingUpcoming,
                            actions: [DialogAction(label: "Annuler"), DialogAction(label: "Continuer quand même") {
                                if let upcoming { router.play(upcoming.target) }
                            }])
            } else if failed {
                MessageView(title: "Impossible de charger le catalogue", message: "Vérifie la connexion de la télé, puis réessaie.",
                            action: "Réessayer") { Task { await load() } }
                    .padding(.leading, 120)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .ignoresSafeArea()
        .toolbar(.hidden, for: .navigationBar)
        // Autre profil pendant que la fiche est ouverte : la restriction est revérifiée.
        .task(id: model.catalogRevision) { await load() }
        .task(id: SeasonKey(season: season, anime: animeMode)) { await loadEpisodes() }
        .task(id: item.key) {
            clips = (try? await model.api.videos(type: item.type, id: item.id, language: Settings.language.tmdbCode)) ?? []
        }
        .fullScreenCover(item: $trailer) { clip in
            TrailerScreen(clip: clip, title: details?.item.title ?? item.title) { trailer = nil }
                .environment(\.locale, model.language.locale)
        }
    }

    /// Bande-annonce de la langue de l'appli si TMDB en a une, sinon celle de la fiche.
    private func trailerClip(_ details: Details) -> VideoClip? {
        VideoClips.trailer(in: clips) ?? details.trailerKey.map { VideoClip(key: $0, name: "", type: "Trailer") }
    }

    private func content(_ details: Details) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 32) {
                header(details)
                    .padding(.top, 100)
                buttons(details)
                if item.type == .tv, !animePending, !seasonNumbers(details).isEmpty {
                    seasonPicker(details)
                    episodeRow(details)
                }
                if let saga = details.saga {
                    SagaRow(saga: saga)
                }
                if !clips.isEmpty {
                    ClipsRow(clips: clips) { trailer = $0 }
                }
                if !details.cast.isEmpty {
                    CastRow(cast: details.cast)
                }
                if !details.similar.isEmpty {
                    VStack(alignment: .leading, spacing: Theme.Layout.rowTitleSpacing) {
                        RowTitle(text: Text("Titres similaires"))
                            .padding(.leading, -Theme.Layout.contentLeading)
                        ScrollView(.horizontal) {
                            LazyHStack(spacing: Theme.Layout.rowSpacing) {
                                ForEach(details.similar, id: \.key) { similar in
                                    Button { router.open(similar) } label: { PosterCard(item: similar) }
                                        .buttonStyle(CardButtonStyle())
                                        .titleMenu(similar)
                                }
                            }
                            .padding(.vertical, 20)
                        }
                        .scrollClipDisabled()
                    }
                    .focusSection()
                }
                CommentsRow(item: details.item, accounts: model.accounts)
            }
            .padding(.leading, 168)
            .padding(.trailing, 80)
            .padding(.bottom, 100)
        }
        .scrollClipDisabled()
    }

    // MARK: En-tête

    private func header(_ details: Details) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 20) {
                Badge(text: item.type == .tv ? "Série" : "Film")
                if let studio = details.studio {
                    Text(verbatim: studio)
                        .font(Theme.body(27, weight: .medium))
                        .foregroundStyle(Theme.textMuted)
                }
            }
            Text(verbatim: details.item.title)
                .font(Theme.display(84, extraBold: true))
                .tracking(-84 * 0.02)
                .foregroundStyle(Theme.text)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: 1300, alignment: .leading)
            HStack(spacing: 40) {
                MetaLine(item: details.item, details: details, full: true)
                VotesLine(item: details.item)
            }
            if !details.item.overview.isEmpty {
                Text(verbatim: details.item.overview)
                    .font(Theme.body(27))
                    .foregroundStyle(Theme.text.opacity(0.85))
                    .lineLimit(3)
                    .frame(maxWidth: 920, alignment: .leading)
            }
        }
    }

    // MARK: Boutons

    private var resume: (season: Int, episode: Int)? {
        guard item.type == .tv else { return nil }
        if animeMode, let anime {
            return Library.resumeEpisode(model.store.values, tvId: item.id)
                .flatMap { AnimeMode.resume(anime, season: $0.season, episode: $0.episode) }
        }
        return Library.resumeEpisode(model.store.values, tvId: item.id, counts: details?.episodeCounts ?? [:], lastAired: details?.lastAired)
    }

    private var movieProgress: Progress? {
        item.type == .movie ? Library.progress(model.store.values, Library.movieProgressKey(item.id)) : nil
    }

    private func buttons(_ details: Details) -> some View {
        let inList = model.isInWatchlist(details.item)
        return HStack(spacing: 24) {
            Button { playMain(details) } label: {
                Label { playLabel } icon: { Image(systemName: "play.fill") }
            }
            .buttonStyle(PillButtonStyle())
            .focused($focusedPlay)

            Button { model.toggleWatchlist(details.item) } label: {
                Label(inList ? "Dans « À voir »" : "À voir", systemImage: inList ? "checkmark" : "plus")
            }
            .buttonStyle(PillButtonStyle())

            TitleActions(item: details.item)
            CineGraphButton(entity: CineEntity(details.item))

            if let clip = trailerClip(details) {
                Button { trailer = clip } label: {
                    Label("Bande-annonce", systemImage: "film")
                }
                .buttonStyle(PillButtonStyle())
            }

            // Comme le site : revenir aux saisons TMDB si des épisodes manquent.
            if anime != nil {
                Button { switchAnimeMode(details) } label: {
                    Label("Mode anime", systemImage: animeMode ? "checkmark" : "sparkles")
                }
                .buttonStyle(PillButtonStyle(selected: animeMode))
            }
        }
        .focusSection()
        .defaultFocus($focusedPlay, true)
    }

    /// Lire : l'épisode à reprendre, sinon le premier de la première saison ; le film sinon.
    private func playMain(_ details: Details) {
        guard item.type == .tv else {
            router.play(PlayTarget(request: PlayRequest(type: .movie, tmdbId: item.id), title: details.item.title,
                                   backdropPath: details.item.backdropPath))
            return
        }
        let season = resume?.season ?? seasonNumbers(details).first ?? 1
        let first = animeMode ? anime.flatMap { AnimeMode.episodes($0, season: season).first?.number } : nil
        let episode = resume?.episode ?? first ?? 1
        launch(details, season: season, episode: episode)
    }

    /// Pas encore sorti : on demande d'abord, comme sur le site.
    private func launch(_ details: Details, season: Int, episode: Int) {
        let shown = season == self.season ? episodes.first { $0.number == episode } : nil
        let wanted = target(details, season: season, episode: episode, title: shown?.title)
        guard let day = ReleaseCalendar.scheduled(shown?.airDate) else { return router.play(wanted) }
        upcoming = Upcoming(day: day, target: wanted)
        askingUpcoming = true
    }

    private func target(_ details: Details, season: Int, episode: Int, title: String?) -> PlayTarget {
        // Œuvre pas encore reçue : le lecteur décidera du mode.
        PlayTarget(request: PlayRequest(type: .tv, tmdbId: item.id, season: season, episode: episode, anime: animePending ? nil : animeMode),
                   title: details.item.title, backdropPath: details.item.backdropPath,
                   episodeTitle: title?.isEmpty == false ? title : nil, seasons: seasonNumbers(details))
    }

    private var playLabel: Text {
        if let resume {
            return Text("Reprendre S\(resume.season) É\(resume.episode)")
        }
        if let p = movieProgress, p.position > 0, !Library.isFinished(p) {
            return Text("Reprendre")
        }
        return Text("Regarder")
    }

    // MARK: Saisons et épisodes

    private var animeMode: Bool {
        anime != nil && (animeChoice ?? AnimeMode.onByDefault(item.id))
    }

    private func seasonNumbers(_ details: Details) -> [Int] {
        if animeMode, let anime { AnimeMode.ranks(anime) } else { details.seasonNumbers }
    }

    private func seasonLabel(_ number: Int, _ details: Details) -> Text {
        if animeMode, let name = anime.flatMap({ AnimeMode.season($0, number)?.name }), !name.isEmpty { return Text(verbatim: name) }
        return !animeMode && details.upcomingSeasons.contains(number) ? Text("Saison \(number) · À venir") : Text("Saison \(number)")
    }

    private func switchAnimeMode(_ details: Details) {
        animeChoice = !animeMode
        season = firstSeason(details)
    }

    /// Saison de l'épisode à reprendre, sinon la première (la 0 de TMDB est masquée).
    private func firstSeason(_ details: Details) -> Int? {
        let numbers = seasonNumbers(details)
        return resume.map(\.season).flatMap { numbers.contains($0) ? $0 : nil } ?? numbers.first
    }

    private func seasonPicker(_ details: Details) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: Theme.Layout.choiceSpacing) {
                ForEach(seasonNumbers(details), id: \.self) { number in
                    Button { season = number } label: { seasonLabel(number, details) }
                        .buttonStyle(PillButtonStyle(selected: number == season, compact: true))
                        .focused($focusedSeason, equals: number)
                        // Depuis une autre rangée, on n'arrive que sur la saison ouverte : passer ne la change pas.
                        .disabled(focusedSeason == nil && number != season)
                }
            }
            .padding(.vertical, 12)
        }
        .scrollClipDisabled()
        .focusSection()
        .onChange(of: focusedSeason) { if let focusedSeason { season = focusedSeason } }
    }

    /// La saison s'ouvre dès que sa pastille est choisie, comme sur Android TV et LG.
    @FocusState private var focusedSeason: Int?

    private func episodeRow(_ details: Details) -> some View {
        let watched = Library.watchedEpisodes(model.store.values, item.id)
        return ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 36) {
                ForEach(episodes) { episode in
                    let s = season ?? 1
                    let progress = Library.progress(model.store.values, Library.episodeProgressKey(item.id, season: s, episode: episode.number))
                    let seen = watched.contains("S\(s)E\(episode.number)")
                    let ratio = progress.map { $0.duration > 0 ? $0.position / $0.duration : 0 }
                    let button = Button { launch(details, season: s, episode: episode.number) } label: {
                        if animeMode {
                            EpisodeCard(episode: episode, watched: seen, ratio: ratio,
                                        animeBackdrop: TmdbImage.landscape(details.item.backdropPath), anime: true)
                        } else {
                            EpisodeCard(episode: AntiSpoiler.read(model.store.values).masked(episode, watched: seen), watched: seen, ratio: ratio)
                        }
                    }
                    .buttonStyle(CardButtonStyle())
                    // Numéros d'anime-sama : les marques « Vu » et les alertes suivent ceux de TMDB.
                    if animeMode {
                        button
                    } else {
                        button.episodeMenu(show: details.item, season: s, episode: episode, watched: seen, episodes: episodes, ended: details.ended)
                    }
                }
            }
            .padding(.vertical, 20)
        }
        .scrollClipDisabled()
        .frame(minHeight: Theme.Layout.still.height + 150, alignment: .top)
        .focusSection()
    }

    // MARK: Chargement

    private func blockedMessage(age: Int?, limit: Int) -> LocalizedStringKey {
        if let age {
            "Ce titre est classé \(age)+ : au-delà de la limite de ce profil (\(limit) ans)."
        } else {
            "Ce titre n'a pas de classification vérifiée : il est masqué pour les profils limités aux \(limit) ans."
        }
    }

    private func load() async {
        failed = false
        do {
            let access = try await model.catalog.access(type: item.type, id: item.id)
            blocked = access == .allowed ? nil : access
            guard blocked == nil else { return }
            let loaded = try await model.catalog.details(type: item.type, id: item.id)
            let asksAnime = item.type == .tv && loaded.animation && AnimeMode.allowed(item.id) && anime == nil
            animePending = asksAnime
            details = loaded
            // Série cochée avant la sortie d'un épisode : la marque est revue.
            if model.isIn(.watched, item) { model.settle(loaded.item) }
            if asksAnime {
                let found = await model.anime.series(item.id)
                // Fiche quittée pendant l'attente : redemandée au retour.
                guard !Task.isCancelled else { return }
                anime = found
                animePending = false
            }
            if item.type == .tv, season == nil { season = firstSeason(loaded) }
        } catch {
            failed = details == nil
        }
    }

    private func loadEpisodes() async {
        guard item.type == .tv, let season else { return }
        let key = SeasonKey(season: season, anime: animeMode)
        // Jamais les épisodes d'une autre saison sous le numéro choisi : ils lanceraient le mauvais.
        if episodesSeason != key { episodes = [] }
        if key.anime, let anime {
            episodes = AnimeMode.episodes(anime, season: season)
            episodesSeason = key
            return
        }
        // Passer vite d'une saison à l'autre ne lit que la dernière.
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled, let found = try? await model.catalog.episodes(tvId: item.id, season: season), !Task.isCancelled else { return }
        episodes = found
        episodesSeason = key
    }

    private struct SeasonKey: Hashable {
        var season: Int?
        var anime: Bool
    }
}
