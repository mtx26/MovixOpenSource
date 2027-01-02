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

/// « Explorer » : toutes les pages, par groupes.
struct ExploreScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    var body: some View {
        let free = model.accounts.ageLimit == 0
        Page(title: "Explorer", root: true) {
            group("Catalogue") {
                Tile(title: "Films", icon: "film") { router.push(.browse(.movies)) }
                Tile(title: "Séries", icon: "tv") { router.push(.browse(.series)) }
                Tile(title: "Animés", icon: "sparkles") { router.push(.browse(.anime)) }
                page(.sagas, "Sagas", "square.stack.3d.up")
            }
            group("Découvrir") {
                page(.topTen, "Top 10", "trophy")
                tool(.uhd, "4K", "arrow.up.left.and.arrow.down.right")
                tool(.suggestions, "Suggestions", "lightbulb")
                page(.surprise, "Roulette", "dice")
                page(.cineGraph(nil), "CinéGraph", "point.3.connected.trianglepath.dotted")
                page(.year, "Wrapped", "gift")
            }
            if free {
                group("Communauté") {
                    Tile(title: "WatchParty", icon: "person.2") { router.push(.parties) }
                    page(.sharedLists, "Listes partagées", "list.and.film")
                    page(.requests, "Greenlight", "hand.thumbsup")
                }
            }
            group("En direct et à venir") {
                if free { Tile(title: "TV en direct", icon: "antenna.radiowaves.left.and.right") { router.push(.live) } }
                page(.calendar, "Calendrier", "calendar")
            }
            group("Outils et aide") {
                // Réservé au VIP, caché aux autres comme sur le site.
                if model.vip.activeKey != nil { tool(.debrid, "Débrideur", "arrow.down.to.line") }
                Tile(title: "Paramètres", icon: "gearshape") { router.push(.settings(nil)) }
                tool(.help, "Tutos", "info.circle")
                tool(.addresses, "Adresses officielles", "link")
            }
        }
    }

    private func group<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            BlockTitle(title)
            TileGrid { content() }
        }
        .padding(.horizontal, Ink.side)
    }

    private func tool(_ page: ToolPage, _ title: LocalizedStringKey, _ icon: String) -> some View {
        Tile(title: title, icon: icon) { router.push(.tool(page)) }
    }

    @ViewBuilder
    private func page(_ page: ExplorePage, _ title: LocalizedStringKey, _ icon: String) -> some View {
        if page.isOpen(ageLimit: model.accounts.ageLimit) { Tile(title: title, icon: icon) { router.push(.explore(page)) } }
    }
}

/// Grille de titres choisis par filtres ; chaque filtre est un menu.
struct DiscoverScreen: View {
    @State var filter: DiscoverFilter
    @Environment(AppModel.self) private var model
    @State private var providers: [StreamingProvider] = []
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
        for provider in providers where filter.providers.contains(provider.id) { all.append((Text(verbatim: provider.name), { $0.providers.remove(provider.id) })) }
        if let origin = filter.origin { all.append((Text(origin.label), { $0.origin = nil })) }
        if let language = filter.language { all.append((Text(verbatim: FilterNames.language(language)), { $0.language = nil })) }
        if let country = filter.country { all.append((Text(verbatim: FilterNames.country(country)), { $0.country = nil })) }
        if let person = filter.person { all.append((Text(verbatim: person.name), { $0.person = nil })) }
        for keyword in filter.keywords { all.append((Text(verbatim: keyword.name), { $0.keywords.removeAll { $0.id == keyword.id } })) }
        if let offer = filter.offer { all.append((FilterNames.offer(offer), { $0.offer = nil })) }
        if let votes = filter.votes { all.append((Text("\(votes) votes et plus"), { $0.votes = nil })) }
        if let runtime = filter.runtime { all.append((FilterNames.runtime(runtime), { $0.runtime = nil })) }
        if filter.showsUpcoming { all.append((Text("Titres à venir"), { $0.showsUpcoming = false })) }
        if filter.showsEmpty { all.append((Text("Titres sans résumé"), { $0.showsEmpty = false })) }
        if filter.showsFewVotes { all.append((Text("Peu de votes"), { $0.showsFewVotes = false })) }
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
            .padding(.bottom, 24)
        }
        .background(Ink.background)
        .navigationTitle(title)
        .toolbarTitleDisplayMode(.large)
        .filterSheet($choosing, $filter, $providers)
    }

    static func years(_ range: ClosedRange<Int>) -> Text {
        range.count == 1 ? Text(verbatim: String(range.lowerBound)) : Text("Années \(String(range.lowerBound))")
    }
}

