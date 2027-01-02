package com.movix.tv.data.tmdb

import com.movix.tv.R
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import mockwebserver3.Dispatcher
import mockwebserver3.MockResponse
import mockwebserver3.MockWebServer
import mockwebserver3.RecordedRequest
import okhttp3.OkHttpClient
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.io.File
import java.time.Instant
import java.time.ZoneId
import java.util.Locale

/** Règle commune à toutes les plateformes : `tests/fixtures/heure-de-sortie.json`, à la racine du dépôt. */
class AirTimesTest {
    private val texts = mapOf(
        "fr" to mapOf(R.string.airing_today to "À venir · aujourd’hui à %s", R.string.airing_tomorrow to "À venir · demain à %s", R.string.airing_at to "À venir · %1\$s à %2\$s"),
        "en" to mapOf(R.string.airing_today to "Upcoming · today at %s", R.string.airing_tomorrow to "Upcoming · tomorrow at %s", R.string.airing_at to "Upcoming · %1\$s at %2\$s"),
    )

    @Test
    fun `heure de sortie - cas communs`() {
        val file = generateSequence(File("").absoluteFile) { it.parentFile }.map { File(it, "tests/fixtures/heure-de-sortie.json") }.first { it.exists() }
        Json.parseToJsonElement(file.readText()).jsonArray.map { it.jsonObject }.forEach { c ->
            fun text(key: String) = c.getValue(key).jsonPrimitive.contentOrNull
            val now = Instant.parse(text("now")).atZone(ZoneId.of("Europe/Brussels"))
            val needed = AirTimes.needed(text("airDate"), now.toLocalDate())
            assertEquals(text("name"), c.getValue("needsTime").jsonPrimitive.boolean, needed)
            val instant = if (needed) AirTimes.exact(text("airtime"), text("airstamp")) else null
            if (instant == null) {
                assertEquals(text("name"), text("fr") != null, EpisodeDates.upcoming(text("airDate"), now.toLocalDate()) != null)
                return@forEach
            }
            for ((lang, locale) in listOf("fr" to Locale.FRANCE, "en" to Locale.US)) {
                val said = AirTimes.parts(instant, now, locale)?.let { (id, values) -> texts.getValue(lang).getValue(id).format(*values.toTypedArray()) }
                assertEquals(text("name"), text(lang), said)
            }
        }
    }

    @Test
    fun `TVmaze repond pour le meme episode que TMDB, sinon rien`() = runTest {
        val server = MockWebServer()
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest) = when (request.url.encodedPath) {
                "/tv/7/external_ids" -> MockResponse.Builder().body("""{"imdb_id":"tt0000007","tvdb_id":70}""").build()
                "/lookup/shows" -> MockResponse.Builder().body("""{"id":12}""").build()
                "/shows/12/episodebynumber" -> MockResponse.Builder().body("""{"airdate":"2027-01-13","airtime":"21:00","airstamp":"2027-01-13T20:00:00+00:00"}""").build()
                else -> MockResponse.Builder().code(404).build()
            }
        }
        server.start()
        val json = Json { ignoreUnknownKeys = true }
        val client = OkHttpClient()
        val times = AirTimes(client, json, TmdbApi(client, json, { "cle" }, server.url("/")), server.url("/"))
        assertEquals(Instant.parse("2027-01-13T20:00:00Z"), times.of(7, 2, 5, "2027-01-13"))
        assertNull(times.of(7, 2, 5, "2027-01-20"))
        server.close()
    }

    /** Épisodes sans numéro écartés ; titre et image de l'épisode d'origine, numéro et date de la liste de Netflix. */
    @Test
    fun `listes d'épisodes de TVmaze et de Netflix`() = runTest {
        val server = MockWebServer()
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val body = when (request.url.encodedPath) {
                    "/lookup/shows" -> if (request.url.queryParameter("thetvdb") == "70") """{"id":12,"externals":{"imdb":null,"thetvdb":70},"webChannel":{"name":"Netflix"}}""" else null
                    "/shows/12/episodes" -> """[{"season":1,"number":1,"name":"Un","airdate":"2026-01-05","runtime":50,"summary":"<p>Début.</p>"},{"season":1,"number":null,"name":"Spécial"}]"""
                    "/shows/12/alternatelists" -> """[{"id":3,"webChannel":{"name":"Netflix"}},{"id":4,"webChannel":{"name":"Netflix"},"streaming_premiere":true}]"""
                    "/alternatelists/4/alternateepisodes" -> """[{"season":2,"number":1,"name":"Alt","airdate":"2026-02-01","_embedded":{"episodes":[{"name":"Vrai titre","image":{"original":"https://i/1.jpg"}}]}}]"""
                    else -> null
                }
                return if (body == null) MockResponse.Builder().code(404).build() else MockResponse.Builder().body(body).build()
            }
        }
        server.start()
        val json = Json { ignoreUnknownKeys = true }
        val client = OkHttpClient()
        val times = AirTimes(client, json, TmdbApi(client, json, { "cle" }, server.url("/")), server.url("/"))
        val show = TmdbDetails(id = 7, name = "S", externalIds = TmdbExternalIds("tt0000007", 70)).toDetails(MediaType.TV)
        val lists = times.lists(show)
        assertEquals(EpisodeLists.Kind.NETFLIX, lists.kind(7, emptyMap()))
        assertEquals(listOf(Episode(1, "Un", "Début.", null, 50, "2026-01-05")), lists.episodes(EpisodeLists.Kind.TVMAZE, 1))
        assertEquals(listOf(Episode(1, "Vrai titre", "", "https://i/1.jpg", null, "2026-02-01")), lists.episodes(EpisodeLists.Kind.NETFLIX, 2))
        assertEquals(listOf(EpisodeLists.Kind.TMDB), times.lists(show.copy(imdbId = null, tvdbId = 71)).options)
        server.close()
    }
}
