import SwiftUI

extension TopTen.Kind {
    var label: LocalizedStringKey {
        switch self {
        case .movies: "Films"
        case .tv: "Séries"
        case .anime: "Animés"
        }
    }
}

extension TopTen.Period {
    var label: LocalizedStringKey {
        switch self {
        case .day: "Jour"
        case .week: "Semaine"
        case .month: "Mois"
        case .year: "Année"
        case .all: "Depuis toujours"
        }
    }
}
