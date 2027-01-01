import SwiftUI

struct ExploreDestination: View {
    let page: ExplorePage

    var body: some View {
        switch page {
        case .topTen: TopTenScreen()
        case .sagas: SagasScreen()
        case .calendar: CalendarScreen()
        case .surprise: SurpriseScreen()
        case .discover(let filter): DiscoverScreen(filter: filter)
        case .saga(let saga): SagaScreen(saga: saga)
        case .cineGraph(let center): if let center { CineMapScreen(center: center) } else { CineStartScreen() }
        case .sharedLists: SharedListsScreen()
        case .sharedList(let list): SharedListScreen(list: list)
        case .year: YearScreen()
        case .requests: RequestsScreen()
        case .request(let request): RequestScreen(request: request)
        }
    }
}

/// « Explorer » : tout ce qui n'est pas une rangée de l'accueil.
struct ExploreScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var providers: [StreamingProvider] = []

    private static let pages: [(page: ExplorePage, title: LocalizedStringKey, icon: String)] = [
        (.topTen, "Top 10 de Movix", "trophy"),
        (.calendar, "Calendrier", "calendar"),
        (.surprise, "Au hasard", "dice"),
        (.sagas, "Sagas", "square.stack.3d.up"),
        (.cineGraph(nil), "CinéGraph", "point.3.connected.trianglepath.dotted"),
        (.sharedLists, "Listes partagées", "person.2"),
        (.requests, "Demandes", "text.badge.plus"),
        (.year, "Mon année", "chart.bar"),
    ]

    var body: some View {
        Page(title: "Explorer") {
            TileGrid {
                Tile(title: "Films", icon: "film") { router.push(.browse(.movies)) }
                Tile(title: "Séries", icon: "tv") { router.push(.browse(.series)) }
                Tile(title: "Animés", icon: "sparkles.tv") { router.push(.browse(.anime)) }
                Tile(title: "Filtrer", icon: "slider.horizontal.3") { router.push(.explore(.discover(DiscoverFilter()))) }
                if model.accounts.ageLimit == 0 {
                    Tile(title: "TV en direct", icon: "tv.and.mediabox") { router.push(.live) }
                    Tile(title: "WatchParty", icon: "person.2.wave.2") { router.push(.parties) }
                }
                ForEach(Array(Self.pages.enumerated()), id: \.offset) { _, entry in
                    if entry.page.isOpen(ageLimit: model.accounts.ageLimit) {
                        Tile(title: entry.title, icon: entry.icon) { router.push(.explore(entry.page)) }
                    }
                }
            }
            .padding(.horizontal, Ink.side)
            if !providers.isEmpty {
                Strip(title: Text("Plateformes"), icon: "play.tv") { ForEach(providers) { ProviderButton(provider: $0) } }
            }
            genres("Genres de films", .movie)
            genres("Genres de séries", .tv)
            row("Origines") {
                ForEach(DiscoverOrigin.allCases, id: \.self) { origin in
                    Chip(label: Text(origin.label)) { open(DiscoverFilter(type: .tv, origin: origin)) }
                }
            }
        }
        // Sans réseau, les pages du haut restent ouvertes.
        .task(id: model.catalogRevision) { providers = (try? await model.api.providers()) ?? [] }
    }

    private func open(_ filter: DiscoverFilter) { router.push(.explore(.discover(filter))) }

    private func genres(_ title: LocalizedStringKey, _ type: MediaType) -> some View {
        row(title) {
            ForEach(GenreNames.sorted(type)) { genre in
                Chip(label: Text(verbatim: genre.name)) { open(DiscoverFilter(type: type, genres: [genre.id])) }
            }
        }
    }

    private func row<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            BlockTitle(title).padding(.horizontal, Ink.side)
            ChipRow { content() }
        }
    }
}

/// Logo d'une plateforme : ouvre ses titres.
struct ProviderButton: View {
    let provider: StreamingProvider
    @Environment(Router.self) private var router

