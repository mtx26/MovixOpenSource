package com.movix.tv.data.tmdb

import android.content.Context
import com.movix.tv.R
import java.io.IOException
import java.time.Instant
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.Locale
import kotlin.math.abs
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import okhttp3.Call
import okhttp3.Callback
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response

/**
 * Heure exacte de sortie d'un épisode et autres listes d'épisodes, données par TVmaze (sans clé). Même règle
 * que `src/utils/episodeDates.ts` et `app-webos/src/app/lib/start.ts` ; cas
 * communs : `tests/fixtures/heure-de-sortie.json`.
 */
class AirTimes(
    private val http: OkHttpClient,
    private val json: Json,
    private val tmdb: TmdbApi,
    private val baseUrl: HttpUrl = "https://api.tvmaze.com/".toHttpUrl(),
) {
    /** `null` si l'heure est inconnue, ou si TVmaze parle d'un autre épisode que TMDB ([day]). */
    suspend fun of(tvId: Int, season: Int, episode: Int, day: String): Instant? {
        val ids = tmdb.externalIds(tvId)
        val imdb = ids.imdbId?.takeIf { IMDB.matches(it) }
        val show = when {
            imdb != null -> get<Show>("lookup/shows", mapOf("imdb" to imdb))
            ids.tvdbId != null -> get<Show>("lookup/shows", mapOf("thetvdb" to "${ids.tvdbId}"))
            else -> return null
        }
        val ep = get<Airing>("shows/${show.id}/episodebynumber", mapOf("season" to "$season", "number" to "$episode"))
        return if (ep.airdate == day) exact(ep.airtime, ep.airstamp) else null
    }

    private suspend inline fun <reified T> get(path: String, params: Map<String, String>): T {
        val url = baseUrl.newBuilder().addPathSegments(path).apply { params.forEach { (k, v) -> addQueryParameter(k, v) } }.build()
        return json.decodeFromString(read(url))
    }

    /** Coupée avec sa coroutine : un délai dépassé rend la main tout de suite. */
    private suspend fun read(url: HttpUrl): String = suspendCancellableCoroutine { waiting ->
        val call = http.newCall(Request.Builder().url(url).build())
        waiting.invokeOnCancellation { call.cancel() }
        call.enqueue(object : Callback {
            override fun onFailure(call: Call, e: IOException) = waiting.resumeWithException(e)
            override fun onResponse(call: Call, response: Response) = waiting.resumeWith(runCatching {
                response.use { if (it.isSuccessful) it.body.string() else throw HttpError(it.code) }
            })
        })
    }

    private class HttpError(val code: Int) : IOException("TVmaze $code")

    /** `null` : TVmaze ne connaît pas. */
    private suspend inline fun <reified T> find(path: String, params: Map<String, String> = emptyMap()): T? = try {
        get<T>(path, params)
    } catch (e: HttpError) {
        if (e.code == 404) null else throw e
    }

    /** Listes d'épisodes de la série [d] ; TMDB seule si TVmaze ne la connaît pas. @throws Exception TVmaze en panne. */
    suspend fun lists(d: Details): EpisodeLists = coroutineScope {
        val imdb = d.imdbId?.takeIf { IMDB.matches(it) }
        val show = imdb?.let { id -> find<Show>("lookup/shows", mapOf("imdb" to id))?.takeIf { it.externals?.imdb == id } }
            ?: d.tvdbId?.let { id -> find<Show>("lookup/shows", mapOf("thetvdb" to "$id"))?.takeIf { it.externals?.thetvdb == id } }
            ?: return@coroutineScope EpisodeLists(d.episodeCounts)
        val netflix = async { netflix(show.id) }
        val own = get<List<Entry>>("shows/${show.id}/episodes", emptyMap())
        EpisodeLists(d.episodeCounts, listed(own), listed(netflix.await()), listOf(show.webChannel, show.network).any { it?.name == NETFLIX })
    }

    /** La liste de mise en ligne d'abord, sinon une autre liste de Netflix. */
    private suspend fun netflix(show: Int): List<Entry> {
        val lists = find<List<Alternate>>("shows/$show/alternatelists").orEmpty().filter { it.webChannel?.name == NETFLIX }
        val list = lists.firstOrNull { it.premiere == true } ?: lists.firstOrNull() ?: return emptyList()
        return find<List<Entry>>("alternatelists/${list.id}/alternateepisodes", mapOf("embed" to "episodes")).orEmpty()
    }

    /** Titre, résumé et image viennent de l'épisode d'origine ; numéro et date, de la liste. */
    private fun listed(list: List<Entry>): List<EpisodeLists.Listed> = list.mapNotNull { e ->
        val season = e.season?.takeIf { it >= 1 } ?: return@mapNotNull null
        val number = e.number?.takeIf { it >= 1 } ?: return@mapNotNull null
        val text = e.embedded?.episodes?.firstOrNull() ?: e
        EpisodeLists.Listed(season, Episode(
            number = number,
            title = text.name.orEmpty(),
            overview = text.summary.orEmpty().replace(TAG, "").trim(),
            stillPath = (text.image?.original ?: text.image?.medium)?.takeIf { it.startsWith("https://") },
            runtime = text.runtime,
            airDate = e.airdate?.ifBlank { null },
        ))
    }

    @Serializable
    private data class Show(val id: Int, val externals: Externals? = null, val webChannel: Channel? = null, val network: Channel? = null)

    @Serializable
    private data class Externals(val imdb: String? = null, val thetvdb: Int? = null)

    @Serializable
    private data class Channel(val name: String? = null)

    @Serializable
    private data class Alternate(val id: Int, val webChannel: Channel? = null, @SerialName("streaming_premiere") val premiere: Boolean? = null)

    @Serializable
    private data class Entry(
        val season: Int? = null, val number: Int? = null, val name: String? = null, val airdate: String? = null, val runtime: Int? = null,
        val image: Picture? = null, val summary: String? = null, @SerialName("_embedded") val embedded: Embedded? = null,
    )

    @Serializable
    private data class Picture(val original: String? = null, val medium: String? = null)

    @Serializable
    private data class Embedded(val episodes: List<Entry>? = null)

    @Serializable
    private data class Airing(val airdate: String? = null, val airtime: String? = null, val airstamp: String? = null)

    companion object {
        private val IMDB = Regex("tt\\d+")
        private val TAG = Regex("<[^>]*>")
        private const val NETFLIX = "Netflix"
        private val TIME = Regex("(?:[01]\\d|2[0-3]):[0-5]\\d")

        /** TVmaze invente un [airstamp] quand [airtime] est vide. */
        fun exact(airtime: String?, airstamp: String?): Instant? =
            if (airtime == null || !TIME.matches(airtime)) null
            else runCatching { OffsetDateTime.parse(airstamp.orEmpty()).toInstant() }.getOrNull()

        /** L'heure ne change la réponse que la veille, le jour même ou le lendemain. */
        fun needed(airDate: String?, today: LocalDate = LocalDate.now()): Boolean =
            runCatching { LocalDate.parse(airDate.orEmpty()) }.getOrNull()?.let { abs(ChronoUnit.DAYS.between(today, it)) <= 1 } == true

        /** « À venir · aujourd’hui à 21:00 » ; `null` si l'instant est passé. */
        fun label(context: Context, instant: Instant): String? {
            val locale = EpisodeDates.locale(context)
            val (text, values) = parts(instant, ZonedDateTime.now(), locale) ?: return null
            return context.getString(text, *values.toTypedArray())
        }

        internal fun parts(instant: Instant, now: ZonedDateTime, locale: Locale): Pair<Int, List<String>>? {
            if (!instant.isAfter(now.toInstant())) return null
            val at = instant.atZone(now.zone)
            val time = at.format(DateTimeFormatter.ofPattern(if (locale.language == "fr") "HH:mm" else "hh:mm a", locale))
            return when (at.toLocalDate()) {
                now.toLocalDate() -> R.string.airing_today to listOf(time)
                now.toLocalDate().plusDays(1) -> R.string.airing_tomorrow to listOf(time)
                else -> R.string.airing_at to listOf(EpisodeDates.format(at.toLocalDate(), locale), time)
            }
        }
    }
}
