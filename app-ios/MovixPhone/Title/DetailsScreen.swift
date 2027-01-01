import AVKit
import SwiftUI

/// Fiche d'un film ou d'une série. Mêmes règles que celle de l'Apple TV, disposée pour le pouce :
/// affiche et bouton principal en haut, puis un onglet à la fois.
struct DetailsScreen: View {
    let item: MediaItem

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.openURL) private var openURL

    @State private var details: Details?
    @State private var failed = false
    /// Titre hors de la restriction d'âge du profil : la fiche n'est pas montrée.
    @State private var blocked: Access?
    @State private var season: Int?
    @State private var episodes: [Episode] = []
    /// Saison d'où viennent `episodes`.
    @State private var episodesSeason: SeasonKey?
    @State private var episodesFailed = false
    /// Œuvre d'anime-sama d'une série d'animation : ses saisons et épisodes remplacent ceux de TMDB.
    @State private var anime: AnimeWork?
    @State private var animePending = false
    /// Choix fait avec « Mode animés » ; `nil` : celui du site par défaut.
    @State private var animeChoice: Bool?
    @State private var clips: [VideoClip] = []
    @State private var votes = TitleVotes()
    @State private var trailer: VideoClip?
    @State private var part: Part = .overview
    @State private var unfolded = false
    /// L'en-tête est passé sous la barre du haut : elle prend un fond et le titre.
    @State private var scrolled = false

    enum Part: CaseIterable, Hashable {
        case episodes, overview, cast, videos, comments, facts

        var title: LocalizedStringKey {
            switch self {
            case .episodes: "Épisodes"
            case .overview: "Aperçu"
            case .cast: "Distribution"
            case .videos: "Vidéos"
            case .comments: "Commentaires"
            case .facts: "Détails"
            }
        }
    }

    private struct SeasonKey: Hashable {
        var season: Int?
        var anime: Bool
    }

    private var shown: MediaItem { details?.item ?? item }

    var body: some View {
        ScrollView {
            if case .blocked(let age, let limit)? = blocked {
                StateView(icon: "lock", title: "Contenu restreint", detail: .blocked(age: age, limit: limit)).padding(.top, 180)
            } else if failed {
                StateView(icon: "wifi.slash", title: "Catalogue injoignable", detail: "Vérifie ta connexion, puis réessaie.",
                          action: "Réessayer") { Task { await load() } }.padding(.top, 180)
            } else if details != nil || model.accounts.ageLimit == 0 {
                content
            } else {
                // Sous une limite d'âge, rien du titre avant sa vérification.
                ProgressView().padding(.top, 300)
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(Ink.background)
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle(Text(verbatim: scrolled ? shown.title : ""))
        .toolbarBackground(scrolled ? .visible : .hidden, for: .navigationBar)
        .toolbar {
            if blocked == nil, details != nil {
                Button { openURL(SiteLink.page("download/\(item.type.path)/\(item.id)", host: model.accounts.siteHost)) } label: {
                    Label("Télécharger sur le site", systemImage: "arrow.down.to.line")
                }
            }
            if blocked == nil {
                ShareLink(item: SiteLink.title(item, host: model.accounts.siteHost)) { Label("Partager", systemImage: "square.and.arrow.up") }
            }
        }
        // Autre profil pendant que la fiche est ouverte : la restriction est revérifiée.
        .task(id: model.catalogRevision) { await load() }
        .task(id: SeasonKey(season: season, anime: animeMode)) { await loadEpisodes() }
        .task(id: item.key) {
            clips = (try? await model.api.videos(type: item.type, id: item.id, language: Settings.language.tmdbCode)) ?? []
        }
        .task(id: model.accounts.account?.token) { await votes.load(item, accounts: model.accounts) }
        .overlay(alignment: .top) {
            if let problem = votes.problem {
                Notice(text: Text(problem == .signedOut ? "Connecte-toi pour voter." : "Ton vote n'est pas passé. Réessaie."))
            }
        }
        .animation(.default, value: votes.problem)
        .sensoryFeedback(.success, trigger: votes.votes?.mine) { _, new in new != nil }
        .fullScreenCover(item: $trailer) { clip in
            TrailerScreen(clip: clip, title: shown.title).environment(\.locale, model.language.locale)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 24) {
            header.onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).maxY < 130 } action: { scrolled = $0 }
            VStack(alignment: .leading, spacing: 14) {
                playButton
                if let details {
                    HStack(spacing: 10) {
                        if let clip = trailerClip(details) {
                            Button { trailer = clip } label: { Label("Bande-annonce", systemImage: "film") }
                                .buttonStyle(WideButtonStyle(primary: false))
                        }
                        if anime != nil {
                            Button { switchAnimeMode(details) } label: {
                                Label("Mode animés", systemImage: animeMode ? "checkmark" : "sparkles")
                            }
                            .buttonStyle(WideButtonStyle(primary: false))
                            .accessibilityAddTraits(animeMode ? .isSelected : [])
                        }
                    }
                    actions(details.item)
                    voteRow(details.item)
                }
            }
            .padding(.horizontal, Ink.side)
            if let details {
                VStack(alignment: .leading, spacing: 20) {
                    ChipRow {
                        ForEach(parts(details), id: \.self) { value in
                            Chip(label: Text(value.title), selected: value == current(details)) { part = value }
                        }
                    }
                    section(current(details), details)
                }
                .sensoryFeedback(.selection, trigger: part)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(30)
            }
        }
        .padding(.bottom, Ink.tabBar + 24)
    }

    // MARK: En-tête

    private var header: some View {
        Color.clear
            .frame(height: 420)
            .overlay(alignment: .top) {
                // Étirée quand on tire la page vers le bas.
                GeometryReader { area in
                    let pull = max(0, area.frame(in: .scrollView).minY)
                    RemoteImage(url: TmdbImage.backdrop(shown.backdropPath), maxPixel: 1280, placeholder: Ink.card)
                        .frame(width: area.size.width, height: 330 + pull)
                        .overlay {
                            LinearGradient(stops: [.init(color: .black.opacity(0.35), location: 0), .init(color: .clear, location: 0.3),
                                                   .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom)
                        }
                        .offset(y: -pull)
                }
                .accessibilityHidden(true)
            }
            .overlay(alignment: .bottomLeading) {
                HStack(alignment: .bottom, spacing: 14) {
                    RemoteImage(url: TmdbImage.poster(shown.posterPath), maxPixel: 513, placeholder: Ink.card)
                        .frame(width: 108, height: 162)
                        .clipShape(RoundedRectangle(cornerRadius: Ink.corner))
                        .overlay(RoundedRectangle(cornerRadius: Ink.corner).stroke(Ink.line))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: shown.title).font(.title2.bold()).lineLimit(3).minimumScaleFactor(0.8)
                            .accessibilityAddTraits(.isHeader)
                        Text(verbatim: facts).font(.subheadline).foregroundStyle(Ink.soft)
                        HStack(spacing: 6) {
                            if let rating = shown.rating, rating > 0 {
                                Tag(text: Text(verbatim: Format.rating(rating, locale: model.language.locale)), icon: "star.fill", color: Ink.star)
                            }
                            if let age = details?.certification, !age.isEmpty { Tag(text: Text(verbatim: age)) }
                            if model.isIn(.watched, shown) { Tag(text: Text("Vu"), icon: "checkmark") }
                        }
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, Ink.side)
            }
    }

    private var facts: String {
        var facts = [shown.year]
        if let details {
            if item.type == .tv {
                let count = animeMode ? anime?.seasons.count ?? 0 : details.startedSeasons.count
                if count > 0 { facts.append(String(localized: "^[\(count) saison](inflect: true)", bundle: L10n.bundle)) }
            } else {
                facts.append(details.runtime.map(Format.duration(minutes:)))
            }
            facts += details.genres.prefix(2).map { $0 }
        }
        // Insécable avant le point : il ne commence jamais une ligne.
        return facts.compactMap(\.self).joined(separator: "\u{00A0}· ")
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

    /// Progression à montrer sur le bouton : celle du film, ou de l'épisode à reprendre.
    private var progress: Progress? {
        let found = if item.type == .movie {
            Library.progress(model.store.values, Library.movieProgressKey(item.id))
        } else {
            resume.flatMap { Library.progress(model.store.values, Library.episodeProgressKey(item.id, season: $0.season, episode: $0.episode)) }
        }
        return found.flatMap { $0.position > 0 && $0.duration > 0 && !Library.isFinished($0) ? $0 : nil }
    }

    /// Comme sur le site : la barre de ce qui est déjà vu est dans le bouton.
    private var playButton: some View {
        Button { if let details { playMain(details) } } label: {
            VStack(spacing: 2) {
                Label { playLabel } icon: { Image(systemName: "play.fill") }
                if let progress {
                    Text("Il reste \(Format.duration(minutes: max(1, Int(progress.duration - progress.position) / 60)))")
                        .font(.caption.weight(.medium)).opacity(0.85)
                }
            }
            .padding(.vertical, progress == nil ? 0 : 6)
        }
        .buttonStyle(WideButtonStyle())
        .overlay(alignment: .bottom) {
            if let progress { WatchBar(ratio: progress.position / progress.duration, color: .white) }
        }
        .clipShape(RoundedRectangle(cornerRadius: Ink.corner))
        .disabled(details == nil)
        .accessibilityIdentifier("play")
    }

    private var playLabel: Text {
        if let resume { return Text("Reprendre S\(resume.season) É\(resume.episode)") }
        return progress == nil ? Text("Regarder") : Text("Reprendre")
    }

    private func actions(_ item: MediaItem) -> some View {
        let wanted = model.isIn(.watchlist, item), favorite = model.isIn(.favorites, item), watched = model.isIn(.watched, item)
        let listed = model.customLists.contains { $0.contains(id: item.id, type: item.type.path) }
        return HStack(alignment: .top, spacing: 0) {
            action("À voir", icon: wanted ? "checkmark" : "plus", on: wanted) { model.toggle(.watchlist, item) }
            action("Favori", icon: favorite ? "heart.fill" : "heart", on: favorite) { model.toggle(.favorites, item) }
            action("Vu", icon: watched ? "eye.fill" : "eye", on: watched) { model.toggle(.watched, item) }
            action("Listes", icon: listed ? "bookmark.fill" : "bookmark", on: listed) { router.overlay = .lists(item.listItem) }
            if ExplorePage.cineGraph(nil).isOpen(ageLimit: model.accounts.ageLimit) {
                action("CinéGraph", icon: "point.3.connected.trianglepath.dotted", on: false) {
                    router.push(.explore(.cineGraph(CineEntity(item))))
                }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: [wanted, favorite, watched])
    }

    private func action(_ title: LocalizedStringKey, icon: String, on: Bool, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            VStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(on ? Theme.accent : .white)
                    .frame(width: 50, height: 50)
                    .background(Ink.card, in: Circle())
                    .overlay(Circle().stroke(on ? Theme.accent.opacity(0.6) : Ink.line))
                Text(title).font(.caption).foregroundStyle(Ink.soft).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func voteRow(_ item: MediaItem) -> some View {
        HStack(spacing: 10) {
            voteButton(.like, "J'aime", icon: "hand.thumbsup", count: votes.votes?.likes, item)
            voteButton(.dislike, "Je n'aime pas", icon: "hand.thumbsdown", count: votes.votes?.dislikes, item)
        }
    }

    private func voteButton(_ vote: MovixVotes.Vote, _ title: LocalizedStringKey, icon: String, count: Int?, _ item: MediaItem) -> some View {
        let mine = votes.votes?.mine == vote
        return Button { Task { await votes.vote(vote, on: item, accounts: model.accounts) } } label: {
            HStack(spacing: 8) {
                Image(systemName: mine ? icon + ".fill" : icon).foregroundStyle(mine ? Theme.accent : .white)
                Text(title).lineLimit(1).minimumScaleFactor(0.8)
                if let count { Text(verbatim: "\(count)").foregroundStyle(Ink.muted) }
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Ink.card, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(mine ? .isSelected : [])
    }

    /// Lire : l'épisode à reprendre, sinon le premier de la première saison ; le film sinon.
    private func playMain(_ details: Details) {
        guard item.type == .tv else {
            return router.launch(PlayTarget(request: PlayRequest(type: .movie, tmdbId: item.id), title: details.item.title,
                                            backdropPath: details.item.backdropPath), model: model)
        }
        let season = resume?.season ?? seasonNumbers(details).first ?? 1
        let first = animeMode ? anime.flatMap { AnimeMode.episodes($0, season: season).first?.number } : nil
        launch(details, season: season, episode: resume?.episode ?? first ?? 1)
    }

    private func launch(_ details: Details, season: Int, episode: Int) {
        let title = season == self.season ? episodes.first { $0.number == episode }?.title : nil
        router.launch(PlayTarget(
            // Œuvre pas encore reçue : le lecteur décidera du mode.
            request: PlayRequest(type: .tv, tmdbId: item.id, season: season, episode: episode, anime: animePending ? nil : animeMode),
            title: details.item.title, backdropPath: details.item.backdropPath,
            episodeTitle: title?.isEmpty == false ? title : nil, seasons: seasonNumbers(details)
        ), model: model)
    }

    private func trailerClip(_ details: Details) -> VideoClip? {
        VideoClips.trailer(in: clips) ?? details.trailerKey.map { VideoClip(key: $0, name: "", type: "Trailer") }
    }

    // MARK: Onglets

    private func parts(_ details: Details) -> [Part] {
        Part.allCases.filter { part in
            switch part {
            case .episodes: item.type == .tv && !seasonNumbers(details).isEmpty
            case .overview, .comments, .facts: true
            case .cast: !details.cast.isEmpty
            case .videos: !clips.isEmpty
            }
        }
    }

    private func current(_ details: Details) -> Part {
        let all = parts(details)
        return all.contains(part) ? part : all[0]
    }

    @ViewBuilder
    private func section(_ part: Part, _ details: Details) -> some View {
        switch part {
        case .episodes: episodeList(details)
        case .overview: overview(details)
        case .cast:
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 20) {
                ForEach(uniquePeople(details.cast), id: \.id) { PersonButton(person: $0) }
            }
            .padding(.horizontal, Ink.side)
        case .videos:
            LazyVStack(spacing: 18) { ForEach(clips) { clip in ClipButton(clip: clip) { trailer = clip } } }
                .padding(.horizontal, Ink.side)
        case .comments: CommentList(item: details.item)
        case .facts: factList(details)
        }
    }

    @ViewBuilder
    private func overview(_ details: Details) -> some View {
        let hidden = item.type == .tv && AntiSpoiler.read(model.store.values).hidesShowOverview
        VStack(alignment: .leading, spacing: 30) {
            if !shown.overview.isEmpty {
                Button { unfolded.toggle() } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        (hidden && !unfolded ? Text("Résumé caché") : Text(verbatim: shown.overview))
                            .font(.body).foregroundStyle(Ink.soft).lineLimit(unfolded ? nil : 4).multilineTextAlignment(.leading)
                        Text(unfolded ? "Réduire" : "Lire la suite").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, Ink.side)
            }
            if let saga = details.saga { SagaFilmsStrip(saga: saga, current: item.id) }
            if !details.similar.isEmpty {
                Strip(title: Text("Titres similaires"), icon: "sparkles") {
                    ForEach(details.similar, id: \.key) { PosterButton(item: $0) }
                }
            }
        }
    }

    private func factList(_ details: Details) -> some View {
        VStack(spacing: 0) {
            fact("Réalisation", details.makers.joined(separator: ", "))
            fact("Genres", details.genres.joined(separator: ", "))
            fact("Studio", details.studio)
            fact("Durée", details.runtime.map(Format.duration(minutes:)))
            fact("Année", shown.year)
            fact("Classification", details.certification)
            fact("Note des membres", votes.votes?.rating.map { Format.rating($0, locale: model.language.locale) })
        }
        .padding(.horizontal, Ink.side)
    }

    @ViewBuilder
    private func fact(_ title: LocalizedStringKey, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text(title).foregroundStyle(Ink.muted)
                Spacer(minLength: 0)
                Text(verbatim: value).multilineTextAlignment(.trailing)
            }
            .font(.subheadline)
            .padding(.vertical, 13)
            .overlay(alignment: .bottom) { Ink.line.frame(height: 0.5) }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Saisons et épisodes

    private var animeMode: Bool { anime.map { animeChoice ?? opensInAnimeMode($0) } ?? false }

    /// Pas d'office si l'épisode à reprendre n'existe pas dans anime-sama : la fiche ne saurait plus où reprendre.
    private func opensInAnimeMode(_ work: AnimeWork) -> Bool {
        AnimeMode.onByDefault(item.id) && (Library.resumeEpisode(model.store.values, tvId: item.id).map {
            AnimeMode.resume(work, season: $0.season, episode: $0.episode) != nil
        } ?? true)
    }

    private func seasonNumbers(_ details: Details) -> [Int] {
        if animePending { [] } else if animeMode, let anime { AnimeMode.ranks(anime) } else { details.seasonNumbers }
    }

    private func seasonLabel(_ number: Int, _ details: Details) -> Text {
        if animeMode, !AntiSpoiler.read(model.store.values).hidesSeasonNames,
           let name = anime.flatMap({ AnimeMode.season($0, number)?.name }), !name.isEmpty { return Text(verbatim: name) }
        return !animeMode && details.upcomingSeasons.contains(number) ? Text("Saison \(number) · À venir") : Text("Saison \(number)")
    }

    private func switchAnimeMode(_ details: Details) {
        animeChoice = !animeMode
        season = firstSeason(details)
    }

    private func firstSeason(_ details: Details) -> Int? {
        let numbers = seasonNumbers(details)
        return resume.map(\.season).flatMap { numbers.contains($0) ? $0 : nil } ?? numbers.first
    }

    private func episodeList(_ details: Details) -> some View {
        let watched = Library.watchedEpisodes(model.store.values, item.id)
        let spoiler = AntiSpoiler.read(model.store.values)
        let number = season ?? 1
        return VStack(alignment: .leading, spacing: 16) {
            ChipRow {
                ForEach(seasonNumbers(details), id: \.self) { value in
                    Chip(label: seasonLabel(value, details), selected: value == season) { season = value }
                }
            }
            if episodesFailed {
                StateView(title: "Épisodes injoignables", action: "Réessayer") { Task { await loadEpisodes() } }
            } else if episodes.isEmpty {
                ProgressView().frame(maxWidth: .infinity).padding(30)
            }
            LazyVStack(spacing: 18) {
                ForEach(episodes) { episode in
                    let seen = watched.contains("S\(number)E\(episode.number)")
                    let progress = Library.progress(model.store.values, Library.episodeProgressKey(item.id, season: number, episode: episode.number))
                    let row = Button { launch(details, season: number, episode: episode.number) } label: {
                        EpisodeRow(episode: animeMode ? episode : spoiler.masked(episode, watched: seen), watched: seen,
                                   ratio: progress.map { $0.duration > 0 ? $0.position / $0.duration : 0 },
                                   show: TmdbImage.landscape(details.item.backdropPath),
                                   hidesImage: !animeMode && spoiler.hidesImage(watched: seen),
                                   hidesOverview: !animeMode && spoiler.hidesOverview(watched: seen))
                    }
                    .buttonStyle(PressStyle())
                    // Numéros d'anime-sama : les marques « Vu » et les alertes suivent ceux de TMDB.
                    if animeMode {
                        row
                    } else {
                        row.episodeMenu(show: details.item, season: number, episode: episode, watched: seen, episodes: episodes, ended: details.ended)
                    }
                }
            }
            .padding(.horizontal, Ink.side)
        }
    }

    // MARK: Chargement

    private func load() async {
        failed = false
        do {
            let access = try await model.catalog.access(type: item.type, id: item.id)
            blocked = access == .allowed ? nil : access
            guard blocked == nil else { return }
            let loaded = try await model.catalog.details(type: item.type, id: item.id)
            let asksAnime = item.type == .tv && loaded.animation && AnimeMode.allowed(item.id) && anime == nil
            animePending = asksAnime
            if details == nil, item.type == .tv { part = .episodes }
            details = loaded
            // Série cochée avant la sortie d'un épisode : la marque est revue.
            if model.isIn(.watched, item) { model.settle(loaded.item) }
            if asksAnime {
                let found = await model.anime.series(item.id)
                guard !Task.isCancelled else { return }
                anime = found
                animePending = false
            }
            if item.type == .tv, season == nil { season = firstSeason(loaded) }
        } catch {
            failed = details == nil && !Task.isCancelled
        }
    }

    private func loadEpisodes() async {
        guard item.type == .tv, let season else { return }
        let key = SeasonKey(season: season, anime: animeMode)
        episodesFailed = false
        // Jamais les épisodes d'une autre saison sous le numéro choisi : ils lanceraient le mauvais.
        if episodesSeason != key { episodes = [] }
        if key.anime, let anime {
            episodes = AnimeMode.episodes(anime, season: season)
            episodesSeason = key
            return
        }
        let found = try? await model.catalog.episodes(tvId: item.id, season: season)
        guard !Task.isCancelled else { return }
        guard let found else { return episodesFailed = episodes.isEmpty }
        episodes = found
        episodesSeason = key
    }
}

/// Une personne créditée deux fois (deux rôles) n'apparaît qu'une fois.
func uniquePeople(_ cast: [CastMember]) -> [CastMember] {
    var seen = Set<Int>()
    return cast.filter { $0.id > 0 && seen.insert($0.id).inserted }
}

/// Épisode : image, numéro, titre, durée et début du résumé.
private struct EpisodeRow: View {
    let episode: Episode
    let watched: Bool
    let ratio: Double?
    let show: URL?
    let hidesImage: Bool
    let hidesOverview: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RemoteImage(url: hidesImage ? show : TmdbImage.still(episode.stillPath) ?? show, maxPixel: 500, placeholder: Ink.card)
                .frame(width: 132, height: 74)
                .overlay { Image(systemName: "play.fill").font(.system(size: 15)).padding(10).background(.black.opacity(0.5), in: Circle()) }
                .overlay(alignment: .bottom) { if let ratio, ratio > 0 { WatchBar(ratio: ratio) } }
                .overlay(alignment: .topTrailing) {
                    if watched {
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).padding(5)
                            .background(Theme.accent, in: Circle()).padding(5)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: episode.title.isEmpty ? "\(episode.number)" : "\(episode.number). \(episode.title)")
                    .font(.subheadline.weight(.semibold)).lineLimit(2)
                let summary = Format.episodeSummary(episode, hidden: hidesOverview)
                if !summary.isEmpty { Text(verbatim: summary).font(.caption).foregroundStyle(Ink.muted).lineLimit(3) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityValue(watched ? Text("Vu") : Text(verbatim: ""))
    }
}

/// Films de la saga, dans l'ordre de sortie.
private struct SagaFilmsStrip: View {
    let saga: Saga
    let current: Int
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var loaded: Saga?

    var body: some View {
        let films = loaded?.films ?? []
        Strip(title: Text(verbatim: saga.title), icon: "square.stack.3d.up", more: { router.push(.explore(.saga(loaded ?? saga))) }) {
            if films.isEmpty { SagaButton(saga: saga) }
            ForEach(films, id: \.key) { film in
                PosterButton(item: film).opacity(film.id == current ? 0.5 : 1).disabled(film.id == current)
            }
        }
        .task(id: "\(saga.id)|\(model.catalogRevision)") { loaded = try? await model.catalog.saga(saga.id) }
    }
}

/// Message bref en haut de l'écran.
struct Notice: View {
    let text: Text

    var body: some View {
        text.font(.subheadline.weight(.semibold)).foregroundStyle(.white)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(Ink.line))
            .padding(.top, 8)
            .padding(.horizontal, Ink.side)
            .transition(.move(edge: .top).combined(with: .opacity))
    }
}
