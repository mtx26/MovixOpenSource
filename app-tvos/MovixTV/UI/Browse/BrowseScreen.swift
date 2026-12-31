import SwiftUI

/// Accueil, Films, Séries et Animés : même écran, autre registre.
struct BrowseScreen: View {
    let page: BrowsePage

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.rootFocus) private var rootFocus

    private enum LoadState {
        case loading, loaded([CatalogRow]), missingKey, failed, ageUnknown, emptyForProfile
    }

    @State private var state: LoadState = .loading
    /// `catalogRevision` pour laquelle `state` a été chargé.
    @State private var loadedRevision: Int?
    @State private var heroKey: String?
    /// Genre choisi en haut de la page ; `nil` : les rangées.
    @State private var genre: Int?
    @State private var heroDetails: Details?
    /// Épisode à reprendre de la bannière.
    @State private var heroEpisode: Episode?
    /// « Reprendre » filtré pour un profil limité.
    @State private var allowedContinue: [ContinueEntry] = []
    @State private var allowedRevision: Int?
    @FocusState private var focusedCard: String?
    /// Dans chaque rangée plutôt qu'en tête de liste : amenée en haut par `scrollTo`, elle garde son titre sous le fondu.
    private static let rowTop: CGFloat = 36
    /// La personne a déjà bougé sur la page : plus rien ne déplace son choix.
    @State private var moved = false
    /// Place de la carte « Reprendre » choisie, partie pendant qu'un autre écran couvrait la page.
    @State private var lostPlace: Int?
    /// « Reprendre » est apparue pendant qu'un écran couvrait la page.
    @State private var bornCovered = false

    /// Autre profil, clé ou langue : rien de l'ancien chargement ne se montre en attendant le nouveau.
    private var visibleState: LoadState {
        loadedRevision == model.catalogRevision ? state : .loading
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            switch visibleState {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .missingKey:
                MessageView(
                    title: "Ajoute ta clé TMDB",
                    message: "Le catalogue vient de TMDB. Crée une clé gratuite sur themoviedb.org, puis saisis-la dans les paramètres.",
                    action: "Ouvrir les paramètres"
                ) { router.show(.settings) }
            case .failed:
                MessageView(
                    title: "Impossible de charger le catalogue",
                    message: "Vérifie la connexion de la télé, puis réessaie.",
                    action: "Réessayer"
                ) { Task { await load() } }
            case .ageUnknown:
                MessageView(
                    title: "Restriction d'âge inconnue",
                    message: "Le serveur Movix ne répond pas : la restriction d'âge de ce profil ne peut pas être vérifiée, rien n'est affiché.",
                    action: "Réessayer"
                ) { Task { await load() } }
            case .emptyForProfile:
                MessageView(
                    title: "Rien pour ce profil ici",
                    message: "Aucun titre de cette page n'est classé pour l'âge de ce profil.",
                    action: "Réessayer"
                ) { Task { await load() } }
            case .loaded(let rows):
                if let genre {
                    PagedGrid(spec: GenrePages.spec(page, genre: genre), leading: 0) { EmptyView() }
                        .padding(.top, 80)
                        // Les affiches passées s'effacent sous les pastilles.
                        .mask { Color.black.padding(.top, 112).ignoresSafeArea() }
                        // Autre profil : la grille ne garde rien de l'ancien.
                        .id(model.catalogRevision)
                } else {
                    loaded(rows)
                }
                if page != .home { GenreBar(page: page, genre: $genre) }
            }
        }
        .task(id: LoadKey(revision: model.catalogRevision, homeRows: page == .home ? model.homeRows : nil)) { await load() }
        .task(id: ContinueFilterKey(entries: model.continueWatching, revision: model.catalogRevision)) {
            guard page == .home, model.accounts.ageLimit != 0 else { return }
            let revision = model.catalogRevision
            let allowed = await model.catalog.allowedOnly(model.continueWatching) { TitleRef(type: $0.type, id: $0.id) }
            guard !Task.isCancelled else { return }
            allowedContinue = allowed
            allowedRevision = revision
        }
        .claimRootFocus(on: stateTag)
        .onChange(of: focusedCard) { old, key in
            // « Qui regarde ? » ou un avis passé par-dessus la page n'est pas un geste sur elle.
            if old != nil, case .loaded = visibleState, router.overlay?.returnsToCard != false { moved = true }
            guard let key else { return }
            withAnimation(.easeOut(duration: 0.2)) { heroKey = key }
        }
        .task(id: heroItem.map { $0.resume?.key ?? $0.item.key }) {
            // Infos de la bannière (genres, saisons) un court instant après le focus :
            // défiler vite ne lance pas une requête par carte.
            heroEpisode = nil
            // Épisode suivant de la même série : son titre reste affiché.
            if heroDetails?.item.key != heroItem?.item.key { heroDetails = nil }
            guard let hero = heroItem else { return }
            let item = hero.item
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let details = try? await model.catalog.details(type: item.type, id: item.id)
            guard !Task.isCancelled else { return }
            // Série d'animation : anime-sama peut tarder, la série s'affiche sans l'attendre.
            if details?.animation == true { heroDetails = details }
            let episode = await resumedEpisode(hero.resume)
            guard !Task.isCancelled else { return }
            // Ensemble : le résumé de la série ne passe pas avant celui de l'épisode.
            heroEpisode = episode
            heroDetails = details
        }
    }

    /// Change quand l'écran passe d'un état à l'autre : le focus est alors redonné au contenu.
    private var stateTag: String {
        switch visibleState {
        case .loading: "loading"
        case .missingKey: "missingKey"
        case .failed: "failed"
        case .ageUnknown: "ageUnknown"
        case .emptyForProfile: "emptyForProfile"
        case .loaded(let rows): "loaded:\(rows.count)"
        }
    }

    /// Bande-annonce du titre mis en avant : coupée dès qu'une fiche ou un lecteur
    /// passe par-dessus, ou si le réglage est désactivé.
    private var bannerVideo: String? {
        guard BannerTrailerSetting.enabled(), genre == nil, router.overlay == nil, router.path.isEmpty else { return nil }
        return heroDetails?.trailerKey
    }

    // MARK: Contenu

    private var continueEntries: [ContinueEntry] {
        guard page == .home else { return [] }
        // Sans restriction : la liste telle quelle, sans attendre.
        if model.accounts.ageLimit == 0 { return model.continueWatching }
        return allowedRevision == model.catalogRevision ? allowedContinue : []
    }

    private func loaded(_ rows: [CatalogRow]) -> some View {
        ZStack(alignment: .topLeading) {
            HeroBackdrop(path: heroItem?.item.backdropPath ?? heroDetails?.item.backdropPath,
                         video: bannerVideo)
                // Déborde sous le rail, sans élargir la page.
                .frame(width: 1920 - Theme.Layout.railWidth, alignment: .trailing)

            VStack(alignment: .leading, spacing: 0) {
                HeroInfo(item: heroItem?.item, details: heroDetails, resume: heroItem?.resume,
                         overview: heroItem?.resume?.bannerOverview(episode: heroEpisode, show: heroDetails?.item.overview, values: model.store.values))
                    .frame(height: 470, alignment: .bottomLeading)
                    .padding(.leading, Theme.Layout.contentLeading)

                ScrollViewReader { scroll in
                    ScrollView(.vertical) {
                        LazyVStack(alignment: .leading, spacing: 56 - Self.rowTop) {
                            if !continueEntries.isEmpty {
                                ContinueRow(entries: continueEntries, focus: $focusedCard, firstFocus: true)
                                    .padding(.top, Self.rowTop)
                                    .id(ContinueRow.rowID)
                            }
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                MediaRow(row: row, focus: $focusedCard,
                                         firstFocus: index == 0 && continueEntries.isEmpty)
                                    .padding(.top, Self.rowTop)
                            }
                        }
                        .padding(.bottom, 120)
                    }
                    // « Reprendre » arrivé après les autres rangées : la page s'ouvre dessus si personne n'a encore bougé.
                    .onChange(of: continueEntries.isEmpty) { _, empty in
                        if !empty, covered, !moved { bornCovered = true }
                        guard !empty, let focusedCard, let first = continueEntries.first else { return }
                        guard !moved else {
                            // Sinon la rangée choisie reste à sa place : la nouvelle la pousserait hors de l'écran.
                            if let row = focusedCard.split(separator: "|").first { scroll.scrollTo(String(row), anchor: .top) }
                            return
                        }
                        scroll.scrollTo(ContinueRow.rowID, anchor: .top)
                        // Un tour de boucle : la carte visée doit déjà être dans la hiérarchie.
                        Task { @MainActor in self.focusedCard = "\(ContinueRow.rowID)|\(first.mediaKey)" }
                    }
                    // Carte choisie partie (film fini, retirée) : sans ça plus rien n'a le focus, et Retour quitte l'appli.
                    .onChange(of: continueEntries.map(\.mediaKey)) { old, new in
                        guard let key = heroKey, let place = old.firstIndex(where: { key == "\(ContinueRow.rowID)|\($0)" }),
                              !new.contains(old[place]) else { return }
                        if covered { lostPlace = place; return }
                        // Partie d'elle-même pendant que la personne est dans le rail : elle y reste.
                        if case .rail = rootFocus?.wrappedValue { return }
                        Task { await focusNeighbour(of: place, rows) }
                    }
                    .onChange(of: covered) { _, covered in
                        guard !covered, lostPlace != nil || bornCovered else { return }
                        // Rangée née sous le lecteur, sans qu'une carte ait été choisie avant : la page s'ouvre sur elle.
                        let place = lostPlace ?? 0, toRow = bornCovered
                        (lostPlace, bornCovered) = (nil, false)
                        Task {
                            // Le temps que l'écran du dessus se ferme.
                            try? await Task.sleep(for: .milliseconds(450))
                            guard !self.covered else { return }
                            if toRow { scroll.scrollTo(ContinueRow.rowID, anchor: .top) }
                            await focusNeighbour(of: place, rows)
                        }
                    }
                    // Rangée née pendant que le lecteur couvrait la page : au retour, tvOS y pose le focus sans défiler jusqu'à elle.
                    .onChange(of: focusedCard) { old, key in
                        if old == nil, key?.hasPrefix("\(ContinueRow.rowID)|") == true { scroll.scrollTo(ContinueRow.rowID, anchor: .top) }
                    }
                }
                // Sur les côtés, la carte qui a le focus déborde librement ; en
                // haut, les rangées passées s'effacent sous la bannière au lieu
                // de recouvrir son titre et son résumé.
                .scrollClipDisabled()
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                            .frame(height: 36)
                        Color.black
                    }
                    .padding(.horizontal, -400)
                    .padding(.bottom, -400)
                }
            }
            // Les cartes, elles, s'arrêtent au rail.
            .clipped()
        }
    }

    /// Un lecteur ou une fiche est par-dessus la page.
    private var covered: Bool { router.overlay != nil || !router.path.isEmpty }

    /// La carte qui a pris la place de celle qui est partie, sinon la dernière, sinon la première des autres rangées.
    private func focusNeighbour(of place: Int, _ rows: [CatalogRow]) async {
        if !continueEntries.isEmpty {
            await holdFocus($focusedCard, on: "\(ContinueRow.rowID)|\(continueEntries[min(place, continueEntries.count - 1)].mediaKey)")
        } else if let row = rows.first(where: { !$0.items.isEmpty }) {
            await holdFocus($focusedCard, on: "\(row.id)|\(row.items[0].key)")
        }
    }

    // MARK: Bannière

    private func resumedEpisode(_ entry: ContinueEntry?) async -> Episode? {
        guard let entry, let season = entry.season, await !model.anime.resumesInAnimeMode(entry) else { return nil }
        return try? await model.catalog.episodes(tvId: entry.id, season: season).first { $0.number == entry.episode }
    }

    private struct HeroItem {
        var item: MediaItem
        var resume: ContinueEntry?
    }

    /// Titre de la carte qui a le focus, sinon le premier de la page.
    private var heroItem: HeroItem? {
        guard case .loaded(let rows) = visibleState else { return nil }
        if let key = heroKey {
            let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
            if parts.count == 2 {
                if parts[0] == ContinueRow.rowID, let entry = continueEntries.first(where: { $0.mediaKey == parts[1] }) {
                    return HeroItem(item: entry.placeholderItem, resume: entry)
                }
                if let item = rows.first(where: { $0.id == parts[0] })?.items.first(where: { $0.key == parts[1] }) {
                    return HeroItem(item: item)
                }
            }
        }
        if let entry = continueEntries.first { return HeroItem(item: entry.placeholderItem, resume: entry) }
        return rows.first?.items.first.map { HeroItem(item: $0) }
    }

    // MARK: Chargement

    private func load() async {
        if case .loaded = visibleState {} else { state = .loading }
        if loadedRevision != model.catalogRevision { moved = false }
        loadedRevision = model.catalogRevision
        // Accueil : rangées choisies dans les réglages.
        let specs = page == .home ? model.registry.homeRows(model.homeRows) : model.registry.rows(for: page)
        do {
            // Première vague : les rangées du premier écran, puis toutes (déjà en cache pour les premières).
            let first = specs.filter { $0.tier == 1 }
            if !first.isEmpty, first.count < specs.count {
                // En échec, la seconde vague décide du message.
                let rows = (try? await model.catalog.load(first)) ?? []
                guard !Task.isCancelled else { return }
                if !rows.isEmpty { state = .loaded(rows) }
            }
            let rows = try await model.catalog.load(specs)
            guard !Task.isCancelled else { return }
            if rows.isEmpty {
                state = (model.accounts.ageLimit ?? 0) > 0 ? .emptyForProfile : .failed
            } else {
                state = .loaded(rows)
            }
        } catch {
            guard !Task.isCancelled else { return }
            switch error {
            case TmdbError.missingKey: state = .missingKey
            case is AgeLimitUnknown: state = .ageUnknown
            default: state = .failed
            }
        }
    }
}

