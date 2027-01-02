import SwiftUI

/// Recherche : le champ d'Apple en haut, les recherches récentes et les genres en couleur.
struct SearchScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var query = ""
    @State private var results: [MediaItem] = []
    @State private var sagas: [Saga] = []
    @State private var people: [CastMember] = []
    /// Résultats masqués par la restriction d'âge du profil.
    @State private var hidden = 0
    @State private var kind: MediaType?
    @State private var recent: [String] = []
    @State private var status: Status = .idle
    @State private var typing = false

    private enum Status { case idle, searching, done, missingKey, failed }

    /// Historique propre au profil relié.
    private var scope: String? { PlaybackSettings.scope(model.accounts.account) }

    private var shown: [MediaItem] { kind.map { kind in results.filter { $0.type == kind } } ?? results }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                switch status {
                case .idle: idle
                case .searching where results.isEmpty: ProgressView().frame(maxWidth: .infinity).padding(60)
                case .searching, .done: found
                case .missingKey: StateView(icon: "key", title: "Ajoute ta clé TMDB dans les paramètres pour chercher.")
                case .failed:
                    StateView(icon: "wifi.slash", title: "Recherche impossible", detail: "Vérifie ta connexion, puis réessaie.",
                              action: "Réessayer") { Task { await search() } }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.immediately)
        .background(Ink.background)
        .navigationTitle(Text("Recherche"))
        .toolbarTitleDisplayMode(.inlineLarge)
        .searchable(text: $query, isPresented: $typing, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Film, série, acteur, saga"))
        .autocorrectionDisabled()
        .onSubmit(of: .search, remember)
        .toolbar {
            Button { router.push(.explore(.discover(DiscoverFilter()))) } label: { Label("Filtres", systemImage: "slider.horizontal.3") }
        }
        .task(id: "\(model.catalogRevision)|\(query)") { await search() }
        .onChange(of: model.catalogRevision) { clear() }
        .task(id: scope) { recent = SearchHistory.recent(scope: scope) }
        .onChange(of: router.scrollsToTop) { if router.tab == .search { typing = true } }
        // Un résultat ouvert : la recherche rejoint l'historique.
        .onChange(of: router.paths[.search]?.count ?? 0) { old, new in if new > old { remember() } }
    }

    @ViewBuilder
    private var idle: some View {
        if !recent.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    BlockTitle("Recherches récentes")
                    Spacer()
                    Button("Tout effacer") {
                        recent = []
                        SearchHistory.save([], scope: scope)
                    }
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .frame(minHeight: 44)
                }
                .padding(.horizontal, Ink.side)
                ChipRow {
                    ForEach(recent, id: \.self) { text in
                        Button { query = text } label: {
                            Label { Text(verbatim: text).lineLimit(1) } icon: { Image(systemName: "clock") }
                                .font(.subheadline.weight(.medium)).foregroundStyle(.white)
                                .padding(.horizontal, 16).frame(minHeight: 44)
                                .background(Ink.card, in: Capsule())
                        }
                        .buttonStyle(PressStyle())
                    }
                }
            }
        }
        VStack(alignment: .leading, spacing: 14) {
            BlockTitle("Tout parcourir")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                ForEach(DoorTile.all, id: \.self) { DoorTile(door: $0) }
            }
        }
        .padding(.horizontal, Ink.side)
    }

    @ViewBuilder
    private var found: some View {
        if results.isEmpty, sagas.isEmpty, people.isEmpty {
            StateView(icon: "magnifyingglass",
                      title: hidden > 0 ? "Aucun résultat pour « \(query) » avec la restriction d'âge de ce profil." : "Aucun résultat pour « \(query) »",
                      detail: hidden > 0 ? nil : "Vérifie l'orthographe ou essaie le titre original.")
        }
        if Set(results.map(\.type)).count > 1 {
            Picker("Type", selection: $kind) {
                Text("Tout").tag(MediaType?.none)
                Text("Films").tag(MediaType?.some(.movie))
                Text("Séries").tag(MediaType?.some(.tv))
            }
            .pickerStyle(.segmented).padding(.horizontal, Ink.side)
        }
        if kind == nil {
            if !sagas.isEmpty { Strip(title: Text("Sagas"), icon: "square.stack.3d.up") { ForEach(sagas) { SagaButton(saga: $0) } } }
            if !people.isEmpty { Strip(title: Text("Personnes"), icon: "person.2") { ForEach(people, id: \.id) { PersonButton(person: $0) } } }
        }
        PosterGrid(items: shown)
    }

    private func remember() {
        guard SearchHistory.searchable(query) != nil else { return }
        recent = SearchHistory.push(recent, query)
        SearchHistory.save(recent, scope: scope)
    }

    private func clear() { (results, sagas, people, hidden) = ([], [], [], 0) }

    private func job(_ person: TmdbPersonHit) -> String? {
        switch Found.job(department: person.department, gender: person.gender) {
        case .actress: String(localized: "Actrice", bundle: L10n.bundle)
        case .actor: String(localized: "Acteur", bundle: L10n.bundle)
        case .directing: String(localized: "Réalisation", bundle: L10n.bundle)
        case nil: nil
        }
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2 else {
            clear()
            kind = nil
            return status = .idle
        }
        // Lettre par lettre : une courte pause avant d'interroger TMDB.
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        status = .searching
        do {
            let catalog = model.catalog
            async let foundSagas = Catalog.within(Found.timeout) { try await catalog.searchSagas(text) }
            async let foundPeople = Catalog.within(Found.timeout) { try await catalog.searchPeople(text) }
            let found = try await catalog.searchResults(text)
            let (newSagas, newPeople) = await (foundSagas ?? [], foundPeople ?? [])
            guard !Task.isCancelled else { return }
            results = found.items
            hidden = found.hidden
            sagas = newSagas
            people = newPeople.map { CastMember(id: $0.id, name: $0.name ?? "", character: job($0), profilePath: $0.profilePath) }
            if let kind, !results.contains(where: { $0.type == kind }) { self.kind = nil }
            status = .done
        } catch {
            guard !Task.isCancelled else { return }
            clear()
            if case TmdbError.missingKey = error { status = .missingKey } else { status = .failed }
        }
    }
}

