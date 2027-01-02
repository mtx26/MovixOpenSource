import Foundation

/// Pages ouvertes depuis « Explorer ».
enum ExplorePage: Hashable {
    case topTen, uhd, sagas, calendar, surprise
    case discover(DiscoverFilter)
    case saga(Saga)
    /// Carte des liens autour d'un titre ou d'un artiste ; `nil` : choix du point de départ.
    case cineGraph(CineEntity?)
    /// Listes publiées par les membres, et l'une d'elles.
    case sharedLists
    case sharedList(SharedList)
    /// Bilan de l'année du profil.
    case year
    /// Titres demandés par les membres, et l'une de ces demandes.
    case requests
    case request(TitleRequest)

    /// Sans restriction d'âge côté serveur : fermées à un profil limité.
    var closedUnderLimit: Bool {
        switch self {
        case .sharedLists, .sharedList, .requests, .request, .cineGraph, .year: true
        case .topTen, .uhd, .sagas, .calendar, .surprise, .discover, .saga: false
        }
    }

    /// Page ouverte à ce profil.
    func isOpen(ageLimit: Int?) -> Bool { ageLimit == 0 || !closedUnderLimit }
}
