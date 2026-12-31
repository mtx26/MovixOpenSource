import Foundation
import Testing
@testable import MovixTV

struct GenrePagesTests {
    @Test func everyPageOffersItsOwnGenres() {
        #expect(GenrePages.genres(.home).isEmpty)
        #expect(Set(GenrePages.genres(.movies)).isSubset(of: DiscoverFilter.movieGenres))
        #expect(Set(GenrePages.genres(.series)).isSubset(of: DiscoverFilter.tvGenres))
        // « Tout » couvre déjà l'animation sur la page Animés.
        #expect(!GenrePages.genres(.anime).contains(16))
    }

    @Test func namesComeFromTheIdentifier() throws {
        #expect(Set(GenreNames.all.keys) == Set(DiscoverFilter.movieGenres + DiscoverFilter.tvGenres))
        #expect(GenreNames.all[80]?.key == "Policier" && GenreNames.all[10751]?.key == "Famille" && GenreNames.all[10762]?.key == "Jeunesse")
        let json = #"{"id": 1, "title": "A", "genres": [{"id": 80, "name": "Nom de TMDB"}, {"id": 10767, "name": "Talk"}]}"#
        let genres = try JSONDecoder().decode(TmdbDetails.self, from: Data(json.utf8)).toDetails(type: .movie).genres
        #expect(genres == [GenreNames.name(80), "Talk"])
        #expect(Set(GenreNames.sorted(.tv).map(\.id)) == Set(DiscoverFilter.tvGenres))
    }

    @Test func genreQueries() {
        let film = GenrePages.spec(.movies, genre: 28)
        #expect(film.path == "/discover/movie" && film.type == .movie)
        #expect(film.params == ["with_genres": "28", "sort_by": "popularity.desc", "vote_count.gte": "10"])
        let anime = GenrePages.spec(.anime, genre: 35)
        #expect(anime.path == "/discover/tv" && anime.type == .tv)
        #expect(anime.params["with_genres"] == "16,35" && anime.params["with_original_language"] == "ja")
        #expect(anime.id != GenrePages.spec(.series, genre: 35).id)
    }
}
