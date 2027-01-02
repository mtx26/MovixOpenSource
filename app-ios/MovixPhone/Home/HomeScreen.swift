import SwiftUI

/// Accueil : titres à la une, « Reprendre », puis les rangées choisies par la personne.
struct HomeScreen: View {
    var body: some View {
        RowsScreen(page: .home).toolbar(.hidden, for: .navigationBar)
    }
}

/// Films, Séries et Animés : les mêmes rangées que la page du site, et un genre à la fois.
struct BrowseScreen: View {
    let page: BrowsePage
    @Environment(Router.self) private var router
    @State private var genre: Int?

    private var title: LocalizedStringKey {
        switch page {
        case .movies: "Films"
        case .series: "Séries"
        case .anime: "Animés"
        case .home: "Accueil"
        }
    }

    var body: some View {
        RowsScreen(page: page, genre: $genre)
            .navigationTitle(Text(title))
            .toolbarTitleDisplayMode(.large)
            .toolbar {
                Button {
                    var filter = DiscoverFilter(type: page == .movies ? .movie : .tv)
                    filter.anime = page == .anime
                    router.push(.explore(.discover(filter)))
                } label: { Label("Filtres", systemImage: "slider.horizontal.3") }
            }
    }
}

/// Rangées d'une page du registre commun.
struct RowsScreen: View {
    let page: BrowsePage
    @Binding var genre: Int?

    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @AppStorage(PhoneSettings.hideHero) private var hideHero = false
    @AppStorage(WrappedCard.closedKey) private var closedWrapped = 0
    @State private var state: LoadState = .loading
    @State private var loaded: LoadKey?
    /// « Reprendre » filtré pour un profil limité.
    @State private var allowedContinue: [ContinueEntry] = []
    @State private var allowedRevision: Int?

    init(page: BrowsePage, genre: Binding<Int?> = .constant(nil)) {
        self.page = page
        _genre = genre
    }

    private enum LoadState { case loading, loaded([CatalogRow]), missingKey, failed, ageUnknown, empty }

    private struct LoadKey: Equatable {
        var revision: Int
        var rows: HomeRows?
        var profile: String?
    }

    private struct ContinueKey: Equatable {
        var entries: [ContinueEntry]
        var revision: Int
    }

    /// Profil dont l'accueil montre les recommandations.
    private var tasteProfile: String? {
        page == .home && Recommendations.enabled(model.store.values) ? model.accounts.account?.profileId : nil
    }

    /// Année annoncée par la carte du Wrapped.
    private var wrappedYear: Int? {
        guard model.accounts.account != nil, model.accounts.ageLimit == 0, model.store[Library.dataCollectionKey] != "false" else { return nil }
        #if DEBUG
        return WrappedCard.year(DebugFakeAccount.today, closed: closedWrapped)
        #else
        return WrappedCard.year(.now, closed: closedWrapped)
        #endif
    }

    private var key: LoadKey {
        LoadKey(revision: model.catalogRevision, rows: page == .home ? model.homeRows : nil, profile: tasteProfile)
    }

    /// Autre profil ou autre langue : rien de l'ancien chargement ne se montre en attendant.
    private var shown: LoadState {
        loaded?.revision == key.revision && loaded?.profile == key.profile ? state : .loading
    }