    var body: some View {
        Button { router.push(.explore(.discover(DiscoverFilter(provider: provider.id)))) } label: {
            RemoteImage(url: TmdbImage.profile(provider.logoPath), maxPixel: 185, placeholder: Ink.card)
                .frame(width: 76, height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(Text(verbatim: provider.name))
    }
}

/// Grille de titres choisis par filtres ; chaque filtre est un menu.
struct DiscoverScreen: View {
    @State var filter: DiscoverFilter
    @Environment(AppModel.self) private var model
    @State private var providers: [StreamingProvider] = []
    @State private var providersType: MediaType?
    @State private var choosing = false

    private var genres: [Genre] { GenreNames.sorted(filter.type) }

    private var title: Text {
        if let provider = providers.first(where: { $0.id == filter.provider }) { return Text(verbatim: provider.name) }
        if let genre = genres.first(where: { filter.genres.contains($0.id) }) { return Text(verbatim: genre.name) }
        return filter.type == .movie ? Text("Films") : Text("Séries")
    }

    private var chosen: [(label: Text, clear: (inout DiscoverFilter) -> Void)] {
        var all: [(label: Text, clear: (inout DiscoverFilter) -> Void)] = genres.filter { filter.genres.contains($0.id) }
            .map { genre in (Text(verbatim: genre.name), { $0.genres.remove(genre.id) }) }
        if filter.sort != .popular { all.append((Text(filter.sort.label), { $0.sort = .popular })) }
        if let years = filter.years { all.append((Self.years(years), { $0.years = nil })) }
        if filter.minRating > 0 { all.append((Text(verbatim: "★ \(filter.minRating)+"), { $0.minRating = 0 })) }
        if let provider = providers.first(where: { $0.id == filter.provider }) { all.append((Text(verbatim: provider.name), { $0.provider = nil })) }
        if let origin = filter.origin { all.append((Text(origin.label), { $0.origin = nil })) }
        return all
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Type", selection: Binding(get: { filter.type }, set: { filter = filter.with(type: $0) })) {
                    Text("Films").tag(MediaType.movie)
                    Text("Séries").tag(MediaType.tv)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, Ink.side)
                ChipRow {
                    Chip(label: Text("Filtres"), icon: "slider.horizontal.3", selected: false) { choosing = true }
                    ForEach(Array(chosen.enumerated()), id: \.offset) { _, one in
                        Chip(label: one.label, icon: "xmark", selected: true) { one.clear(&filter) }
                    }
                }
                PagedPosters(spec: filter.spec)
            }
            .padding(.top, 8)
            .padding(.bottom, Ink.tabBar + 24)
        }
        .background(Ink.background)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $choosing) {
            FilterSheet(filter: $filter, providers: providers)
                .presentationDetents([.medium, .large])
                .environment(\.locale, model.language.locale)
                .preferredColorScheme(.dark)
        }
        .task(id: "\(model.catalogRevision)|\(filter.type)") {
            let type = filter.type
            // Jamais la liste de l'autre type, même si celle-ci ne vient pas.
            if providersType != type { providers = [] }
            guard let found = try? await model.api.providers(type), !Task.isCancelled else { return }
            (providers, providersType) = (found, type)
        }
    }

    static func years(_ range: ClosedRange<Int>) -> Text {
        range.count == 1 ? Text(verbatim: String(range.lowerBound)) : Text("Années \(String(range.lowerBound))")
    }
}

/// Tous les filtres, appliqués dès qu'on les touche.
private struct FilterSheet: View {
    @Binding var filter: DiscoverFilter
    let providers: [StreamingProvider]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                SwiftUI.Section("Genres") {
                    ChipRow {
                        ForEach(GenreNames.sorted(filter.type)) { genre in
                            Chip(label: Text(verbatim: genre.name), selected: filter.genres.contains(genre.id)) { filter.genres.formSymmetricDifference([genre.id]) }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                }
                Picker("Tri", selection: $filter.sort) { ForEach(DiscoverSort.allCases, id: \.self) { Text($0.label).tag($0) } }
                Picker("Année", selection: $filter.years) {
                    Text("Toutes").tag(ClosedRange<Int>?.none)
                    ForEach(DiscoverFilter.yearChoices, id: \.self) { DiscoverScreen.years($0).tag(Optional($0)) }
                }
                Picker("Note", selection: $filter.minRating) {
                    Text("Toutes").tag(0)
                    ForEach([5, 6, 7, 8], id: \.self) { Text(verbatim: "★ \($0)+").tag($0) }
                }
                Picker("Plateforme", selection: $filter.provider) {
                    Text("Toutes").tag(Int?.none)
                    ForEach(providers) { Text(verbatim: $0.name).tag(Optional($0.id)) }
                }
                Picker("Origine", selection: $filter.origin) {
                    Text("Toutes").tag(DiscoverOrigin?.none)
                    ForEach(DiscoverOrigin.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
                }
            }
            .navigationTitle(Text("Filtres"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Tout effacer") { filter = DiscoverFilter(type: filter.type) } }
                ToolbarItem(placement: .confirmationAction) { Button("Terminé") { dismiss() } }
            }
        }
    }
}
