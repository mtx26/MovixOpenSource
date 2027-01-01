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
    func draw(_ catalog: Catalog) async -> (titles: [MediaItem], failure: Lucky.Failure?) {
        var found: [[MediaItem]?] = []
        for page in (Array((2...20).shuffled().prefix(2)) + [1]) where Lucky.pool(found).titles.count < 30 {
            for filter in filters { found.append(try? await catalog.page(filter.spec, page: page).items) }
        }
        return Lucky.pool(found)
    }
}