/// « Tout parcourir » : un genre, les séries ou les animés, avec l'affiche d'un de leurs titres.
private struct DoorTile: View {
    enum Door: Hashable { case genre(Int), series, anime }

    static let all: [Door] = [28, 12, 16, 35, 80, 18, 878].map(Door.genre) + [.series]
        + [10751, 14, 27, 9648, 10749, 53, 99, 10752, 36, 10402, 37].map(Door.genre) + [.anime]
    /// Mêmes couleurs que le site (`src/utils/genreTiles.ts`).
    private static let colors: [Int: UInt32] = [
        28: 0xB3261E, 12: 0xC2410C, 16: 0x0E7490, 35: 0xB45309, 80: 0x334155, 99: 0x4D7C0F, 18: 0x6D28D9, 10751: 0xBE185D, 14: 0x4338CA,
        36: 0x92400E, 27: 0x166534, 10402: 0xA21CAF, 9648: 0x1E3A8A, 10749: 0xBE123C, 878: 0x1D4ED8, 53: 0x7F1D1D, 10752: 0x5B6236, 37: 0x9A3412,
    ]

    let door: Door
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var poster: String?

    private var name: Text {
        switch door {
        case .genre(let id): Text(verbatim: GenreNames.name(id))
        case .series: Text("Séries")
        case .anime: Text("Animés")
        }
    }

    private var color: Color {
        if case .genre(let id) = door, let hex = Self.colors[id] { Color(hex: hex) } else { Color(hex: 0x3F3F46) }
    }

    private var filter: DiscoverFilter {
        switch door {
        case .genre(let id): DiscoverFilter(genres: [id])
        case .series: DiscoverFilter(type: .tv)
        case .anime: DiscoverFilter(type: .tv, genres: [16], anime: true)
        }
    }

    var body: some View {
        Button {
            switch door {
            case .genre: router.push(.explore(.discover(filter)))
            case .series: router.push(.browse(.series))
            case .anime: router.push(.browse(.anime))
            }
        } label: {
            color.frame(height: 96)
                .overlay { LinearGradient(stops: [.init(color: .white.opacity(0.06), location: 0), .init(color: .black.opacity(0.45), location: 0.55), .init(color: .black.opacity(0.86), location: 1)], startPoint: .topLeading, endPoint: .bottomTrailing) }
                .overlay(alignment: .bottomTrailing) {
                    RemoteImage(url: TmdbImage.poster(poster), maxPixel: 342, placeholder: .clear)
                        .frame(width: 58, height: 87).clipShape(RoundedRectangle(cornerRadius: 6))
                        .rotationEffect(.degrees(14)).offset(x: 8, y: 14)
                        .accessibilityHidden(true)
                }
                .overlay(alignment: .topLeading) {
                    name.font(.headline).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading).padding(13).padding(.trailing, 52)
                }
                .clipShape(RoundedRectangle(cornerRadius: Ink.corner))
        }
        .buttonStyle(PressStyle())
        .task(id: model.catalogRevision) {
            poster = nil
            // Un titre tiré des premiers : deux genres voisins n'ont pas la même affiche.
            let found = (try? await model.catalog.page(filter.spec, page: 1))?.items.filter { $0.posterPath != nil } ?? []
            let place = DoorTile.all.firstIndex(of: door) ?? 0
            if !found.isEmpty, !Task.isCancelled { poster = found[place % min(found.count, 7)].posterPath }
        }
    }
}
