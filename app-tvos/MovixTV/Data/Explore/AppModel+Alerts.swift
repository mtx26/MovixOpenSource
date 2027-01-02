import Foundation

extension AppModel {
    /// Séries dont les prochains épisodes intéressent : listes, reprises et alertes.
    var followedShows: [Int] {
        Library.followedShows(store.values, watching: continueWatching.filter { $0.type == .tv }.map(\.id))
    }

    func hasAlert(_ show: MediaItem, season: Int, episode: Int) -> Bool {
        let id = Library.alertId(show.id, season, episode)
        return Library.alerts(store.values).contains { $0.id == id }
    }

    func toggleAlert(_ show: MediaItem, season: Int, episode: Episode, daysBefore: Int = 1) {
        guard let day = episode.airDate else { return }
        store.setAll(Library.toggleAlert(store.values, show: show, season: season, episode: episode, airDate: day, daysBefore: daysBefore))
    }
}
