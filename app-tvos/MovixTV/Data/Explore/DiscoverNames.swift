import SwiftUI

extension DiscoverOrigin {
    var label: LocalizedStringKey {
        switch self {
        case .french: "Françaises"
        case .american: "Américaines"
        case .british: "Britanniques"
        case .korean: "K-Drama"
        case .japanese: "Japonaises"
        case .chinese: "Chinoises"
        case .thai: "Thaïlandaises"
        case .turkish: "Turques"
        case .indian: "Indiennes"
        case .spanish: "Hispaniques"
        case .nordic: "Nordiques"
        }
    }
}

extension DiscoverSort {
    var label: LocalizedStringKey {
        switch self {
        case .popular: "Popularité"
        case .rating: "Mieux notés"
        case .newest: "Plus récents"
        case .oldest: "Plus anciens"
        case .votes: "Plus votés"
        case .leastPopular: "Moins populaires"
        case .worstRated: "Moins bien notés"
        case .revenue: "Plus grosses recettes"
        }
    }
}

/// Parties du filtre, chacune avec sa rangée de choix.
enum DiscoverPart: CaseIterable, Hashable {
    case genres, sort, years, rating, provider, origin

    var label: LocalizedStringKey {
        switch self {
        case .genres: "Genres"
        case .sort: "Trier par"
        case .years: "Année"
        case .rating: "Note minimum"
        case .provider: "Plateforme"
        case .origin: "Origine"
        }
    }
}

extension DiscoverFilter {
    /// Chaque année de sortie possible, jusqu'à l'an prochain.
    static var everyYear: ClosedRange<Int> { 1900...(Calendar.current.component(.year, from: Date()) + 1) }

    /// Les cinq dernières années, puis les décennies.
    static var yearChoices: [ClosedRange<Int>] {
        let now = Calendar.current.component(.year, from: Date())
        return (0..<5).map { (now - $0)...(now - $0) } + stride(from: now / 10 * 10, through: 1950, by: -10).map { $0...($0 + 9) }
    }
}
