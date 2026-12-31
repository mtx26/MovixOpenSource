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
