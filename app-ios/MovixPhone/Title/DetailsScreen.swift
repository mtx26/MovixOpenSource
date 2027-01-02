import AVKit
import SwiftUI

/// Fiche d'un film ou d'une série. Mêmes règles que celle de l'Apple TV, disposée pour le pouce :
/// affiche, boutons et résumé en haut, puis un onglet à la fois.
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
    /// Gardées : revenir sur l'onglet ne les recharge pas.
    @State private var pictures: TitlePictures?
    @State private var part: Part?
    @State private var unfolded = false
    /// Résumé caché par l'anti-spoil, montré à la demande sur cette fiche.
    @State private var reveals = false
    /// L'en-tête est passé sous la barre du haut : elle prend un fond, le titre et le bouton principal.
    @State private var scrolled = false
    /// Onglets assez hauts pour que le champ des commentaires ne les cache pas.
    @State private var tabsClear = false
    /// « En cours » d'après le compte ; `nil` : inconnu, l'iPhone décide.
    @State private var history: TitleHistory?
    @State private var refused = false
    @State private var comments: CommentThread?

    enum Part: CaseIterable, Hashable {
        case episodes, saga, cast, videos, images, similar, facts, comments

        var title: LocalizedStringKey {
            switch self {
            case .episodes: "Épisodes"
            case .saga: "Saga"
            case .similar: "Similaires"
            case .cast: "Distribution"
            case .videos: "Vidéos"
            case .images: "Images"
            case .comments: "Commentaires"
            case .facts: "Détails"
            }
        }
    }

    private struct SeasonKey: Hashable {
        var season: Int?
        var anime: Bool
        var list = EpisodeLists.Kind.tmdb
    }

    private var seasonKey: SeasonKey { SeasonKey(season: season, anime: animeMode, list: details?.listKind ?? .tmdb) }

    private var shown: MediaItem { details?.item ?? item }

    var body: some View {
        GeometryReader { screen in
            ScrollViewReader { scroll in
                ScrollView {
                    if case .blocked(let age, let limit)? = blocked {
                        StateView(icon: "lock", title: "Contenu restreint", detail: .blocked(age: age, limit: limit)).padding(.top, 120)
                    } else if failed {
                        StateView(icon: "wifi.slash", title: "Catalogue injoignable", detail: "Vérifie ta connexion, puis réessaie.",
                                  action: "Réessayer") { Task { await load() } }.padding(.top, 120)
                    } else if details != nil || model.accounts.ageLimit == 0 {
                        // Le clavier réduit `size` et grandit `safeAreaInsets` d'autant : la hauteur ne bouge pas.
                        content(scroll, top: screen.safeAreaInsets.top, height: screen.size.height + screen.safeAreaInsets.top + screen.safeAreaInsets.bottom)
                    } else {
                        // Sous une limite d'âge, rien du titre avant sa vérification.
                        ProgressView().padding(.top, 240)
                    }
                }
                .toolbar { if blocked == nil { bar } }
                .safeAreaInset(edge: .bottom) {
                    if blocked == nil, tabsClear, let details, current(details) == .comments, let comments { CommentComposer(thread: comments) }
                }
            }
        }
        .background(Ink.background)
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle(Text(verbatim: scrolled ? shown.title : ""))
        .toolbarBackground(scrolled ? .visible : .hidden, for: .navigationBar)
        // Autre profil pendant que la fiche est ouverte : la restriction est revérifiée.
        .task(id: model.catalogRevision) { await load() }
        .task(id: seasonKey) { await loadEpisodes() }
        .task(id: item.key) {
            clips = (try? await model.api.videos(type: item.type, id: item.id)) ?? []
        }
        .task(id: model.accounts.account?.token) { await votes.load(item, accounts: model.accounts) }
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
        .overlay(alignment: .bottom) {
            if votes.problem == .signedOut { Notice(text: Text("Connecte-toi pour voter.")) }
        }
        .animation(.default, value: votes.problem)
        .onChange(of: votes.problem) { if votes.problem == .refused { refused = true } }
        // Le serveur demande un contrôle anti-robot que seul le site sait passer.
        .alert("Ton vote n'est pas passé", isPresented: $refused) {
            Button("Annuler", role: .cancel) {}
            Button("Voter sur le site") { openURL(SiteLink.title(item, host: model.accounts.siteHost)) }
        } message: { Text("Movix vérifie les votes sur son site. Tu peux voter là-bas, le résultat s'affichera ici.") }
        .sensoryFeedback(.success, trigger: votes.votes?.mine) { _, new in new != nil }
        .fullScreenCover(item: $trailer) { clip in
            TrailerScreen(clip: clip, title: shown.title).environment(\.locale, model.language.locale)
        }
    }

    @ToolbarContentBuilder
    private var bar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if scrolled, let details {
                Button { playMain(details) } label: { Label { playLabel } icon: { Image(systemName: "play.fill") } }
                    .tint(Theme.accent)
            } else {
                ShareLink(item: SiteLink.title(item, host: model.accounts.siteHost)) { Label("Partager", systemImage: "square.and.arrow.up") }
            }
        }
    }

    private static let tabsId = "tabs"

    private func content(_ scroll: ScrollViewProxy, top: CGFloat, height: CGFloat) -> some View {
        LazyVStack(alignment: .leading, spacing: 20, pinnedViews: .sectionHeaders) {
            VStack(alignment: .leading, spacing: 16) {
                header(top).onGeometryChange(for: Bool.self) { $0.frame(in: .global).maxY < top + 10 } action: { scrolled = $0 }
                VStack(alignment: .leading, spacing: 14) {
                    Text(verbatim: facts).font(.subheadline).foregroundStyle(Ink.soft)
                    playButton
                    if let details {
                        ForEach(MovieVersion.of(details.item), id: \.self) { version in
                            Button { router.launch(target(details, version), model: model) } label: {
                                Label { versionLabel(version) } icon: { Image(systemName: "play.fill") }
                            }
                            .buttonStyle(WideButtonStyle(primary: false))
                        }
                        HStack(spacing: 12) {
                            if let clip = trailerClip(details) {
                                Button { trailer = clip } label: { Label("Bande-annonce", systemImage: "video") }
                            }
                            Button { router.push(.download(mainTarget(details))) } label: { Label("Télécharger", systemImage: "arrow.down.to.line") }
                        }
                        .buttonStyle(WideButtonStyle(primary: false))
                        if anime != nil {
                            Button { switchAnimeMode(details) } label: {
                                Label("Mode animés", systemImage: animeMode ? "checkmark" : "sparkles")
                            }
                            .buttonStyle(WideButtonStyle(primary: false))
                            .accessibilityAddTraits(animeMode ? .isSelected : [])
                        }
                        actions(details)
                        summary
                        VoteRow(votes: votes.votes) { vote in Task { await votes.vote(vote, on: details.item, accounts: model.accounts) } }
                    }
                }
                .padding(.horizontal, Ink.side)
            }
            .background(alignment: .top) { tint(top) }
            if let details {
                SwiftUI.Section {
                    // Peu de commentaires : la page doit pouvoir monter assez pour montrer le champ.
                    section(current(details), details).frame(minHeight: current(details) == .comments ? height * 0.6 : nil, alignment: .top)
                } header: {
                    TabRow(values: parts(details), selected: current(details)) { Text($0.title) } action: { value in
                        part = value
                        // Un onglet plus court ne laisse pas la page au milieu de nulle part.
                        // Commentaires : la page monte, le champ pour écrire a alors sa place.
                        if scrolled || value == .comments { scroll.scrollTo(Self.tabsId, anchor: .top) }
                    }
                    .onGeometryChange(for: Bool.self) { $0.frame(in: .global).maxY < height - 260 } action: { tabsClear = $0 }
                    .background(scrolled ? Ink.background : .clear)
                    .id(Self.tabsId)
                }
                .sensoryFeedback(.selection, trigger: part)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(30)
            }
        }
        .padding(.bottom, 24)
    }

    /// Couleur de l'image, étalée derrière le haut de la fiche.
    private func tint(_ top: CGFloat) -> some View {
        RemoteImage(url: TmdbImage.poster(shown.posterPath), maxPixel: 64, placeholder: .clear)
            .blur(radius: 50, opaque: true)
            .opacity(0.45)
            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.4), .black], startPoint: .top, endPoint: .bottom) }
            .padding(.top, -top)
            .accessibilityHidden(true)
    }

    // MARK: En-tête

    private func header(_ top: CGFloat) -> some View {
        Color.clear
            .frame(height: 300)
            .overlay(alignment: .top) {
                // Sous la barre du haut, et étirée quand on tire la page vers le bas.
                GeometryReader { area in
                    let above = max(top, area.frame(in: .global).minY)
                    RemoteImage(url: TmdbImage.backdrop(shown.backdropPath), maxPixel: 1280, placeholder: .clear)
                        .frame(width: area.size.width, height: 250 + above)
                        .overlay { LinearGradient(colors: [.black.opacity(0.35), .clear], startPoint: .top, endPoint: .center) }
                        .mask { LinearGradient(stops: [.init(color: .black, location: 0.45), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
                        .offset(y: -above)
                }
                .accessibilityHidden(true)
            }
            .overlay(alignment: .bottomLeading) {
                HStack(alignment: .bottom, spacing: 14) {
                    RemoteImage(url: TmdbImage.poster(shown.posterPath), maxPixel: 513, placeholder: Ink.waiting)
                        .frame(width: 117, height: 176)
                        .clipShape(RoundedRectangle(cornerRadius: Ink.corner))
                        .overlay(RoundedRectangle(cornerRadius: Ink.corner).stroke(Ink.line))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 9) {
                        Text(verbatim: shown.title).font(.title2.bold()).lineLimit(3).minimumScaleFactor(0.8)
                            .accessibilityAddTraits(.isHeader)
                        HStack(spacing: 6) {
                            if let year = shown.year { Tag(text: Text(verbatim: year)) }
                            if let age = details?.certification, !age.isEmpty { Tag(text: Text(verbatim: age)) }
                            if let rating = shown.rating, rating > 0 {
                                Tag(text: Text(verbatim: Format.rating(rating, locale: model.language.locale)), icon: "star.fill", color: Ink.star)
                            }
                        }
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, Ink.side)
            }
    }

    private var summary: some View {
        let hidden = item.type == .tv && !reveals && AntiSpoiler.read(model.store.values).hidesShowOverview
        return Group {
            if hidden, !shown.overview.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Label("Résumé caché", systemImage: "eye.slash").font(.subheadline).foregroundStyle(Ink.muted)
                    Button { reveals = true } label: {
                        Text("Montrer le résumé").font(.subheadline.weight(.semibold)).foregroundStyle(.white).frame(minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(PressStyle())
                }
            } else {
                if let tagline = details?.tagline {
                    Text(verbatim: tagline).font(.subheadline.weight(.semibold).italic()).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
                }
                overviewText
            }
        }
    }

    private var overviewText: some View {
        Group {
            if !shown.overview.isEmpty {
                Button { unfolded.toggle() } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: shown.overview)
                            .font(.subheadline).lineSpacing(3).foregroundStyle(Ink.soft).lineLimit(unfolded ? nil : 3).multilineTextAlignment(.leading)
                        HStack(spacing: 5) {
                            Text(unfolded ? "Réduire" : "Lire la suite")
                            Image(systemName: unfolded ? "chevron.up" : "chevron.down").font(.caption.bold())
                        }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var facts: String {
        var facts: [String?] = [String(localized: item.type == .tv ? "Série" : "Film", bundle: L10n.bundle)]
        if let details {
            if item.type == .tv {
                let count = animeMode ? anime?.seasons.count ?? 0 : details.startedSeasons.count
                if count > 0 { facts.append(L10n.plural("^[\(count) saison](inflect: true)")) }
                let aired = animeMode ? 0 : details.airedCount
                if aired > 0 { facts.append(L10n.plural("^[\(aired) épisode](inflect: true)")) }
            } else {
                facts.append(details.runtime.map(Format.duration(minutes:)))
            }
            facts.append(details.genres.prefix(item.type == .tv ? 2 : 3).joined(separator: ", "))
        }
        // Insécable avant le point : il ne commence jamais une ligne.
        return facts.compactMap(\.self).joined(separator: "\u{00A0}· ")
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

    /// Progression à montrer sur le bouton : celle du film, ou de l'épisode à reprendre.
    private var progress: Progress? {
        let found = if item.type == .movie {
            Library.progress(model.store.values, Library.movieProgressKey(item.id))
        } else {
            resume.flatMap { Library.progress(model.store.values, Library.episodeProgressKey(item.id, season: $0.season, episode: $0.episode)) }
        }
        return found.flatMap { $0.position > 0 && $0.duration > 0 && !Library.isFinished($0) ? $0 : nil }
    }

    /// Vu sur un lecteur web du site : l'endroit exact n'est pas connu, la lecture part du début.
    private var estimate: Int? { history?.estimate(model.store.values, type: item.type, id: item.id, at: resume) }

    /// Comme sur le site : la barre de ce qui est déjà vu est dans le bouton.
    private var playButton: some View {
        Button { if let details { playMain(details) } } label: {
            HStack(spacing: 12) {
                let left = progress.map { Text("il reste \(Format.duration(minutes: max(1, Int($0.duration - $0.position) / 60)))") }
                Label { playLabel } icon: { Image(systemName: "play.fill") }
                if let note = left ?? estimate.map({ Text("≈ \($0) % · estimé") }) {
                    Color.white.opacity(0.4).frame(width: 1, height: 20)
                    note.font(.footnote.weight(.medium)).opacity(0.9)
                }
            }
        }
        .buttonStyle(WideButtonStyle())
        .overlay(alignment: .bottom) {
            if let progress { WatchBar(ratio: progress.position / progress.duration, color: .white) }
        }
        .clipShape(RoundedRectangle(cornerRadius: Ink.button))
        .disabled(details == nil)
        .accessibilityIdentifier("play")
    }

    private var playLabel: Text {
        if let resume { return Text("Reprendre S\(resume.season) É\(resume.episode)") }
        return progress == nil ? Text("Regarder") : Text("Reprendre")
    }

    private func actions(_ details: Details) -> some View {
        let item = details.item
        let wanted = model.isIn(.watchlist, item), favorite = model.isIn(.favorites, item), watched = model.isIn(.watched, item)
        let listed = model.customLists.contains { $0.contains(id: item.id, type: item.type.path) }
        let graph = ExplorePage.cineGraph(nil).isOpen(ageLimit: model.accounts.ageLimit)
        return HStack(alignment: .top, spacing: 0) {
            // En cours ou vu : le titre ne va plus dans « À voir ».
            action("À voir", icon: wanted ? "bookmark.fill" : "bookmark", on: wanted) { model.toggle(.watchlist, item) }
                .disabled(!model.canWatchlist(item, inProgress: history?.isInProgress))
            action("Favoris", icon: favorite ? "heart.fill" : "heart", on: favorite) { model.toggle(.favorites, item) }
            action("Vu", icon: "checkmark", on: watched) { model.toggle(.watched, item) }
            action("Listes", icon: "text.badge.plus", on: listed) { router.overlay = .lists(item.listItem) }
            // Rien à montrer, pas de bouton : un menu vide ne s'ouvre pas.
            let party = model.accounts.ageLimit == 0
            if party || graph || offersAlert(details) {
                Menu {
                    if party { Button { router.overlay = .party(mainTarget(details)) } label: { Label { Text(verbatim: "WatchParty") } icon: { Image(systemName: "person.2") } } }
                    MovieAlertMenu(item: item, releases: details.releases)
                    ShowAlertMenu(details: details)
                    if graph {
                        Button { router.push(.explore(.cineGraph(CineEntity(item)))) } label: { Label("CinéGraph", systemImage: "point.3.connected.trianglepath.dotted") }
                    }
                } label: { actionLabel("Plus", icon: "ellipsis", on: false) }
            }
        }
        .padding(.vertical, 4)
        .sensoryFeedback(.impact(weight: .light), trigger: [wanted, favorite, watched])
    }

    /// Mêmes conditions que `MovieAlertMenu` et `ShowAlertMenu`.
    private func offersAlert(_ details: Details) -> Bool {
        let id = details.item.id
        return details.item.type == .tv
            ? ReleaseAlerts.hasShow(model.store[ReleaseAlerts.showsKey], id) || (details.status != nil && !details.ended)
            : ReleaseAlerts.has(model.store[ReleaseAlerts.moviesKey], id) || !ReleaseAlerts.awaited(details.releases).isEmpty
    }

    private func action(_ title: LocalizedStringKey, icon: String, on: Bool, perform: @escaping () -> Void) -> some View {
        Button(action: perform) { actionLabel(title, icon: icon, on: on) }
            .buttonStyle(PressStyle())
            .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func actionLabel(_ title: LocalizedStringKey, icon: String, on: Bool) -> some View {
        ActionLabel(title: title, icon: icon, on: on)
    }

    /// Lire : l'épisode à reprendre, sinon le premier de la première saison ; le film sinon.
    private func playMain(_ details: Details) { router.launch(mainTarget(details), model: model) }

    private func mainTarget(_ details: Details) -> PlayTarget {
        guard item.type == .tv else {
            return PlayTarget(request: PlayRequest(type: .movie, tmdbId: item.id), title: details.item.title, backdropPath: details.item.backdropPath)
        }
        let season = resume?.season ?? seasonNumbers(details).first ?? 1
        let first = animeMode ? anime.flatMap { AnimeMode.episodes($0, season: season).first?.number } : nil
        return target(details, season: season, episode: resume?.episode ?? first ?? 1)
    }

    private func target(_ details: Details, _ version: MovieVersion) -> PlayTarget {
        PlayTarget(request: PlayRequest(type: .movie, tmdbId: item.id, version: version), title: details.item.title, backdropPath: details.item.backdropPath)
    }

    private func versionLabel(_ version: MovieVersion) -> Text {
        let name = Text("Regarder la version \(version.name)")
        return version.runtime.map { name + Text(verbatim: " · " + Format.duration(minutes: $0)) } ?? name
    }

    private func target(_ details: Details, season: Int, episode: Int) -> PlayTarget {
        let title = season == self.season ? episodes.first { $0.number == episode }?.title : nil
        return PlayTarget(
            // Œuvre pas encore reçue : le lecteur décidera du mode.
            request: PlayRequest(type: .tv, tmdbId: item.id, season: season, episode: episode, anime: animePending ? nil : animeMode),
            title: details.item.title, backdropPath: details.item.backdropPath,
            episodeTitle: title?.isEmpty == false ? title : nil, seasons: seasonNumbers(details)
        )
    }

    private func trailerClip(_ details: Details) -> VideoClip? {
        VideoClips.trailer(in: clips) ?? details.trailerKey.map { VideoClip(key: $0, name: "", type: "Trailer") }
    }

    // MARK: Onglets

    private func parts(_ details: Details) -> [Part] {
        Part.allCases.filter { part in
            switch part {
            case .episodes: item.type == .tv && !seasonNumbers(details).isEmpty
            case .saga: details.saga != nil
            case .similar: !details.similar.isEmpty
            case .facts, .images: true
            case .comments: model.store[MovixComment.hiddenKey] != "true"
            case .cast: !details.cast.isEmpty || !details.crew.isEmpty
            case .videos: !clips.isEmpty
            }
        }
    }

    private func current(_ details: Details) -> Part {
        let all = parts(details)
        return part.flatMap { all.contains($0) ? $0 : nil } ?? all[0]
    }

    @ViewBuilder
    private func section(_ part: Part, _ details: Details) -> some View {
        switch part {
        case .episodes: episodeList(details)
        case .saga: if let saga = details.saga { SagaFilmsStrip(saga: saga, current: item.id) }
        case .similar:
            Strip(title: Text("Titres similaires"), icon: "sparkles") {
                ForEach(details.similar, id: \.key) { PosterButton(item: $0) }
            }
        case .cast:
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 20) {
                ForEach(uniquePeople(details.cast), id: \.id) { PersonButton(person: $0) }
            }
            .padding(.horizontal, Ink.side)
            if !details.crew.isEmpty {
                BlockTitle(item.type == .tv ? "Équipe de la série" : "Équipe du film").padding(.horizontal, Ink.side).padding(.top, 10)
                LazyVStack(spacing: 0) { ForEach(details.crew, id: \.id) { CrewRow(person: $0) } }
            }
        case .videos:
            LazyVStack(spacing: 18) { ForEach(clips) { clip in ClipButton(clip: clip) { trailer = clip } } }
                .padding(.horizontal, Ink.side)
        case .images: PictureGallery(item: details.item, pictures: $pictures)
        case .comments: CommentList(item: details.item, thread: $comments)
        case .facts: factList(details)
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
        if animePending { [] } else if animeMode, let anime { AnimeMode.ranks(anime) } else { details.listedSeasons }
    }

    private func seasonLabel(_ number: Int, _ details: Details) -> Text {
        if animeMode, !AntiSpoiler.read(model.store.values).hidesSeasonNames,
           let name = anime.flatMap({ AnimeMode.season($0, number)?.name }), !name.isEmpty { return Text(verbatim: name) }
        if !animeMode, number == 0 { return Text("Épisodes spéciaux") }
        let upcoming = !animeMode && details.upcomingSeasons.contains(number)
        // Les noms viennent de TMDB : une autre liste découpe ses saisons autrement.
        if !animeMode, details.listKind == .tmdb, !AntiSpoiler.read(model.store.values).hidesSeasonNames, let name = details.seasonNames[number] {
            return upcoming ? Text("\(name) · À venir") : Text(verbatim: name)
        }
        return upcoming ? Text("Saison \(number) · À venir") : Text("Saison \(number)")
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
            if !seasonNumbers(next).contains(season ?? 0) { season = firstSeason(next) }
        }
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
            if !animeMode, let lists = details.lists, lists.options.count > 1 {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Liste des épisodes de").font(.subheadline).foregroundStyle(Ink.soft).padding(.horizontal, Ink.side)
                    ChipRow {
                        ForEach(lists.options, id: \.self) { kind in
                            Chip(label: Text(verbatim: kind.name), selected: kind == details.listKind) { choose(kind, in: lists) }
                        }
                    }
                }
            }
            if !episodes.isEmpty {
                let seen = episodes.count { watched.contains("S\(number)E\($0.number)") }
                // Numéros d'anime-sama : les marques « Vu » suivent ceux de TMDB.
                (Text("^[\(episodes.count) épisode](inflect: true)") + (animeMode || seen == 0 ? Text(verbatim: "") : Text(verbatim: " · ") + (seen == 1 ? Text("1 vu") : Text("\(seen) vus"))))
                    .font(.footnote).foregroundStyle(Ink.muted).padding(.horizontal, Ink.side)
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
                    let row = Button { router.launch(target(details, season: number, episode: episode.number), model: model) } label: {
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
            // Déjà ouverte : la liste d'épisodes choisie reste à l'écran pendant la relecture.
            if details == nil || item.type == .movie { details = loaded }
            // Série cochée avant la sortie d'un épisode : la marque est revue.
            if model.isIn(.watched, item) { model.settle(loaded.item) }
            if asksAnime {
                let found = await model.anime.series(item.id)
                guard !Task.isCancelled else { return }
                anime = found
                animePending = false
            }
            if item.type == .tv {
                let listed = (try? await model.catalog.series(item.id)) ?? loaded
                guard !Task.isCancelled else { return }
                details = listed
                if !seasonNumbers(listed).contains(season ?? 0) { season = firstSeason(listed) }
            }
        } catch {
            failed = details == nil && !Task.isCancelled
        }
    }

    private func loadEpisodes() async {
        guard item.type == .tv, let season else { return }
        let key = seasonKey
        episodesFailed = false
        // Jamais les épisodes d'une autre saison sous le numéro choisi : ils lanceraient le mauvais.
        if episodesSeason != key { episodes = [] }
        if key.anime, let anime {
            episodes = AnimeMode.episodes(anime, season: season)
            episodesSeason = key
            return
        }
        let found = try? await model.catalog.listedEpisodes(tvId: item.id, season: season)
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
            picture
                .frame(width: 132, height: 74)
                .overlay(alignment: .bottom) { if let ratio, ratio > 0 { WatchBar(ratio: ratio) } }
                .overlay(alignment: .topTrailing) {
                    if watched {
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).padding(5)
                            .background(Theme.accent, in: Circle()).padding(5)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Ink.corner))
            VStack(alignment: .leading, spacing: 4) {
                (episode.title.isEmpty ? Text("Épisode \(episode.number)") : Text(verbatim: "\(episode.number). \(episode.title)"))
                    .font(.subheadline.weight(.semibold)).lineLimit(2)
                let summary = Format.episodeSummary(episode, hidden: hidesOverview)
                if !summary.isEmpty { Text(verbatim: summary).font(.caption).foregroundStyle(Ink.muted).lineLimit(3) }
                if watched { state("Vu", "checkmark") } else if let ratio, ratio > 0 { state("En cours", "play.fill") }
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

private extension EpisodeRow {
    @ViewBuilder
    var picture: some View {
        if hidesImage {
            Ink.waiting.overlay { Label("Image masquée", systemImage: "eye.slash").labelStyle(TightLabel()).font(.caption2.weight(.semibold)).foregroundStyle(Ink.soft) }
        } else {
            RemoteImage(url: TmdbImage.still(episode.stillPath) ?? show, maxPixel: 500, placeholder: Ink.waiting)
                .overlay { Image(systemName: "play.fill").font(.system(size: 15)).padding(10).background(.black.opacity(0.5), in: Circle()) }
        }
    }

    func state(_ title: LocalizedStringKey, _ icon: String) -> some View {
        Label(title, systemImage: icon).labelStyle(TightLabel()).font(.caption2.weight(.semibold)).foregroundStyle(Ink.soft)
    }
}

/// Icône et nom d'une action de la fiche.
private struct ActionLabel: View {
    let title: LocalizedStringKey
    let icon: String
    let on: Bool
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 20, weight: .medium)).foregroundStyle(on ? Theme.accent : .white).frame(height: 24)
            Text(title).font(.caption).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 52)
        .opacity(enabled ? 1 : 0.35)
        .contentShape(.rect)
    }
}

/// Délais proposés, pour un film, une série ou un épisode.
func alertDelays(_ add: @escaping (Int) -> Void) -> some View {
    ForEach(TitleAlert.delays, id: \.self) { days in Button { add(days) } label: { TitleAlert.delay(days) } }
}

/// « M'alerter » pour toute une série : chaque nouvel épisode. Rien pour une série finie, sauf pour retirer une alerte posée.
private struct ShowAlertMenu: View {
    let details: Details
    @Environment(AppModel.self) private var model

    var body: some View {
        let raw = model.store[ReleaseAlerts.showsKey], show = details.item
        if show.type == .tv, ReleaseAlerts.hasShow(raw, show.id) {
            Button { model.store.set(ReleaseAlerts.showsKey, ReleaseAlerts.removeShow(raw, show.id)) } label: { Label("Alerte activée", systemImage: "bell.fill") }
        } else if show.type == .tv, details.status != nil, !details.ended {
            Menu {
                SwiftUI.Section("Tous les nouveaux épisodes") {
                    alertDelays { days in
                        model.store.set(ReleaseAlerts.showsKey, ReleaseAlerts.addShow(model.store[ReleaseAlerts.showsKey], show: show, next: details.next, daysBefore: days))
                    }
                }
            } label: { Label("M'alerter", systemImage: "bell") }
        }
    }
}

/// « M'alerter » pour un film pas encore sorti : la sortie attendue, puis le délai. Rien pour un film sorti.
private struct MovieAlertMenu: View {
    let item: MediaItem
    let releases: [MovieRelease: String]
    @Environment(AppModel.self) private var model

    var body: some View {
        let raw = model.store[ReleaseAlerts.moviesKey]
        let awaited = ReleaseAlerts.awaited(releases)
        if item.type == .movie, ReleaseAlerts.has(raw, item.id) {
            Button { model.store.set(ReleaseAlerts.moviesKey, ReleaseAlerts.remove(raw, item.id)) } label: { Label("Alerte activée", systemImage: "bell.fill") }
        } else if item.type == .movie, !awaited.isEmpty {
            Menu {
                ForEach(awaited, id: \.self) { release in
                    Menu {
                        alertDelays { add(release, $0) }
                    } label: { named(release) }
                }
            } label: { Label("M'alerter", systemImage: "bell") }
        }
    }

    private func add(_ release: MovieRelease, _ days: Int) {
        model.store.set(ReleaseAlerts.moviesKey, ReleaseAlerts.add(model.store[ReleaseAlerts.moviesKey], movie: item, release: release,
                                                                  airDate: releases[release], daysBefore: days))
    }

    private func named(_ release: MovieRelease) -> Text {
        let day = ReleaseCalendar.shortDate(releases[release], after: "", locale: L10n.locale) ?? String(localized: "Date à venir", bundle: L10n.bundle)
        return release == .home ? Text("Sortie à la maison · \(day)") : Text("Sortie au cinéma · \(day)")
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
        let seen = SagaProgress(films, values: model.store.values).watched.count
        Strip(title: films.isEmpty ? Text(verbatim: saga.title) : Text(verbatim: saga.title + " · ") + Text("\(seen) / \(films.count) vus"), icon: "square.stack.3d.up", more: { router.push(.explore(.saga(loaded ?? saga))) }) {
            if films.isEmpty { SagaButton(saga: saga) }
            ForEach(films, id: \.key) { film in
                if film.id == current {
                    PosterCard(item: film, badge: Text("Actuel")).overlay(RoundedRectangle(cornerRadius: Ink.corner).stroke(Theme.accent, lineWidth: 2))
                } else {
                    PosterButton(item: film)
                }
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
            .padding(.bottom, 8)
            .padding(.horizontal, Ink.side)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// « J'aime » et « Je n'aime pas » d'un titre ou d'une liste partagée, avec leurs nombres.
struct VoteRow: View {
    let votes: MovixVotes?
    let action: (MovixVotes.Vote) -> Void

    var body: some View {
        HStack(spacing: 10) {
            button(.like, "J'aime", icon: "hand.thumbsup", count: votes?.likes)
            button(.dislike, "Je n'aime pas", icon: "hand.thumbsdown", count: votes?.dislikes)
        }
    }

    private func button(_ vote: MovixVotes.Vote, _ title: LocalizedStringKey, icon: String, count: Int?) -> some View {
        let mine = votes?.mine == vote
        return Button { action(vote) } label: {
            HStack(spacing: 10) {
                Image(systemName: mine ? icon + ".fill" : icon).foregroundStyle(mine ? Theme.accent : .white)
                Text(verbatim: "\(count ?? 0)").foregroundStyle(Ink.soft)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .background(.white.opacity(0.1), in: Capsule())
            .overlay(Capsule().stroke(Ink.line))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(verbatim: "\(count ?? 0)"))
        .accessibilityAddTraits(mine ? .isSelected : [])
    }
}