    private var continueEntries: [ContinueEntry] {
        guard page == .home else { return [] }
        if model.accounts.ageLimit == 0 { return model.continueWatching }
        return allowedRevision == model.catalogRevision ? allowedContinue : []
    }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 34) {
                    if page == .home { header.id("top") } else { genres.id("top") }
                    if let genre { PagedPosters(spec: GenrePages.spec(page, genre: genre)) } else { content }
                }
                .padding(.bottom, 24)
            }
            .refreshable {
                model.sync.onForeground()
                await load()
            }
            .onChange(of: router.scrollsToTop) { withAnimation { scroll.scrollTo("top", anchor: .top) } }
        }
        .background(Ink.background)
        .task(id: key) { await load() }
        .task(id: model.unverifiedNext.map(\.key)) { if page == .home { await model.verifyNext() } }
        .task(id: ContinueKey(entries: model.continueWatching, revision: model.catalogRevision)) {
            guard page == .home, model.accounts.ageLimit != 0 else { return }
            let revision = model.catalogRevision
            let allowed = await model.catalog.allowedOnly(model.continueWatching) { TitleRef(type: $0.type, id: $0.id) }
            guard !Task.isCancelled else { return }
            (allowedContinue, allowedRevision) = (allowed, revision)
        }
    }

    private var header: some View {
        HStack {
            Image("MovixWordmark").resizable().scaledToFit().frame(height: 26).accessibilityLabel(Text(verbatim: "Movix"))
            Spacer()
            NoticesButton()
            if let account = model.accounts.account {
                Button { router.overlay = .profiles } label: {
                    ProfileAvatar(profile: LinkedProfile(id: account.profileId, name: account.profileName, avatar: account.avatar),
                                  siteHost: model.accounts.siteHost, size: 36)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("Changer de profil"))
            } else {
                RoundButton(title: "Se connecter", icon: "person.crop.circle.badge.plus") { router.overlay = .link }
            }
        }
        .padding(.horizontal, Ink.side)
        .padding(.top, 6)
        .padding(.bottom, -18)
    }

    private var genres: some View {
        ChipRow {
            Chip(label: Text("Tout"), selected: genre == nil) { genre = nil }
            ForEach(GenrePages.genres(page), id: \.self) { id in
                Chip(label: Text(verbatim: GenreNames.name(id)), selected: genre == id) { genre = genre == id ? nil : id }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch shown {
        case .loading:
            VStack(spacing: 34) {
                WaitingBlock(corner: 16).frame(height: 440)
                WaitingBlock(corner: 16).frame(height: 215)
            }
            .padding(.horizontal, Ink.side)
            .accessibilityElement()
            .accessibilityLabel(Text("Chargement…"))
        case .missingKey:
            StateView(icon: "key", title: "Ajoute ta clé TMDB", detail: "Les affiches et les fiches viennent de TMDB. Crée une clé gratuite sur themoviedb.org, puis entre-la dans les paramètres.")
        case .failed:
            StateView(icon: "wifi.slash", title: "Impossible de charger le catalogue", detail: "Vérifie ta connexion, puis réessaie.",
                      action: "Réessayer") { Task { await load() } }
        case .ageUnknown:
            StateView(icon: "lock", title: "Restriction d'âge inconnue", detail: "Le serveur Movix ne répond pas : la restriction d'âge de ce profil ne peut pas être vérifiée, rien n'est affiché.",
                      action: "Réessayer") { Task { await load() } }
        case .empty:
            StateView(icon: "lock", title: "Rien pour ce profil ici", detail: "Les titres de cette page dépassent la restriction d'âge du profil (\(model.accounts.ageLimit ?? 0)+).")
        case .loaded(let rows):
            if page != .home || !hideHero, let first = rows.first(where: { !$0.items.isEmpty }) { HeroCarousel(items: Array(first.items.prefix(5))) }
            if page == .home, let year = wrappedYear { WrappedCard(year: year) }
            if !continueEntries.isEmpty { ContinueStrip(entries: continueEntries) }
            ForEach(rows) { row in
                CatalogStrip(row: row)
                if row.id == "tendances" { CommunityCard() }
            }
            if page != .home { CommunityCard() }
        }
    }

    // MARK: Chargement

    private func personalRows(_ specs: [RowSpec]) async -> [String: [CatalogRow]] {
        let model = model
        let found = await Catalog.within(.seconds(3)) { await model.recommendations() }
        guard let found = found ?? nil else { return [:] }
        return await model.catalog.recommended(specs, registry: model.registry, from: found)
    }

    private func providers() async -> [StreamingProvider] {
        let all = (try? await model.api.providers(limit: .max)) ?? []
        return model.registry.providers.compactMap { id in all.first { $0.id == id } }
    }

    private func load() async {
        let key = key
        if case .loaded = shown {} else { state = .loading }
        loaded = key
        let specs = page == .home
            ? model.registry.homeRows(model.homeRows, month: Calendar.current.component(.month, from: .now))
            : model.registry.rows(for: page)
        let personal = specs.filter { [.because, .genres, .also].contains($0.source) }
        async let platforms = specs.contains { $0.source == .providers } ? providers() : []
        async let recommended = personal.isEmpty ? [:] : personalRows(personal)
        do {
            let titles = specs.filter { $0.source == .tmdb || $0.source == .animeCatalogue }
            // Les premières rangées d'abord, puis toutes.
            let first = Array(titles.prefix(4))
            if first.count < titles.count, case .loading = state {
                let rows = (try? await model.catalog.load(first)) ?? []
                guard !Task.isCancelled else { return }
                if !rows.isEmpty { state = .loaded(CatalogRow.arrange(specs, rows, providers: await platforms)) }
            }
            let rows = try await model.catalog.load(titles)
            guard !Task.isCancelled else { return }
            guard !rows.isEmpty else { return state = (model.accounts.ageLimit ?? 0) > 0 ? .empty : .failed }
            let mine = await recommended
            guard !Task.isCancelled else { return }
            state = .loaded(CatalogRow.arrange(specs, rows, providers: await platforms, personal: mine))
        } catch {
            guard !Task.isCancelled else { return }
            state = switch error {
            case TmdbError.missingKey: .missingKey
            case is AgeLimitUnknown: .ageUnknown
            default: .failed
            }
        }
    }
}

/// Titres à la une : glisser pour changer, ils avancent seuls sauf « Réduire les animations ».
private struct HeroCarousel: View {
    let items: [MediaItem]
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(PhoneSettings.steadyHero) private var steady = false
    @State private var shown: String?
    @State private var paused = false
    /// Fiches des titres déjà montrés : la liste ne donne ni durée ni genres.
    @State private var facts: [String: Details] = [:]

    private var calm: Bool { reduceMotion || steady }
    private var index: Int { items.firstIndex { $0.key == shown } ?? 0 }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 12) {
                ForEach(items, id: \.key) { item in
                    card(item).containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, Ink.side, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $shown)
        .frame(height: 440)
        .overlay(alignment: .bottom) { dots.padding(.bottom, 14) }
        .task(id: index) {
            guard items.indices.contains(index) else { return }
            let item = items[index]
            guard facts[item.key] == nil, let found = try? await model.catalog.details(type: item.type, id: item.id), !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { facts[item.key] = found }
        }
        .task(id: "\(shown ?? "")|\(paused)|\(calm)") {
            guard !paused, !calm, items.count > 1, router.playing == nil else { return }
            try? await Task.sleep(for: .seconds(7))
            guard !Task.isCancelled, router.tab == .home, router.playing == nil else { return }
            withAnimation(.easeInOut(duration: 0.5)) { shown = items[(index + 1) % items.count].key }
        }
    }

    private func card(_ item: MediaItem) -> some View {
        Button { router.open(item) } label: {
            Color.clear
                .overlay { RemoteImage(url: TmdbImage.backdrop(item.backdropPath), maxPixel: 1280, placeholder: Ink.waiting) }
                .overlay { LinearGradient(colors: [.clear, .black.opacity(0.55), .black], startPoint: .top, endPoint: .bottom) }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: item.title))
        .overlay(alignment: .bottomLeading) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Tag(text: Text(item.type == .tv ? "Série" : "Film"))
                    if let year = item.year { Tag(text: Text(verbatim: year)) }
                    if let rating = item.rating, rating > 0 {
                        Tag(text: Text(verbatim: Format.rating(rating, locale: model.language.locale)), icon: "star.fill", color: Ink.star)
                    }
                    if let length = length(item) { Tag(text: length) }
                }
                if let genres = facts[item.key]?.genres.prefix(item.type == .tv ? 2 : 3), !genres.isEmpty { Tag(text: Text(verbatim: genres.joined(separator: ", "))) }
                Text(verbatim: item.title).font(.title.bold()).lineLimit(2).minimumScaleFactor(0.75)
                if !item.overview.isEmpty {
                    Text(verbatim: item.overview).font(.subheadline).foregroundStyle(Ink.soft).lineLimit(2)
                }
                HStack(spacing: 10) {
                    Button { router.launch(item, model: model) } label: { Label("Regarder", systemImage: "play.fill") }
                        .buttonStyle(WideButtonStyle())
                    Button { router.open(item) } label: { Label("Plus d'infos", systemImage: "info.circle") }
                        .buttonStyle(WideButtonStyle(primary: false))
                }
            }
            .foregroundStyle(.white)
            .padding(18)
            .padding(.bottom, 38)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.1)))
    }

    /// Durée du film, ou saisons déjà commencées.
    private func length(_ item: MediaItem) -> Text? {
        guard let found = facts[item.key] else { return nil }
        if item.type == .tv { return found.startedSeasons.isEmpty ? nil : Text("^[\(found.startedSeasons.count) saison](inflect: true)") }
        return found.runtime.flatMap { $0 > 0 ? Text(verbatim: Format.duration(minutes: $0)) : nil }
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { at, _ in
                Capsule().fill(.white.opacity(at == index ? 1 : 0.35)).frame(width: at == index ? 22 : 6, height: 6)
            }
            if !calm {
                Button { paused.toggle() } label: {
                    Image(systemName: paused ? "play.fill" : "pause.fill").font(.system(size: 11)).foregroundStyle(.white).frame(width: 36, height: 30)
                }
                .accessibilityLabel(Text(paused ? "Reprendre le défilement" : "Arrêter le défilement"))
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, calm ? 14 : 4)
        .frame(minHeight: 30)
        .background(.black.opacity(0.45), in: Capsule())
        .animation(.easeOut(duration: 0.2), value: index)
    }
}

