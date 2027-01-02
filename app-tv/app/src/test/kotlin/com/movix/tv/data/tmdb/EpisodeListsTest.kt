package com.movix.tv.data.tmdb

import com.movix.tv.data.tmdb.EpisodeLists.Kind
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Test

/** Mêmes cas que `app-webos/tests/episodeLists.test.ts`. */
class EpisodeListsTest {
    private val show = TmdbDetails(
        id = 7, name = "S", status = "Returning Series", lastEpisode = TmdbLastEpisode(1, 10),
        seasons = listOf(TmdbSeasonSummary(0, episodeCount = 2), TmdbSeasonSummary(1, episodeCount = 10, airDate = "2026-01-05")),
    ).toDetails(MediaType.TV)
    private fun list(season: Int, count: Int, date: String = "2026-01-05") = (1..count).map { EpisodeLists.Listed(season, Episode(it, "É$it", "", null, 15, date)) }

    @Test
    fun `TVmaze suivi d'office quand ses saisons vont avec TMDB, puis le choix de la série`() {
        val l = EpisodeLists(show.episodeCounts, list(1, 21))
        assertEquals(listOf(Kind.TMDB, Kind.TVMAZE), l.options)
        assertEquals(Kind.TVMAZE, l.kind(7, emptyMap()))
        assertEquals(listOf(1 to 10, 1 to 21), l.options.map(l::size))
        val seen = l.apply(Kind.TVMAZE, show)
        assertEquals(listOf(21, 21, 1 to 21, true), listOf(seen.episodeCounts[1], seen.airedEpisodes, seen.lastAired, seen.specials))
        val chosen = mapOf(EpisodeLists.key(7) to l.choice(Kind.TMDB, emptyMap())!!)
        assertEquals(mapOf("settings_episode_list_source_tv_7" to "tmdb"), chosen)
        assertEquals(Kind.TMDB, l.kind(7, chosen))
        assertSame(show, l.apply(Kind.TMDB, show))
        // Le choix général y mène déjà : l'exception est retirée.
        assertNull(l.choice(Kind.TVMAZE, chosen))
    }

    @Test
    fun `Netflix remplace toutes les saisons, et un épisode à venir n'est pas compté`() {
        val l = EpisodeLists(show.episodeCounts, netflix = list(1, 5) + list(2, 5) + list(3, 4, "2999-01-01"), onNetflix = true)
        assertEquals(Kind.NETFLIX, l.kind(7, emptyMap()))
        val seen = l.apply(Kind.NETFLIX, show)
        assertEquals(mapOf(1 to 5, 2 to 5, 3 to 4), seen.episodeCounts)
        assertEquals(listOf(listOf(1, 2, 3), setOf(3), 10, false), listOf(seen.seasonNumbers, seen.upcomingSeasons, seen.airedEpisodes, seen.specials))
        // Le choix général « TMDB » l'emporte sur le découpage de Netflix.
        assertEquals(Kind.TMDB, l.kind(7, mapOf(EpisodeLists.KEY to "tmdb")))
    }

    @Test
    fun `rien à choisir si TVmaze compte pareil`() {
        assertEquals(listOf(Kind.TMDB), EpisodeLists(show.episodeCounts, list(1, 10)).options)
    }
}