/// Noms des choix des filtres, dans la langue de l'appli.
enum FilterNames {
    static let languages = ["fr", "en", "ja", "ko", "es", "it", "de", "zh", "hi", "pt", "tr", "ru", "ar", "sv", "da", "no", "nl", "pl", "th"]
    static let countries = ["FR", "US", "GB", "JP", "KR", "ES", "IT", "DE", "BE", "CA", "CN", "HK", "IN", "TR", "TH", "BR", "MX", "AU", "SE", "DK", "NO"]
    static let runtimes = [1...60, 61...90, 91...120, 121...180, 181...600]

    static func language(_ code: String) -> String { (L10n.locale.localizedString(forLanguageCode: code) ?? code).capitalizedFirst }
    static func country(_ code: String) -> String { L10n.locale.localizedString(forRegionCode: code) ?? code }

    static func offer(_ id: String) -> Text {
        switch id {
        case "flatrate": Text("Abonnement")
        case "free": Text("Gratuit")
        case "ads": Text("Avec publicité")
        case "rent": Text("Location")
        default: Text("Achat")
        }
    }

    static func runtime(_ range: ClosedRange<Int>) -> Text {
        if range.lowerBound <= 1 { return Text("Jusqu'à \(Format.duration(minutes: range.upperBound))") }
        if range.upperBound >= 600 { return Text("Plus de \(Format.duration(minutes: range.lowerBound - 1))") }
        return Text(verbatim: "\(Format.duration(minutes: range.lowerBound - 1)) – \(Format.duration(minutes: range.upperBound))")
    }
}

extension View {
    /// La feuille « Filtres », et les plateformes du type choisi.
    func filterSheet(_ shown: Binding<Bool>, _ filter: Binding<DiscoverFilter>, _ providers: Binding<[StreamingProvider]>, done: LocalizedStringKey? = nil) -> some View {
        modifier(FilterSheetPresenter(shown: shown, filter: filter, providers: providers, done: done))
    }
}

private struct FilterSheetPresenter: ViewModifier {
    @Binding var shown: Bool
    @Binding var filter: DiscoverFilter
    @Binding var providers: [StreamingProvider]
    let done: LocalizedStringKey?
    @Environment(AppModel.self) private var model
    @State private var providersType: MediaType?

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $shown) {
                FilterSheet(filter: $filter, providers: providers, done: done)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                    .environment(model)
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
}

extension DiscoverFilter {
    /// Filtres posés.
    var count: Int {
        let single: [Bool] = [sort != .popular, years != nil, minRating > 0, showsUpcoming, showsEmpty, showsFewVotes, origin != nil, language != nil, country != nil, person != nil, votes != nil, runtime != nil, offer != nil]
        return genres.count + keywords.count + providers.count + single.count { $0 }
    }
}

/// Tous les filtres, une ligne chacun ; toucher une ligne ouvre ses choix dessous, une seule à la fois.
private struct FilterSheet: View {
    @Binding var filter: DiscoverFilter
    let providers: [StreamingProvider]
    /// Bouton du bas ; par défaut, le nombre de titres trouvés.
    let done: LocalizedStringKey?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var opened: Row?
    @State private var total: Int?

