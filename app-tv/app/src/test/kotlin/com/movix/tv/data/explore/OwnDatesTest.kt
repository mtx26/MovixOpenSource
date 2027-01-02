package com.movix.tv.data.explore

import com.movix.tv.Fixtures
import com.movix.tv.data.account.SyncMerge
import com.movix.tv.data.local.Library
import com.movix.tv.data.local.TitleHistory
import com.movix.tv.data.party.PublicParty
import com.movix.tv.data.tmdb.MediaType
import com.movix.tv.list
import com.movix.tv.str
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Mêmes cas que LG et Apple TV : `tests/fixtures/dates-estime-affiche.json`. */
class OwnDatesTest {
    private val cases = Fixtures("dates-estime-affiche")
    private val json = Json { ignoreUnknownKeys = true }

    @Test
    fun `dates personnelles`() = cases.each("own") { c ->
        val found = OwnDates.events(c.getValue("entries").toString(), c.str("from")!!, c.str("to")!!)
        val wanted = c.list("events").map { it.jsonObject }.map { e ->
            listOf(e.str("day"), e.str("title"), e.str("time"), e.str("category"), e.str("custom"), e.str("type"), e.str("id"), e.str("poster"))
        }
        assertEquals(wanted, found.map { listOf(it.day, it.own!!.title, it.own.time, it.own.category.name.lowercase(), it.own.custom, it.type.path, "${it.id}", it.own.poster) })
    }

    @Test
    fun `progression estimée`() = cases.each("estimate") { c ->
        val at = (c["at"] as? JsonArray)?.map { it.jsonPrimitive.int }?.let { it[0] to it[1] }
        val history = json.decodeFromJsonElement<TitleHistory>(c.getValue("server"))
        assertEquals(c.str("percent")?.toInt(), history.estimate(MediaType.valueOf(c.str("type")!!.uppercase()), at, c.str("local") == "true"))
    }

    @Test
    fun `affiche d'un salon`() = cases.each("roomPoster") { c -> assertEquals(c.str("path"), PublicParty(poster = c.str("raw")).posterPath) }

    @Test
    fun `une date reste à côté de la sortie du même titre, rangée par catégorie`() {
        val raw = """[{"id":"a","title":"Anime","date":"2026-03-10","category":"anime","link":{"mediaType":"movie","tmdbId":5}},{"id":"b","title":"Concert","date":"2026-03-10","category":"other"}]"""
        val own = OwnDates.events(raw, "2026-03-01", "2026-03-31")
        val out = CalendarEvent("2026-03-10", MediaType.MOVIE, 5, CalendarEvent.Kind.ANIME, false, anime = AnimeRelease(null, "1", "VF", false, false))
        assertEquals(listOf("OWN", "OWN", "ANIME"), Explore.calendar(listOf(own, listOf(out)), "2026-03-01", "2026-03-31")[0].second.map { it.kind.name })
        assertEquals(listOf(false to true, false to false), own.map { it.isAbout(MediaType.MOVIE) to it.isAbout(MediaType.TV) })
    }

    @Test
    fun `remise à zéro d'une série, jamais d'une autre`() {
        val values = listOf("progress_tv_12_s1_e1", "progress_tv_12_s2_e3", "progress_tv_123_s1_e1", "progress_12").associateWith { "{}" }
        assertEquals(listOf("progress_tv_12_s1_e1", "progress_tv_12_s2_e3"), Library.seriesProgressKeys(values, 12).sorted())
    }

    @Test
    fun `dates et listes suivies, reçues et jamais renvoyées`() {
        val r = SyncMerge.merge(mapOf(SharedList.FOLLOWED to "[1]"), mapOf(SharedList.FOLLOWED to "[]", OwnDates.KEY to "[]"), emptyMap())
        assertEquals(mapOf(SharedList.FOLLOWED to "[]", OwnDates.KEY to "[]"), r.applyLocal)
        assertTrue(r.push.isEmpty())
        assertEquals(listOf("abcd"), SharedList.followed("""[{"shareCode":"abcd"},{"x":1},null]"""))
    }
}
