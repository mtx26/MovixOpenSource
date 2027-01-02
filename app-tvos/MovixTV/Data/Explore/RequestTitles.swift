import Foundation

extension TitleRequest {
    func card(_ title: String = "") -> MediaItem {
        MediaItem(id: tmdbId, type: type, title: title, posterPath: nil, backdropPath: nil, overview: "", rating: nil, year: nil)
    }
}

extension AppModel {
    /// Fiche du titre demandé ; « Inconnu » si elle ne se lit pas.
    func title(of request: TitleRequest) async -> MediaItem? {
        if let item = try? await catalog.details(type: request.type, id: request.tmdbId).item { return item }
        return Task.isCancelled ? nil : request.card(String(localized: "Inconnu", bundle: L10n.bundle))
    }
}