/// Ce qui recharge la page : nouvelle clé, langue ou profil, ou autres rangées d'accueil.
private struct LoadKey: Equatable {
    var revision: Int
    var homeRows: HomeRows?
}

/// Ce qui relance le filtrage de « Reprendre » : la liste ou le profil.
private struct ContinueFilterKey: Equatable {
    var entries: [ContinueEntry]
    var revision: Int
}

extension ContinueEntry {
    /// Titre minimal tiré des infos gardées avec la progression ; la fiche complète vient de TMDB.
    var placeholderItem: MediaItem {
        MediaItem(id: id, type: type, title: meta?.title ?? "", posterPath: nil, backdropPath: meta?.backdropPath,
                  overview: meta?.overview ?? "", rating: meta?.rating, year: meta?.year)
    }
}

/// Image de fond de la bannière, fondue vers la gauche et vers le bas.
struct HeroBackdrop: View {
    let path: String?
    /// Bande-annonce YouTube muette par-dessus l'image (accueil seulement).
    var video: String? = nil

    var body: some View {
        ZStack {
            if let path {
                RemoteImage(url: TmdbImage.backdrop(path), maxPixel: 1920, placeholder: .clear)
                    .frame(width: 1920, height: 1080)
                    .id(path)
                    .transition(.opacity)
            }
            if video != nil {
                BannerTrailerVideo(videoKey: video)
                    .frame(width: 1920, height: 1080)
            }
            LinearGradient(stops: [
                .init(color: Theme.background, location: 0),
                .init(color: Theme.background.opacity(0.85), location: 0.3),
                .init(color: Theme.background.opacity(0), location: 0.7),
            ], startPoint: .leading, endPoint: .trailing)
            LinearGradient(stops: [
                .init(color: Theme.background.opacity(0), location: 0.3),
                .init(color: Theme.background.opacity(0.7), location: 0.5),
                .init(color: Theme.background, location: 0.72),
            ], startPoint: .top, endPoint: .bottom)
        }
        .frame(width: 1920, height: 1080, alignment: .topLeading)
        .clipped()
        .animation(.easeOut(duration: 0.25), value: path)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Infos de la bannière : type, titre, note, année, saisons ou durée, genres, résumé.
struct HeroInfo: View {
    let item: MediaItem?
    let details: Details?
    var resume: ContinueEntry?
    /// Remplace le résumé du titre (épisode à reprendre).
    var overview: String?

    var body: some View {
        if let item {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 20) {
                    Badge(text: item.type == .tv ? "Série" : "Film")
                    if let resume, let s = resume.season, let e = resume.episode {
                        Text("Reprendre saison \(s), épisode \(e)")
                            .font(Theme.body(27, weight: .medium))
                            .foregroundStyle(Theme.textMuted)
                    }
                }
                Text(verbatim: details?.item.title ?? item.title)
                    .font(Theme.display(84, extraBold: true))
                    .tracking(-84 * 0.02)
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: 1300, alignment: .leading)
                MetaLine(item: details?.item ?? item, details: details)
                Text(verbatim: overview ?? (details?.item.overview).flatMap { $0.isEmpty ? nil : $0 } ?? item.overview)
                    .font(Theme.body(27))
                    .foregroundStyle(Theme.text.opacity(0.85))
                    .lineLimit(2, reservesSpace: true)
                    .frame(maxWidth: 860, alignment: .leading)
            }
            .id(item.key)
            .transition(.opacity)
        }
    }
}

