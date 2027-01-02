import Foundation

extension ContinueEntry {
    /// Titre minimal tiré des infos gardées avec la progression ; la fiche complète vient de TMDB.
    var placeholderItem: MediaItem {
        MediaItem(id: id, type: type, title: meta?.title ?? "", posterPath: nil, backdropPath: meta?.backdropPath,
                  overview: meta?.overview ?? "", rating: meta?.rating, year: meta?.year)
    }
}