/// « Reprendre » : toucher relance au bon endroit, appui long ouvre le menu.
private struct ContinueStrip: View {
    let entries: [ContinueEntry]

    var body: some View {
        Strip(title: Text("Reprendre"), icon: "clock.arrow.circlepath") {
            ForEach(entries) { ContinueButton(entry: $0) }
        }
    }
}

private struct ContinueButton: View {
    let entry: ContinueEntry
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    /// Affiche et titre dans la langue de l'appli : la progression n'a qu'une image large.
    @State private var found: MediaItem?

    var body: some View {
        let item = found ?? entry.placeholderItem
        Button { router.launch(entry, model: model) } label: {
            PosterCard(item: item, badge: entry.season.flatMap { s in entry.episode.map { Text("S\(s) É\($0)") } }, ratio: entry.ratio,
                       footnote: entry.progress.duration > 0
                           ? String(localized: "il reste \(Format.duration(minutes: max(1, entry.remainingSeconds / 60)))", bundle: L10n.bundle) : nil)
        }
        .buttonStyle(PressStyle())
        .continueMenu(entry, item: item)
        .overlay(alignment: .topTrailing) {
            Button { withAnimation { model.hideFromContinue(entry) } } label: {
                Image(systemName: "minus").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 26, height: 26).background(Theme.accent, in: Circle())
                    .frame(width: 44, height: 44).contentShape(.rect)
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(Text("Retirer de « Reprendre »"))
        }
        .task(id: "\(entry.mediaKey)|\(model.catalogRevision)") {
            found = (try? await model.catalog.details(type: entry.type, id: entry.id))?.item
        }
    }
}

