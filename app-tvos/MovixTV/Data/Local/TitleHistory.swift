import Foundation

/// Ce que le compte sait d'un titre (`GET /api/history/title`), lecteurs web du site compris.
nonisolated struct TitleHistory: Decodable, Sendable {
    nonisolated struct Episode: Decodable, Sendable {
        var season: Int
        var episode: Int
        var watched: Bool?
    }

    var status: String?
    /// Retiré d'« En cours » à la main, et pas relu depuis.
    var retired: Bool?
    /// Numéros d'anime-sama : ils ne valent pas pour les saisons de TMDB.
    var animeMode: Bool?
    /// La position vient d'un lecteur web : ce n'est pas un endroit de la vidéo.
    var estimated: Bool?
    var position: Double?
    var duration: Double?
    var season: Int?
    var episode: Int?
    var lastWatchedAt: String?
    var episodes: [Lenient<Episode>]?

    var isInProgress: Bool { status == "in_progress" && retired != true }

    /// Pourcentage estimé par le compte (lecteur web du site) du film, ou de l'épisode `at` ;
    /// `nil` si la télé a sa propre position : elle gagne.
    func estimate(_ values: [String: String], type: MediaType, id: Int, at: (season: Int, episode: Int)?) -> Int? {
        guard estimated == true, let position, let duration, position > 30, duration > 0,
              !Library.isFinished(Progress(position: position, duration: duration, timestamp: "")) else { return nil }
        let key: String
        if type == .tv {
            guard let at, at.season == season, at.episode == episode else { return nil }
            key = Library.episodeProgressKey(id, season: at.season, episode: at.episode)
        } else {
            key = Library.movieProgressKey(id)
        }
        return Library.progress(values, key) == nil ? Int((position / duration * 100).rounded()) : nil
    }

    private var exact: Progress? {
        guard estimated != true, let position, position > 0, let duration, duration > 0 else { return nil }
        return Progress(position: position, duration: duration, timestamp: lastWatchedAt ?? "")
    }

    /// Épisode à reprendre d'après le compte, le suivant s'il est fini ; `nil` : celui de l'appareil (`local`) est plus
    /// récent, ou la fiche ne montre pas cet épisode. `counts` vide : la fiche est en mode anime.
    /// Port de `seriesResume` (`src/utils/titleHistoryMerge.ts`).
    func resume(local: (season: Int, episode: Int, at: String)?, counts: [Int: Int], lastAired: (season: Int, episode: Int)?) -> (season: Int, episode: Int)? {
        guard let season, let episode, season >= 0, episode >= 1, (animeMode == true) == counts.isEmpty else { return nil }
        let at = (season: season, episode: episode)
        if animeMode != true {
            guard season > 0, episode <= counts[season] ?? 0, lastAired.map({ at <= $0 }) ?? true else { return nil }
        }
        if let local {
            guard let mine = lastWatchedAt.flatMap(ContinueHidden.date) else { return nil }
            if let theirs = ContinueHidden.date(local.at), mine <= theirs { return nil }
            if exact == nil, at == (local.season, local.episode) { return nil }
        }
        if animeMode == true { return at }
        let marked = episodes?.contains { $0.value?.season == season && $0.value?.episode == episode && $0.value?.watched == true } ?? false
        guard exact.map({ Library.isOver($0, marked: false) }) ?? marked else { return at }
        return Library.nextEpisode(counts, lastAired: lastAired, season: season, episode: episode) ?? at
    }

    /// Position exacte à ranger sur l'appareil, où le lecteur la lit : un film absent, ou un épisode plus ancien ici.
    func seed(_ values: [String: String], type: MediaType, id: Int) -> [String: String?] {
        guard let exact else { return [:] }
        let key: String
        if type == .movie {
            key = Library.movieProgressKey(id)
            guard Library.progress(values, key) == nil else { return [:] }
        } else {
            guard animeMode != true, let season, let episode else { return [:] }
            key = Library.episodeProgressKey(id, season: season, episode: episode)
            if let local = Library.progress(values, key) {
                guard let mine = ContinueHidden.date(exact.timestamp), ContinueHidden.date(local.timestamp).map({ mine > $0 }) ?? true else { return [:] }
            }
        }
        return [key: Library.encodeProgress(position: exact.position, duration: exact.duration, now: exact.timestamp.isEmpty ? Library.now() : exact.timestamp)]
    }
}