    private enum Row: CaseIterable { case genre, origin, rating, sort, year, language, country, provider, person, keyword, more }

    private var rows: [Row] { Row.allCases.filter { $0 != .person || filter.type == .movie } }

    var body: some View {
        NavigationStack {
            List {
                ForEach(rows, id: \.self) { row in
                    if row == .person || row == .keyword {
                        NavigationLink { search(row) } label: {
                            LabeledContent { value(row).font(.subheadline).foregroundStyle(Ink.soft).lineLimit(1) } label: { title(row) }
                        }
                    } else {
                        line(row).listRowSeparator(opened == row ? .hidden : .automatic, edges: .bottom)
                    }
                    if opened == row {
                        choices(row).listRowInsets(EdgeInsets(top: 2, leading: 4, bottom: 12, trailing: 0))
                    }
                }
                .listRowBackground(Color(hex: 0x2C2C2E))
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Filtres")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel(Text("Fermer"))
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 10) {
                    Button { withAnimation { filter = DiscoverFilter(type: filter.type, anime: filter.anime) } } label: { Text("Effacer (\(filter.count))") }
                        .buttonStyle(WideButtonStyle(primary: false)).disabled(filter.count == 0)
                    Button { dismiss() } label: { seeLabel }.buttonStyle(WideButtonStyle())
                }
                .padding(16)
                .background(Ink.card)
            }
        }
        .foregroundStyle(.white)
        .presentationBackground(Ink.card)
        .sensoryFeedback(.selection, trigger: filter)
        .task(id: filter) { await countTitles() }
    }

    /// Le total de TMDB ne tient pas compte d'une restriction d'âge.
    private var seeLabel: Text {
        if let done { return Text(done) }
        guard let total, model.accounts.ageLimit == 0 else { return filter.type == .movie ? Text("Voir les films") : Text("Voir les séries") }
        return filter.type == .movie ? Text("Voir \(total) films") : Text("Voir \(total) séries")
    }

    private func line(_ row: Row) -> some View {
        Button { withAnimation(.easeOut(duration: 0.2)) { opened = opened == row ? nil : row } } label: {
            HStack(spacing: 10) {
                title(row).font(.body)
                Spacer(minLength: 12)
                value(row).font(.subheadline).foregroundStyle(Ink.soft).lineLimit(1)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Ink.muted)
                    .rotationEffect(.degrees(opened == row ? 90 : 0))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(opened == row ? Text("Ouvert") : Text(verbatim: ""))
    }

    private func title(_ row: Row) -> Text {
        switch row {
        case .genre: Text("Genre")
        case .origin: Text("Origine")
        case .rating: Text("Note minimum")
        case .sort: Text("Trier par")
        case .year: Text("Année")
        case .language: Text("Langue")
        case .country: Text("Pays")
        case .provider: Text("Plateforme")
        case .person: Text("Acteur, réalisateur")
        case .keyword: Text("Mots-clés")
        case .more: Text("Plus d'options")
        }
    }

    private func value(_ row: Row) -> Text {
        switch row {
        case .genre:
            let names = GenreNames.sorted(filter.type).filter { filter.genres.contains($0.id) }.map(\.name)
            return names.isEmpty ? Text("Tous") : Text(verbatim: names.joined(separator: ", "))
        case .origin: return filter.origin.map { Text($0.label) } ?? Text("Toutes")
        case .rating: return filter.minRating > 0 ? Text("\(filter.minRating) et plus") : Text("Toutes")
        case .sort: return Text(filter.sort.label)
        case .year: return filter.years.map(DiscoverScreen.years) ?? Text("Toutes")
        case .language: return filter.language.map { Text(verbatim: FilterNames.language($0)) } ?? Text("Toutes")
        case .country: return filter.country.map { Text(verbatim: FilterNames.country($0)) } ?? Text("Tous")
        case .provider:
            let names = providers.filter { filter.providers.contains($0.id) }.map(\.name)
            return names.isEmpty ? Text("Toutes") : Text(verbatim: names.joined(separator: ", "))
        case .person: return filter.person.map { Text(verbatim: $0.name) } ?? Text("Aucun")
        case .keyword: return filter.keywords.isEmpty ? Text("Aucun") : Text(verbatim: filter.keywords.map(\.name).joined(separator: ", "))
        case .more:
            let chosen = [filter.votes != nil, filter.runtime != nil, filter.offer != nil, filter.showsUpcoming, filter.showsEmpty, filter.showsFewVotes].count { $0 }
            return chosen == 0 ? Text(verbatim: "") : Text(verbatim: "\(chosen)")
        }
    }

    @ViewBuilder
    private func choices(_ row: Row) -> some View {
        switch row {
        case .genre:
            chips(GenreNames.sorted(filter.type).map(\.id), { Text(verbatim: GenreNames.name($0)) }, on: { filter.genres.contains($0) }) { filter.genres.formSymmetricDifference([$0]) }
        case .origin: pick(\.origin, [nil] + DiscoverOrigin.allCases.map(Optional.some)) { $0.map { Text($0.label) } ?? Text("Toutes") }
        case .rating: pick(\.minRating, [0, 5, 6, 7, 8]) { $0 == 0 ? Text("Toutes") : Text("\($0) et plus") }
        case .sort: pick(\.sort, DiscoverSort.site(filter.type)) { Text($0.label) }
        case .year:
            VStack(alignment: .leading, spacing: 10) {
                pick(\.years, [nil] + DiscoverFilter.yearChoices.map(Optional.some)) { $0.map(DiscoverScreen.years) ?? Text("Toutes") }
                Picker("Année précise", selection: exactYear) {
                    Text("Aucune").tag(Int?.none)
                    ForEach(DiscoverFilter.everyYear.reversed(), id: \.self) { Text(verbatim: String($0)).tag(Int?.some($0)) }
                }
                .font(.body).tint(Ink.soft).padding(.horizontal, 16)
            }
        case .language: pick(\.language, [nil] + FilterNames.languages.map(Optional.some)) { $0.map { Text(verbatim: FilterNames.language($0)) } ?? Text("Toutes") }
        case .country: pick(\.country, [nil] + FilterNames.countries.map(Optional.some)) { $0.map { Text(verbatim: FilterNames.country($0)) } ?? Text("Tous") }
        case .provider:
            chips([nil] + providers.map(Optional.some), { one in one.map { Text(verbatim: $0.name) } ?? Text("Toutes") },
                  on: { one in one.map { filter.providers.contains($0.id) } ?? filter.providers.isEmpty }) { one in
                if let one { filter.providers.formSymmetricDifference([one.id]) } else { filter.providers = [] }
            }
        case .person, .keyword: EmptyView()
        case .more:
            VStack(alignment: .leading, spacing: 10) {
                Text("Nombre minimum de votes").font(.subheadline.weight(.semibold)).padding(.horizontal, 16)
                pick(\.votes, [nil, 5, 50, 100, 500, 1000]) { $0.map { Text(verbatim: "\($0)") } ?? Text("Sans minimum") }
                Text("Durée").font(.subheadline.weight(.semibold)).padding(.horizontal, 16)
                pick(\.runtime, [nil] + FilterNames.runtimes.map(Optional.some)) { $0.map(FilterNames.runtime) ?? Text("Toutes") }
                Text("Type d'offre").font(.subheadline.weight(.semibold)).padding(.horizontal, 16)
                pick(\.offer, [nil] + DiscoverFilter.offers.map(Optional.some)) { $0.map(FilterNames.offer) ?? Text("Toutes les offres") }
                Group {
                    Toggle("Masquer les titres non sortis", isOn: hides(\.showsUpcoming))
                    Toggle("Masquer les titres sans résumé", isOn: hides(\.showsEmpty))
                    Toggle("Ignorer les notes avec peu de votes", isOn: hides(\.showsFewVotes))
                }
                .font(.body).tint(Theme.accent).padding(.horizontal, 16)
            }
        }
    }

    private var exactYear: Binding<Int?> {
        Binding(get: { filter.years.flatMap { $0.count == 1 ? $0.lowerBound : nil } }, set: { filter.years = $0.map { $0...$0 } })
    }

    private func hides(_ shows: WritableKeyPath<DiscoverFilter, Bool>) -> Binding<Bool> {
        Binding(get: { !filter[keyPath: shows] }, set: { filter[keyPath: shows] = !$0 })
    }

    private func pick<Value: Hashable>(_ path: WritableKeyPath<DiscoverFilter, Value>, _ values: [Value], label: @escaping (Value) -> Text) -> some View {
        chips(values, label, on: { filter[keyPath: path] == $0 }) { filter[keyPath: path] = $0 }
    }

    private func chips<Value: Hashable>(_ values: [Value], _ label: @escaping (Value) -> Text, on: @escaping (Value) -> Bool,
                                        action: @escaping (Value) -> Void) -> some View {
        ChipRow { ForEach(values, id: \.self) { value in Chip(label: label(value), selected: on(value)) { action(value) } } }
    }

    /// Une personne à la fois, plusieurs mots-clés.
    @ViewBuilder
    private func search(_ row: Row) -> some View {
        let catalog = model.catalog
        if row == .person {
            NameSearch(title: "Acteur, réalisateur", prompt: "Nom de la personne", single: true,
                       chosen: Binding(get: { filter.person.map { [$0] } ?? [] }, set: { filter.person = $0.last })) {
                try await catalog.searchPeople($0).map { .init(id: $0.id, name: $0.name ?? "") }
            }
        } else {
            NameSearch(title: "Mots-clés", prompt: "Chercher un mot-clé", chosen: $filter.keywords) {
                try await catalog.searchKeywords($0).map { .init(id: $0.id, name: $0.name) }
            }
        }
    }

    private func countTitles() async {
        total = nil
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let spec = filter.spec
        let found = try? await model.api.list(path: spec.path, params: spec.resolvedParams()).totalResults
        if !Task.isCancelled { total = found }
    }
}