/// Une rangée du registre : titres, classement, plateformes ou sagas.
private struct CatalogStrip: View {
    let row: CatalogRow
    @Environment(Router.self) private var router

    private var icon: String {
        switch row.spec.source {
        case .providers: "tv"
        case .sagas: "square.stack.3d.up"
        case .because, .also: "sparkles"
        case .genres: "heart"
        case .animeCatalogue: "sparkles.tv"
        case .tmdb: row.spec.layout == .rank ? "trophy" : row.spec.type == .tv ? "tv" : "film"
        }
    }

    var body: some View {
        switch row.spec.source {
        case .providers:
            Strip(title: row.spec.name, icon: icon) {
                ForEach(row.providers) { provider in
                    Button {
                        var filter = DiscoverFilter()
                        filter.provider = provider.id
                        router.push(.explore(.discover(filter)))
                    } label: {
                        RemoteImage(url: URL(string: "https://image.tmdb.org/t/p/w154\(provider.logoPath ?? "")"), maxPixel: 300, placeholder: Ink.waiting)
                            .frame(width: 84, height: 84)
                            .clipShape(RoundedRectangle(cornerRadius: Ink.corner))
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(Text(verbatim: provider.name))
                }
            }
        case .sagas:
            SagaStrip(title: row.spec.name)
        default:
            Strip(title: row.spec.name, icon: icon, more: row.spec.source == .tmdb && row.spec.limit == nil ? { router.push(.collection(row.spec)) } : nil) {
                if row.spec.layout == .rank {
                    ForEach(Array(row.items.enumerated()), id: \.element.key) { index, item in
                        HStack(alignment: .bottom, spacing: -14) {
                            Text(verbatim: "\(index + 1)")
                                .font(.system(size: 92, weight: .heavy)).kerning(-6)
                                .foregroundStyle(Color(hex: 0x3A3A3A))
                                .padding(.bottom, -14)
                                .accessibilityHidden(true)
                            PosterButton(item: item)
                        }
                    }
                } else {
                    ForEach(row.items, id: \.key) { PosterButton(item: $0) }
                }
            }
        }
    }
}

/// « Ton année sur Movix est prête », en décembre ; la croix la ferme pour l'année (`WrappedHomeBanner` du site).
struct WrappedCard: View {
    static let closedKey = "wrapped_home_banner_closed"
    private static let light = Color(red: 0.66, green: 0.87, blue: 1)
    private static let ink = Color(red: 0.04, green: 0.05, blue: 0.07)

