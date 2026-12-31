import AVFoundation

/// Ce qu'on lance : la requête et de quoi remplir l'écran et « Reprendre ».
nonisolated struct PlayTarget: Hashable, Sendable {
    var request: PlayRequest
    var title: String
    var backdropPath: String?
    var episodeTitle: String?
    /// Saisons réelles de la série, pour trouver l'épisode suivant.
    var seasons: [Int] = []
    /// Noms des saisons d'anime-sama, en mode anime.
    var seasonNames: [Int: String] = [:]

    var progressKey: String {
        request.isTv
            ? Library.episodeProgressKey(request.tmdbId, season: request.season ?? 1, episode: request.episode ?? 1)
            : Library.movieProgressKey(request.tmdbId)
    }
}

extension PlayTarget {
    /// Titre et épisode dans « À l'écran » du système.
    var metadata: [AVMetadataItem] {
        func item(_ id: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
            let m = AVMutableMetadataItem()
            m.identifier = id
            m.value = value as NSString
            m.extendedLanguageTag = "und"
            return m.copy() as! AVMetadataItem
        }
        var items = [item(.commonIdentifierTitle, title)]
        let r = request
        if r.isTv, let s = r.season, let e = r.episode {
            // Mode anime : « Saga 2 Alabasta · Episode 62 », les noms d'anime-sama.
            let episode = seasonNames[s] ?? String(localized: "S\(s) É\(e)", bundle: L10n.bundle)
            items.append(item(.iTunesMetadataTrackSubTitle, [episode, episodeTitle].compactMap { $0 }.joined(separator: " · ")))
        }
        return items
    }
}
