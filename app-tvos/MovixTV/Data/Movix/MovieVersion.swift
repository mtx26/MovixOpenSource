import Foundation

/// Autre version d'un film (ressortie enrichie, version longue), absente de TMDB. Copie de `src/config/movieVersions.ts` :
/// le film TMDB donne les infos et l'historique, `linksId` les seuls liens de cette version.
nonisolated struct MovieVersion: Hashable, Sendable {
    /// `key` du site.
    var key: String
    var tmdbId: Int
    var linksId: Int
    var name: String
    /// Durée en minutes, quand elle diffère de la version cinéma.
    var runtime: Int?

    private static let all = [
        MovieVersion(key: "encore", tmdbId: 299534, linksId: 1825463, name: "Encore", runtime: 184),
    ]

    static func of(_ item: MediaItem) -> [MovieVersion] { item.type == .movie ? all.filter { $0.tmdbId == item.id } : [] }
}
