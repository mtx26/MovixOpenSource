import SwiftUI

/// Entrées du rail, dans l'ordre de la maquette.
enum Section: String, CaseIterable, Hashable {
    case search, home, movies, series, anime, explore, live, party, watchlist, settings

    var icon: String {
        switch self {
        case .search: "magnifyingglass"
        case .home: "house"
        case .movies: "film"
        case .series: "tv"
        case .anime: "sparkles"
        case .explore: "safari"
        case .live: "antenna.radiowaves.left.and.right"
        case .party: "person.2"
        case .watchlist: "bookmark"
        case .settings: "gearshape"
        }
    }

    var label: LocalizedStringKey {
        switch self {
        case .search: "Recherche"
        case .home: "Accueil"
        case .movies: "Films"
        case .series: "Séries"
        case .anime: "Animés"
        case .explore: "Explorer"
        case .live: "TV en direct"
        case .party: "WatchParty"
        case .watchlist: "À voir"
        case .settings: "Paramètres"
        }
    }

    var browsePage: BrowsePage? {
        switch self {
        case .home: .home
        case .movies: .movies
        case .series: .series
        case .anime: .anime
        default: nil
        }
    }
}