/// « ★ 8,4   2022   3 saisons   Fantastique, drame ».
struct MetaLine: View {
    let item: MediaItem
    let details: Details?
    var showCertification = false
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 28) {
            if let rating = item.rating {
                HStack(spacing: 6) {
                    Image(systemName: "star.fill").font(.system(size: 22))
                    Text(verbatim: Format.rating(rating, locale: locale))
                }
                .foregroundStyle(Theme.text)
            }
            if let year = item.year { Text(verbatim: year) }
            if let details {
                if item.type == .tv, !details.startedSeasons.isEmpty {
                    Text("^[\(details.startedSeasons.count) saison](inflect: true)")
                } else if item.type == .movie, let runtime = details.runtime, runtime > 0 {
                    Text(verbatim: Format.duration(minutes: runtime))
                }
                if showCertification, let cert = details.certification {
                    // « U » ou « TP » ne parlent à personne : on écrit « Tous publics ».
                    if AgeRules.certificationAge(cert) == 0 {
                        Text("Tous publics")
                    } else {
                        Text(verbatim: cert.hasSuffix("+") || Int(cert) == nil ? cert : "\(cert)+")
                    }
                }
                if !details.genres.isEmpty {
                    Text(verbatim: Self.genres(details.genres))
                }
            }
        }
        .font(Theme.body(27, weight: .medium))
        .foregroundStyle(Theme.textMuted)
        .lineLimit(1)
    }

    /// Deux genres au plus, « Drame, Policier », comme sur le site.
    static func genres(_ names: [String]) -> String {
        names.prefix(2).joined(separator: ", ")
    }
}

