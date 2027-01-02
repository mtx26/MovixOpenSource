import Foundation
import Testing
@testable import MovixTV

/// Mêmes cas que `tests/tvmazeEpisodes.test.mjs` du site.
@MainActor
struct EpisodeListsTests {
    private func list(_ season: Int, _ count: Int, day: String = "2026-01-02") -> [EpisodeLists.Listed] {
        (1...count).map { EpisodeLists.Listed(season: season, episode: Episode(number: $0, title: "E\($0)", overview: "", airDate: day)) }
    }

    private var heist: EpisodeLists {
        EpisodeLists(tmdb: [0: 22, 1: 15, 2: 16, 3: 10], tvmaze: list(1, 15) + list(3, 8) + list(4, 8) + list(5, 10),
                     netflix: list(1, 13) + list(2, 9) + list(3, 8) + list(4, 8) + list(5, 10), onNetflix: true)
    }

    @Test func tvmazeOnlyWhenItsNumbersFollowTmdb() {
        func kind(_ tmdb: [Int: Int], _ tvmaze: [EpisodeLists.Listed], _ source: String? = nil) -> EpisodeLists.Kind {
            EpisodeLists(tmdb: tmdb, tvmaze: tvmaze).kind(1, source.map { [EpisodeLists.key: $0] } ?? [:])
        }
        #expect(kind([0: 2, 1: 10], list(1, 21)) == .tvmaze)
        #expect(kind([1: 10], list(1, 10)) == .tmdb)
        #expect(kind([1: 24, 2: 24, 3: 24], list(1, 72)) == .tmdb)
        #expect(kind([1: 10, 2: 10], list(1, 21) + list(2, 8)) == .tmdb)
        #expect(kind([1: 10], list(1, 21) + list(2, 3)) == .tmdb)
        #expect(kind([1: 24, 2: 24, 3: 24], list(1, 72), "tvmaze_all") == .tvmaze)
        #expect(kind([1: 10], list(1, 21), "tmdb") == .tmdb)
        #expect(kind([1: 10], [], "tvmaze_all") == .tmdb)
    }

    @Test func netflixSplitAndOwnChoice() {
        var lists = heist
        var values: [String: String] = [:]
        func choose(_ kind: EpisodeLists.Kind) { values[EpisodeLists.key(71446)] = lists.choice(kind, values) }
        #expect(lists.options == [.tmdb, .tvmaze, .netflix] && lists.kind(71446, values) == .netflix)
        choose(.tvmaze)
        #expect(lists.kind(71446, values) == .tvmaze && lists.kind(1, values) == .netflix)
        choose(.tmdb)
        #expect(lists.kind(71446, values) == .tmdb)
        choose(.netflix)
        #expect(values.isEmpty)
        values = [EpisodeLists.key: "tmdb"]
        #expect(lists.kind(71446, values) == .tmdb)
        choose(.netflix)
        #expect(lists.kind(71446, values) == .netflix)
        lists.onNetflix = false
        #expect(lists.kind(71446, [:]) == .tmdb)
        #expect(EpisodeLists(tmdb: [0: 3, 1: 10], tvmaze: list(1, 10)).options == [.tmdb])
    }

    @Test func seasonsFollowTheChosenList() {
        let item = MediaItem(id: 1, type: .tv, title: "Série", posterPath: nil, backdropPath: nil, overview: "", rating: nil, year: nil)
        var base = Details(item: item, genres: [], seasonNumbers: [1, 2], similar: [], cast: [])
        base.startedSeasons = [1, 2]
        base.episodeCounts = [0: 4, 1: 10, 2: 6]
        base.lastAired = (2, 6)
        let lists = EpisodeLists(tmdb: base.episodeCounts, tvmaze: list(1, 20), netflix: list(1, 8) + list(2, 8) + list(3, 8, day: "2030-01-01"))
        var tvmaze = base, netflix = base
        lists.apply(.tvmaze, to: &tvmaze, today: "2026-06-01")
        #expect(tvmaze.seasonNumbers == [1, 2] && tvmaze.episodeCounts == [0: 4, 1: 20, 2: 6] && tvmaze.airedCount == 26)
        #expect(tvmaze.lastAired?.season == 2 && tvmaze.lastAired?.episode == 6)
        lists.apply(.netflix, to: &netflix, today: "2026-06-01")
        #expect(netflix.seasonNumbers == [1, 2, 3] && netflix.upcomingSeasons == [3] && netflix.airedCount == 16)
        #expect(netflix.lastAired?.season == 2 && netflix.lastAired?.episode == 8)
        // Les épisodes spéciaux viennent de TMDB : Netflix les range dans ses saisons.
        #expect(tvmaze.listedSeasons == [1, 2, 0] && netflix.listedSeasons == [1, 2, 3])
        #expect(EpisodeLists.Kind.allCases.map { lists.size($0).seasons } == [2, 2, 3] && EpisodeLists.Kind.allCases.map { lists.size($0).episodes } == [16, 26, 24])
    }

    @Test func readsTvmazeAnswers() {
        let names = Data(#"[{"id":1,"webChannel":{"name":"Netflix"}},{"id":2,"webChannel":{"name":"Netflix"},"streaming_premiere":true},{"id":3,"webChannel":null}]"#.utf8)
        #expect(EpisodeLists.netflixList(names) == 2)
        let data = Data(#"""
        [{"season":2,"number":1,"airdate":"2017-12-20","_embedded":{"episodes":[{"season":1,"number":14,"name":"Épisode 14","airdate":"2017-11-01","runtime":70,"image":{"original":"https://i.fake/a.jpg"},"summary":"<p>Un <b>plan</b>.</p>"}]}},
         {"season":0,"number":1},{"season":1,"number":null},"abc"]
        """#.utf8)
        let found = EpisodeLists.entries(data)
        #expect(found.count == 1 && found[0].season == 2)
        #expect(found[0].episode == Episode(number: 1, title: "Épisode 14", overview: "Un plan.", stillPath: "https://i.fake/a.jpg", runtime: 70, airDate: "2017-12-20"))
        #expect(TmdbImage.still("https://i.fake/a.jpg")?.absoluteString == "https://i.fake/a.jpg")
    }
}
