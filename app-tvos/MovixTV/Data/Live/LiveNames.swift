import SwiftUI

extension LiveCatalog {
    func label(_ locale: Locale) -> String {
        if self == .favorites { return String(localized: "Favoris", bundle: L10n.bundle) }
        switch id {
        case "vavoo_france-sport": return String(localized: "France Sport", bundle: L10n.bundle)
        case "vavoo_balkans": return String(localized: "Balkans", bundle: L10n.bundle)
        case "vavoo_arabia": return String(localized: "Pays arabes", bundle: L10n.bundle)
        default: return region.flatMap { locale.localizedString(forRegionCode: $0) } ?? name
        }
    }
}

/// Genres du serveur, donnés en anglais.
enum LiveGenre {
    /// Dessin du sport d'une liste de rencontres, comme sur le site.
    static func sportIcon(_ catalog: String?) -> String {
        switch catalog?.replacing("matches_", with: "").replacing("-", with: "_") {
        case "all": "medal"
        case "football": "soccerball"
        case "basketball": "basketball"
        case "tennis": "tennisball"
        case "baseball": "baseball"
        case "cricket": "cricket.ball"
        case "motorsport", "motor_sports": "flag.checkered"
        case "rugby", "aussie_rules", "afl": "figure.rugby"
        case "american_football": "football"
        case "hockey": "hockey.puck"
        case "badminton": "figure.badminton"
        case "volleyball": "volleyball"
        case "fighting", "fight": "figure.boxing"
        case "cycling": "figure.outdoor.cycle"
        case "handball": "figure.handball"
        default: "sportscourt"
        }
    }

    static func label(_ raw: String) -> Text {
        switch raw {
        case "Sport", "Sports": Text("Sport")
        case "General": Text("Généralistes")
        case "Movies": Text("Cinéma")
        case "Kids": Text("Jeunesse")
        case "Entertainment": Text("Divertissement")
        case "Documentary": Text("Documentaires")
        case "Music": Text("Musique")
        case "News": Text("Info")
        case "Lifestyle": Text("Art de vivre")
        default: Text(verbatim: raw)
        }
    }
}

extension LiveGuide {
    var emptyMessage: LocalizedStringKey {
        if catalog?.isEvents == true { return "Aucune rencontre pour l'instant." }
        return catalog == .favorites && query.isEmpty ? "Aucune chaîne favorite." : "Aucune chaîne."
    }
}