    let year: Int
    @Environment(Router.self) private var router
    @AppStorage(closedKey) private var closed = 0

    /// Seulement en décembre, tant que la carte de l'année n'a pas été fermée.
    static func year(_ now: Date, closed: Int, calendar: Calendar = .current) -> Int? {
        let year = calendar.component(.year, from: now)
        return calendar.component(.month, from: now) == 12 && closed != year ? year : nil
    }

    var body: some View {
        Color.clear
            .aspectRatio(3 / 2, contentMode: .fit)
            .background { room }
            .overlay { LinearGradient(colors: [.clear, Self.ink.opacity(0.6), Self.ink], startPoint: .init(x: 0.5, y: 0.4), endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: "WRAPPED \(year)").font(.caption.weight(.semibold)).tracking(1.6).foregroundStyle(Self.light)
                    Text("Ton année sur Movix est prête").font(.title2.weight(.heavy)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    Button { router.push(.explore(.year)) } label: {
                        HStack(spacing: 8) { Text("Voir mon Wrapped"); Image(systemName: "arrow.right") }
                            .font(.subheadline.bold()).foregroundStyle(Self.ink).padding(.horizontal, 20).frame(minHeight: 44).background(Self.light, in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                }
                .foregroundStyle(.white).padding(18)
            }
            .overlay(alignment: .topTrailing) { RoundButton(title: "Fermer l'annonce du Wrapped", icon: "xmark") { withAnimation { closed = year } }.padding(8) }
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).stroke(Ink.line) }
            .padding(.horizontal, Ink.side)
    }

