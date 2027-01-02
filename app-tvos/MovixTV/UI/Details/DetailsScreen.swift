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
    @State private var episodesFailed = false
    /// Saison d'où viennent `episodes`.
    @State private var episodesSeason: SeasonKey?
    /// Œuvre d'anime-sama d'une série d'animation : ses saisons et épisodes remplacent ceux de TMDB.
    @State private var anime: AnimeWork?
    /// Œuvre encore demandée : ni saisons TMDB ni saisons anime, pour ne pas les voir basculer.
    @State private var animePending = false
    /// Choix fait avec le bouton « Mode animés » ; `nil` : celui du site par défaut.
    @State private var animeChoice: Bool?
    /// Menu « Liste des épisodes » ouvert.
    @State private var listing = false
    /// Vidéos YouTube de la fiche (TMDB), bande-annonce d'abord.
    @State private var clips: [VideoClip] = []
    @State private var votes = TitleVotes()
    @State private var trailer: VideoClip?
    /// « En cours » d'après le compte ; `nil` : inconnu, la télé décide.
    @State private var history: TitleHistory?
    @FocusState private var focusedPlay: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            Theme.background.ignoresSafeArea()
            if case .blocked(let age, let limit)? = blocked {
                MessageView(title: "Contenu restreint", message: .blocked(age: age, limit: limit), action: "Retour") {
                    if !router.path.isEmpty { router.path.removeLast() }
                }
                .padding(.leading, 120)
            } else if failed {
                MessageView(title: "Catalogue injoignable", message: LoadFailure.reason(),
                            action: "Réessayer") { Task { await load() } }
                    .padding(.leading, 120)
            } else if details != nil || model.accounts.ageLimit == 0 {
                // En attendant la suite, ce que la carte savait déjà.
                content
            } else {
                // Sous une limite d'âge, rien du titre avant sa vérification.
                Waiting()
            }
        }
        .ignoresSafeArea()
        .toolbar(.hidden, for: .navigationBar)
        // Autre profil pendant que la fiche est ouverte : la restriction est revérifiée.
        .task(id: model.catalogRevision) { await load() }
        .task(id: seasonKey) { await loadEpisodes() }
        .task(id: item.key) {
            clips = (try? await model.api.videos(type: item.type, id: item.id)) ?? []
        }
        .task(id: model.accounts.account?.profileId) {
            history = nil
            let found = await model.titleHistory(item)
            guard !Task.isCancelled else { return }
            // La saison proposée suit, sauf si une autre a été choisie entre-temps.
            let follows = !animePending && season == details.flatMap(firstSeason)
            history = found
            model.keep(found, for: item)
            if follows, item.type == .tv, let details { season = firstSeason(details) }
        }
        // Autre compte : son propre vote.
        .task(id: model.accounts.account?.token) { await votes.load(item, accounts: model.accounts) }
        .overlay(alignment: .top) {
            if let problem = votes.problem {
                Text(problem == .signedOut ? "Connecte-toi pour voter." : "Ton vote n'est pas passé. Réessaie.")
                    .topNotice()
            }
        }
        .animation(.default, value: votes.problem)
        .fullScreenCover(item: $trailer) { clip in
            TrailerScreen(clip: clip, title: details?.item.title ?? item.title) { trailer = nil }
                .environment(\.locale, model.language.locale)
                .followsReducedMotion()
        }
    }

    /// Bande-annonce de la langue de l'appli si TMDB en a une, sinon celle de la fiche.
    private func trailerClip(_ details: Details) -> VideoClip? {
        VideoClips.trailer(in: clips) ?? details.trailerKey.map { VideoClip(key: $0, name: "", type: "Trailer") }
    }

    private var content: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 32) {
                header(details?.item ?? item)
                    .padding(.top, 100)
                if let details { sections(details) }
            }
            .padding(.leading, Theme.Layout.pageLeading)
            .padding(.trailing, Theme.Layout.pageTrailing)
            .padding(.bottom, 100)
            .cornerBackdrop(details?.item.backdropPath ?? item.backdropPath)
        }
        .scrollClipDisabled()
    }

    @ViewBuilder
    private func sections(_ details: Details) -> some View {
        buttons(details)
        if item.type == .tv, !animePending, !seasonNumbers(details).isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 36) {
                    seasonPicker(details)
                        // Les saisons passées sortent à gauche, sans glisser sous la phrase de droite.
                        .mask { Color.black.padding(.vertical, -40).padding(.leading, -400) }
                    // L'appui long ne se devine pas. En mode animés, les épisodes n'ont pas de menu.
                    if !animeMode { HoldHint() }
                }
                episodeCount
            }
            if episodesFailed {
                // La sélection retourne à la saison choisie : le bouton va disparaître.
                LoadFailure("Épisodes injoignables") { focusedSeason = season; Task { await loadEpisodes() } }
            } else {
                episodeRow(details)
            }
        }
        if let saga = details.saga {
            SagaRow(saga: saga, current: item.id)
        }
        if !details.cast.isEmpty {
            CastRow(cast: details.cast, onAll: details.crew.isEmpty && details.actors.count <= details.cast.count ? nil : { router.path.append(.crew(item)) })
        }
        if !clips.isEmpty {
            ClipsRow(clips: clips) { trailer = $0 }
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
        CommentsRow(item: item)
    }

    // MARK: En-tête

    private func header(_ shown: MediaItem) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 20) {
                Badge(text: item.type == .tv ? "Série" : "Film")
                if let studio = details?.studio {
                    Text(verbatim: studio)
                        .font(Theme.body(27, weight: .medium))
                        .foregroundStyle(Theme.textMuted)
                }
            }
            Text(verbatim: shown.title)
                .font(Theme.display(84, extraBold: true))
                .tracking(-84 * 0.02)
                .foregroundStyle(Theme.text)
                .lineLimit(2)
                .frame(maxWidth: 1300, alignment: .leading)
            MetaLine(item: shown, details: details, full: true,
                     seasons: animeMode ? anime?.seasons.count : nil,
                     episodes: animeMode ? anime?.seasons.reduce(0) { $0 + $1.episodes.count } : nil,
                     movixRating: votes.votes?.rating, watched: model.isIn(.watched, item))
            if !shown.overview.isEmpty {
                SummaryButton(item: shown, secret: item.type == .tv && AntiSpoiler.read(model.store.values).hidesShowOverview)
                    // Seul à l'écran pendant le chargement, il prendrait le focus de « Regarder ».
                    .disabled(details == nil)
            }
        }
    }

    // MARK: Boutons

    private var resume: (season: Int, episode: Int)? {
        guard item.type == .tv else { return nil }
        if animeMode, let anime {
            return Library.resumeEpisode(model.store.values, tvId: item.id, server: history)
                .flatMap { AnimeMode.resume(anime, season: $0.season, episode: $0.episode) }
        }
        return Library.resumeEpisode(model.store.values, tvId: item.id, counts: details?.episodeCounts ?? [:], lastAired: details?.lastAired, server: history)
    }

    /// Lecture à reprendre : celle du film, ou de l'épisode proposé.
    private var progress: Progress? {
        let found = if item.type == .movie {
            Library.progress(model.store.values, Library.movieProgressKey(item.id))
        } else {
            resume.flatMap { Library.progress(model.store.values, Library.episodeProgressKey(item.id, season: $0.season, episode: $0.episode)) }
        }
        return found.flatMap { $0.position > 0 && $0.duration > 0 && !Library.isFinished($0) ? $0 : nil }
    }

    private func buttons(_ details: Details) -> some View {
        let inList = model.isInWatchlist(details.item)
        return ScrollViewReader { row in
            ScrollView(.horizontal) {
                HStack(spacing: Theme.Layout.buttonSpacing) {
                    Button { playMain(details) } label: {
                        Label { playTitle } icon: { Image(systemName: "play.fill") }
                    }
                    .buttonStyle(PillButtonStyle())
                    .focused($focusedPlay)

                    ForEach(MovieVersion.of(details.item), id: \.self) { version in
                        Button {
                            router.launch(PlayTarget(request: PlayRequest(type: .movie, tmdbId: item.id, version: version), title: details.item.title,
                                                     backdropPath: details.item.backdropPath), model: model)
                        } label: {
                            Label { versionLabel(version) } icon: { Image(systemName: "play.fill") }
                        }
                        .buttonStyle(PillButtonStyle())
                    }

                    if let clip = trailerClip(details) {
                        Button { trailer = clip } label: {
                            Label("Bande-annonce", systemImage: "film")
                        }
                        .buttonStyle(PillButtonStyle())
                    }

                    WatchlistButton(on: inList) { model.toggleWatchlist(details.item) }
                    .disabled(!model.canWatchlist(details.item, inProgress: history?.isInProgress))

                    MovieAlertButton(item: details.item, releases: details.releases)
                    ShowAlertButton(details: details)

                    TitleActions(item: details.item)
                    CineGraphButton(entity: CineEntity(details.item))
                    VoteButtons(item: details.item, votes: votes) { vote in
                        withAnimation(.easeOut(duration: 0.2)) { row.scrollTo(vote) }
                    }

                    // Comme le site : revenir aux saisons TMDB si des épisodes manquent.
                    if anime != nil {
                        Button { switchAnimeMode(details) } label: {
                            Label("Mode animés", systemImage: animeMode ? "checkmark" : "sparkles")
                        }
                        .buttonStyle(PillButtonStyle(selected: animeMode))
                    }
                }
            }
            .scrollClipDisabled()
        }
        .focusSection()
        .defaultFocus($focusedPlay, true)
    }

    /// Lire : l'épisode à reprendre, sinon le premier de la première saison ; le film sinon.
    private func playMain(_ details: Details) {
        guard item.type == .tv else {
            router.launch(PlayTarget(request: PlayRequest(type: .movie, tmdbId: item.id), title: details.item.title,
                                     backdropPath: details.item.backdropPath), model: model)
            return
        }
        let season = resume?.season ?? seasonNumbers(details).first ?? 1
        let first = animeMode ? anime.flatMap { AnimeMode.episodes($0, season: season).first?.number } : nil
        let episode = resume?.episode ?? first ?? 1
        launch(details, season: season, episode: episode)
    }

    private func launch(_ details: Details, season: Int, episode: Int) {
        let shown = season == self.season ? episodes.first { $0.number == episode } : nil
        router.launch(target(details, season: season, episode: episode, title: shown?.title), model: model)
    }

    private func target(_ details: Details, season: Int, episode: Int, title: String?) -> PlayTarget {
        // Œuvre pas encore reçue : le lecteur décidera du mode.
        PlayTarget(request: PlayRequest(type: .tv, tmdbId: item.id, season: season, episode: episode, anime: animePending ? nil : animeMode),
                   title: details.item.title, backdropPath: details.item.backdropPath,
                   episodeTitle: title?.isEmpty == false ? title : nil, seasons: seasonNumbers(details))
    }

    /// Vu sur un lecteur web du site : la télé ne sait pas où reprendre, la lecture part du début.
    private var estimate: Int? { history?.estimate(model.store.values, type: item.type, id: item.id, at: resume) }

    private var playLabel: Text {
        if let resume {
            return Text("Reprendre S\(resume.season) É\(resume.episode)")
        }
        return progress == nil ? Text("Regarder") : Text("Reprendre")
    }

    /// Le temps restant et la barre, sous le nom du bouton.
    @ViewBuilder private var playTitle: some View {
        if let progress {
            HStack(spacing: 16) {
                playLabel
                Text("il reste \(Format.duration(minutes: max(1, Int(progress.duration - progress.position) / 60)))").fontWeight(.medium).opacity(0.62)
            }
            .padding(.bottom, 10)
            .overlay(alignment: .bottom) { ProgressBar(ratio: progress.position / progress.duration, track: .gray.opacity(0.4)).clipShape(Capsule()) }
        } else if let estimate {
            HStack(spacing: 16) {
                Text("Regarder")
                Text("≈ \(estimate) % · estimé").fontWeight(.medium).opacity(0.62)
            }
        } else {
            playLabel
        }
    }

    private func versionLabel(_ version: MovieVersion) -> Text {
        let name = Text("Regarder la version \(version.name)")
        return version.runtime.map { name + Text(verbatim: " · " + Format.duration(minutes: $0)) } ?? name
    }

    // MARK: Saisons et épisodes

    private var animeMode: Bool {
        anime.map { animeChoice ?? opensInAnimeMode($0) } ?? false
    }

    /// Pas d'office si l'épisode à reprendre n'existe pas dans anime-sama : la fiche ne saurait plus où reprendre.
    private func opensInAnimeMode(_ work: AnimeWork) -> Bool {
        AnimeMode.onByDefault(item.id) && (Library.resumeEpisode(model.store.values, tvId: item.id).map {
            AnimeMode.resume(work, season: $0.season, episode: $0.episode) != nil
        } ?? true)
    }

    private func seasonNumbers(_ details: Details) -> [Int] {
        if animeMode, let anime { AnimeMode.ranks(anime) } else { details.listedSeasons }
    }

    private func seasonLabel(_ number: Int, _ details: Details) -> Text {
        if animeMode {
            let name = AntiSpoiler.read(model.store.values).hidesSeasonNames ? nil : anime.flatMap { AnimeMode.season($0, number)?.name }
            return name.flatMap { $0.isEmpty ? nil : Text(verbatim: $0) } ?? Text("Saison \(number)")
        }
        if number == 0 { return Text("Épisodes spéciaux") }
        // Une autre liste ne découpe pas les saisons comme TMDB : ses noms iraient à d'autres épisodes.
        let named = details.listKind == .tmdb && !AntiSpoiler.read(model.store.values).hidesSeasonNames
        let name = (named ? details.seasonNames[number] : nil) ?? String(localized: "Saison \(number)", bundle: L10n.bundle)
        return Text(verbatim: details.upcomingSeasons.contains(number) ? String(localized: "\(name) · À venir", bundle: L10n.bundle) : name)
    }

    private func switchAnimeMode(_ details: Details) {
        animeChoice = !animeMode
        season = firstSeason(details)
    }

    /// Autre liste d'épisodes : gardée pour cette série, comme sur le site.
    private func choose(_ kind: EpisodeLists.Kind, in lists: EpisodeLists) {
        model.store.set(EpisodeLists.key(item.id), lists.choice(kind, model.store.values))
        Task {
            guard let next = try? await model.catalog.series(item.id) else { return }
            details = next
            if !seasonNumbers(next).contains(season ?? -1) { season = firstSeason(next) }
        }
    }

    /// « TMDB · 1 saison, 10 épisodes », la liste montrée cochée.
    private func listActions(_ lists: EpisodeLists, shown: EpisodeLists.Kind) -> [DialogAction] {
        lists.options.map { kind in
            let size = lists.size(kind)
            let line = "\(kind.name) · " + L10n.plural("^[\(size.seasons) saison](inflect: true)") + ", " + L10n.plural("^[\(size.episodes) épisode](inflect: true)")
            return DialogAction(label: "\(line)", icon: kind == shown ? "checkmark" : nil) { choose(kind, in: lists) }
        }
    }

    /// Saison de l'épisode à reprendre, sinon la première ; les épisodes spéciaux viennent après.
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
                if !animeMode, let lists = details.lists, lists.options.count > 1 {
                    Button { listing = true } label: { Label("Liste : \(details.listKind.name)", systemImage: "list.bullet") }
                        .buttonStyle(PillButtonStyle(compact: true))
                        .padding(.leading, 24)
                        .dialog("Liste des épisodes", message: "\(item.title) · Il manque des épisodes, ou un épisode déjà sorti ne se lance pas ? Change de liste.",
                                isPresented: $listing, stacked: true, actions: listActions(lists, shown: details.listKind))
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

    /// « 8 épisodes · 3 vus » ; en mode animés, les numéros ne sont pas ceux des marques « Vu ».
    private var episodeCount: some View {
        let marked = Library.watchedEpisodes(model.store.values, item.id), number = season ?? 1
        let seen = animeMode ? 0 : episodes.filter { marked.contains("S\(number)E\($0.number)") }.count
        let count = L10n.plural("^[\(episodes.count) épisode](inflect: true)")
        let viewed = seen == 1 ? String(localized: "1 vu", bundle: L10n.bundle) : String(localized: "\(seen) vus", bundle: L10n.bundle)
        return Text(verbatim: episodes.isEmpty ? " " : seen == 0 ? count : "\(count) · \(viewed)")
            .font(Theme.body(27, weight: .medium))
            .foregroundStyle(Theme.textMuted)
    }

    private func episodeRow(_ details: Details) -> some View {
        let watched = Library.watchedEpisodes(model.store.values, item.id)
        let spoiler = AntiSpoiler.read(model.store.values)
        let show = TmdbImage.landscape(details.item.backdropPath)
        return ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 36) {
                ForEach(episodes) { episode in
                    let s = season ?? 1
                    let progress = Library.progress(model.store.values, Library.episodeProgressKey(item.id, season: s, episode: episode.number))
                    let seen = watched.contains("S\(s)E\(episode.number)")
                    let ratio = progress.map { $0.duration > 0 ? $0.position / $0.duration : 0 }
                    let button = Button { launch(details, season: s, episode: episode.number) } label: {
                        if animeMode {
                            EpisodeCard(episode: episode, watched: seen, ratio: ratio, show: show, anime: true)
                        } else {
                            EpisodeCard(episode: spoiler.masked(episode, watched: seen), watched: seen, ratio: ratio, show: show,
                                        hidesImage: spoiler.hidesImage(watched: seen), hidesOverview: spoiler.hidesOverview(watched: seen))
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

    private func load() async {
        failed = false
        do {
            let access = try await model.catalog.access(type: item.type, id: item.id)
            blocked = access == .allowed ? nil : access
            guard blocked == nil else { return }
            let loaded = try await model.catalog.details(type: item.type, id: item.id)
            async let otherLists = listedSeries()
            let asksAnime = item.type == .tv && loaded.animation && AnimeMode.allowed(item.id) && anime == nil
            animePending = asksAnime
            let first = details == nil
            details = loaded
            // Les boutons arrivent sur une page déjà affichée : la sélection leur est donnée.
            if first { Task { @MainActor in focusedPlay = true } }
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
            // Autre liste d'épisodes que TMDB : sa saison s'ouvre, sauf si une autre a été choisie entre-temps.
            guard let listed = await otherLists, !Task.isCancelled else { return }
            let follows = season == firstSeason(loaded)
            details = listed
            if follows || !seasonNumbers(listed).contains(season ?? -1) { season = firstSeason(listed) }
        } catch {
            failed = details == nil
        }
    }

    /// Ses autres listes viennent de TVmaze, qui peut tarder : la fiche s'affiche sans les attendre.
    private func listedSeries() async -> Details? {
        guard item.type == .tv else { return nil }
        return try? await model.catalog.series(item.id)
    }

    private func loadEpisodes() async {
        guard item.type == .tv, let season else { return }
        let key = seasonKey
        // Jamais les épisodes d'une autre saison sous le numéro choisi : ils lanceraient le mauvais.
        if episodesSeason != key { episodes = [] }
        episodesFailed = false
        if key.anime, let anime {
            episodes = AnimeMode.episodes(anime, season: season)
            episodesSeason = key
            return
        }
        // Passer vite d'une saison à l'autre ne lit que la dernière.
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        let found = try? await model.catalog.listedEpisodes(tvId: item.id, season: season)
        guard !Task.isCancelled else { return }
        guard let found else { episodesFailed = episodes.isEmpty; return }
        episodes = found
        episodesSeason = key
    }

    private struct SeasonKey: Hashable {
        var season: Int?
        var anime: Bool
        var list: EpisodeLists.Kind
    }

    private var seasonKey: SeasonKey { SeasonKey(season: season, anime: animeMode, list: details?.listKind ?? .tmdb) }
}