struct Badge: View {
    let text: LocalizedStringKey
    var size: CGFloat = 26

    var body: some View {
        Text(text)
            .font(Theme.body(size, weight: .bold))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, size * 0.6)
            .padding(.vertical, size * 0.23)
            .background(RoundedRectangle(cornerRadius: size * 0.4).fill(Theme.chip))
    }
}

/// Message plein écran avec une action (clé absente, réseau coupé, liste vide).
struct MessageView: View {
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    /// Sans bouton, le focus reste sur le menu de gauche, qui s'élargit sur le message : en donner un sur une page avec menu.
    var action: LocalizedStringKey?
    var perform: () -> Void = {}
    @Environment(\.rootFocus) private var rootFocus

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text(title)
                .font(Theme.display(64, extraBold: true))
                .foregroundStyle(Theme.text)
            Text(message)
                .font(Theme.body(27))
                .lineSpacing(8)
                .foregroundStyle(Color(hex: 0xD2D2CE))
            if let action {
                Button(action: perform) { Text(action) }
                    .buttonStyle(PillButtonStyle())
                    .prefersRootFocus(true, in: rootFocus)
                    .padding(.top, 16)
            }
        }
        .frame(maxWidth: 1040, alignment: .leading)
        // La page laisse déjà sa place au menu de gauche.
        .padding(.leading, Theme.Layout.message.x - Theme.Layout.railWidth)
        .padding(.top, Theme.Layout.message.y)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Bas, depuis les genres rangés au-dessus, atteint le bouton.
        .focusSection()
    }
}

extension LocalizedStringKey {
    /// Titre bloqué par la limite d'âge : même phrase sur la fiche et dans le lecteur, et que sur le site.
    static func blocked(age: Int?, limit: Int) -> LocalizedStringKey {
        if let age {
            "Ce contenu est classé \(age)+ et n'est pas disponible pour le profil actuel (\(limit)+)."
        } else {
            "Ce contenu n'a pas de classification d'âge et n'est pas disponible pour le profil actuel (\(limit)+)."
        }
    }
}