    /// La salle de ciné du Wrapped ; son écran blanc prend la couleur posée dessus.
    private var room: some View {
        GeometryReader { box in
            Image("WrappedCinema").resizable()
            VStack(spacing: 0) {
                Text(verbatim: "MOVIX WRAPPED").font(.system(size: 9, weight: .semibold)).tracking(2.7)
                Text(verbatim: String(year)).font(.system(size: 34, weight: .heavy))
            }
            .foregroundStyle(.white)
            .frame(width: box.size.width * 0.5171, height: box.size.height * 0.3246)
            .background(LinearGradient(colors: [Color(red: 0.04, green: 0.25, blue: 0.7), Color(red: 0.09, green: 0.42, blue: 1), Self.light], startPoint: .topLeading, endPoint: .bottomTrailing))
            .offset(x: box.size.width * 0.2414, y: box.size.height * 0.1849)
            .blendMode(.multiply)
        }
        .accessibilityHidden(true)
    }
}

/// Canal officiel de Movix, à la même place que sur le site.
private struct CommunityCard: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            BlockTitle("Rejoins la communauté")
            Text("Toutes les annonces officielles, le support et les discussions sont sur **Matrix**.").font(.subheadline).foregroundStyle(Ink.muted)
            Button { openURL(URL(string: "https://matrix.to/#/%23groupe-ix:matrix.org")!) } label: {
                Text("Rejoindre Matrix").font(.subheadline.weight(.semibold)).foregroundStyle(.black)
                    .padding(.horizontal, 20).frame(minHeight: 44)
                    .background(.white, in: RoundedRectangle(cornerRadius: Ink.button))
            }
            .buttonStyle(PressStyle())
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).stroke(Ink.line) }
        .padding(.horizontal, Ink.side)
    }
}

/// Sagas les plus connues ; elles se chargent à leur arrivée à l'écran.
private struct SagaStrip: View {
    let title: Text
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var sagas: [Saga] = []
    @State private var failed = false

    var body: some View {
        // En panne, la rangée disparaît comme les autres ; en attente, une place vide la tient.
        Group {
            if !failed {
                Strip(title: title, icon: "square.stack.3d.up", more: { router.push(.explore(.sagas)) }) {
                    if sagas.isEmpty { WaitingBlock().frame(width: 144, height: 216) }
                    ForEach(sagas) { SagaButton(saga: $0) }
                }
            }
        }
        .task(id: model.catalogRevision) {
            let found = try? await model.catalog.sagas(Array(Catalog.popularSagas.prefix(Catalog.homeSagas)))
            guard !Task.isCancelled else { return }
            (sagas, failed) = (found ?? [], found?.isEmpty ?? true)
        }
    }
}

struct SagaButton: View {
    let saga: Saga
    var width: CGFloat? = 144
    @Environment(Router.self) private var router

    var body: some View {
        Button { router.push(.explore(.saga(saga))) } label: {
            Color.clear
                .aspectRatio(2 / 3, contentMode: .fit)
                .overlay { RemoteImage(url: TmdbImage.poster(saga.posterPath), maxPixel: 513, placeholder: Ink.waiting) }
                .overlay { LinearGradient(colors: [.clear, .black.opacity(0.9)], startPoint: .center, endPoint: .bottom) }
                .overlay(alignment: .bottomLeading) {
                    Text(verbatim: saga.title).font(.footnote.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading).padding(10)
                }
                .foregroundStyle(.white)
                .frame(width: width)
                .clipShape(RoundedRectangle(cornerRadius: Ink.corner))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(Text(verbatim: saga.title))
    }
}

/// « Voir tout » d'une rangée.
struct CollectionScreen: View {
    let spec: RowSpec

    var body: some View {
        ScrollView { PagedPosters(spec: spec).padding(.top, 12).padding(.bottom, 24) }
            .background(Ink.background)
            .navigationTitle(spec.name)
            .navigationBarTitleDisplayMode(.inline)
    }
}