/// Recherche d'une personne ou d'un mot-clé de TMDB pour les filtres ; les choix restent en haut, cochés.
private struct NameSearch: View {
    let title: LocalizedStringKey
    let prompt: LocalizedStringKey
    var single = false
    @Binding var chosen: [DiscoverFilter.Person]
    let find: (String) async throws -> [DiscoverFilter.Person]
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var found: [DiscoverFilter.Person]?

    var body: some View {
        List {
            ForEach(chosen + (found ?? []).filter { !chosen.contains($0) }, id: \.id) { one in
                let on = chosen.contains(one)
                Button { toggle(one, on) } label: {
                    LabeledContent { if on { Image(systemName: "checkmark").foregroundStyle(Theme.accent) } } label: { Text(verbatim: one.name) }
                        .contentShape(.rect)
                }
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            .listRowBackground(Color(hex: 0x2C2C2E))
            if found?.isEmpty == true { Text("Aucun résultat.").foregroundStyle(Ink.muted).listRowBackground(Color.clear) }
        }
        .foregroundStyle(.white)
        .scrollContentBackground(.hidden)
        .background(Ink.card)
        .navigationTitle(Text(title))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text(prompt))
        .autocorrectionDisabled()
        .task(id: query) {
            let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.count >= 2 else { return found = nil }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let names = (try? await find(text)) ?? []
            if !Task.isCancelled { found = Array(names.prefix(20)) }
        }
    }

    private func toggle(_ one: DiscoverFilter.Person, _ on: Bool) {
        if on { return chosen.removeAll { $0.id == one.id } }
        chosen = single ? [one] : chosen + [one]
        if single { dismiss() }
    }
}
