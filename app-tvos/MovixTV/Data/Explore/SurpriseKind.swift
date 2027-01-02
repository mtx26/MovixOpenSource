import SwiftUI

/// Ce que « Au hasard » peut tirer.
enum SurpriseKind: CaseIterable, Hashable {
    case movie, series, anime

    var label: LocalizedStringKey {
        switch self {
        case .movie: "Film"
        case .series: "Série"
        case .anime: "Animé"
        }
    }

    var filters: [DiscoverFilter] {
        switch self {
        case .movie: [DiscoverFilter(type: .movie, minRating: 6)]
        case .series: [DiscoverFilter(type: .tv, minRating: 6)]
        // Films et séries, la définition du site.
        case .anime: [MediaType.movie, .tv].map { DiscoverFilter(type: $0, genres: [16], minRating: 6, anime: true) }
        }
    }

    /// Trois pages au hasard parmi les vingt premières ; un profil limité en a moins.
    func draw(_ catalog: Catalog) async -> (titles: [MediaItem], failure: Lucky.Failure?) { await Self.draw(catalog, filters) }

    /// Filtres choisis : le premier choix est celui qu'on voit, décliné pour l'autre type quand le tirage mêle films et séries.
    static func filters(_ chosen: DiscoverFilter, for kind: SurpriseKind?) -> [DiscoverFilter] {
        let types: [MediaType] = switch kind {
        case .movie: [.movie]
        case .series: [.tv]
        case .anime, nil: [.movie, .tv]
        }
        return types.compactMap { type in
            // Un acteur ou un genre que l'autre type n'a pas : rien à y tirer, plutôt que n'importe quoi.
            guard type == chosen.type || (chosen.person == nil && chosen.genres.allSatisfy { DiscoverFilter.genre($0, in: type) != nil }) else { return nil }
            var filter = type == chosen.type ? chosen : chosen.with(type: type)
            if kind == .anime {
                filter.anime = true
                filter.genres.insert(16)
            }
            return filter
        }
    }

    static func draw(_ catalog: Catalog, _ filters: [DiscoverFilter]) async -> (titles: [MediaItem], failure: Lucky.Failure?) {
        var found: [[MediaItem]?] = []
        for page in (Array((2...20).shuffled().prefix(2)) + [1]) where Lucky.pool(found).titles.count < 30 {
            for filter in filters { found.append(try? await catalog.page(filter.spec, page: page).items) }
        }
        return Lucky.pool(found)
    }
}
