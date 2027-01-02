package com.movix.tv.data.explore

import com.movix.tv.data.age.AgeLimitUnknownException
import com.movix.tv.data.age.TitleRef
import com.movix.tv.data.explore.CalendarEvent.Kind
import com.movix.tv.data.local.Shelf
import com.movix.tv.data.local.ShelfEntry
import com.movix.tv.data.local.Shelves
import com.movix.tv.data.movix.MovixApi
import com.movix.tv.data.tmdb.CatalogRepository
import com.movix.tv.data.tmdb.MediaItem
import com.movix.tv.data.tmdb.PLACEHOLDER_EPISODE
import com.movix.tv.data.tmdb.MediaType
import com.movix.tv.data.tmdb.TmdbApi
import com.movix.tv.data.tmdb.TmdbItem
import com.movix.tv.data.tmdb.RowRegistry
import com.movix.tv.data.tmdb.TmdbProvider
import com.movix.tv.data.tmdb.toMediaItem
import java.io.IOException
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.Locale
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject

/** [films] : dans l'ordre de sortie. */
data class Saga(val id: Int, val name: String, val overview: String, val poster: String?, val backdrop: String?, val films: List<MediaItem>) {
    val entry get() = ShelfEntry(id, "collection", name, poster)
    fun progress(values: Map<String, String>) = Explore.sagaProgress(films.map { it.id to it.date }, values, Explore.day(Instant.now()))
}

/** Sorties de [from] à [to], à fondre avec [Explore.calendar] ; [titles] : par `MediaItem.key` ; [partial] : une source n'a pas répondu. */
class Releases(val from: String, val to: String, val lists: List<List<CalendarEvent>>, val titles: Map<String, MediaItem>, val partial: Boolean)

/** Épisodes retenus par saison. */
private const val MAX_EPISODES = 12

/** Films d'« À voir » lus, comme sur le site. */
private const val MAX_FILMS = 100

/** Sorties d'animés annoncées (`/anime/planning`) ; sans fiche TMDB, une sortie ne mène nulle part. */
@Serializable
internal class AnimePlanning(private val entries: List<Entry> = emptyList()) {
    @Serializable
    class Entry(
        val day: String,
        val name: String = "",
        val lang: String = "",
        val releaseAt: Long? = null,
        val label: String = "",
        val state: String = "",
        val estimated: Boolean = false,
        val tmdb: Title? = null,
        val posterPath: String? = null,
    )

    @Serializable
    class Title(val type: String, val id: Int)

    fun events(from: String, to: String, zone: ZoneId = ZoneId.systemDefault()): List<Pair<CalendarEvent, MediaItem>> = entries.mapNotNull { e ->
        val type = MediaType.entries.firstOrNull { it.path == e.tmdb?.type } ?: return@mapNotNull null
        val (day, time) = Explore.animeReleaseAt(e.day, e.releaseAt, from, to, zone) ?: return@mapNotNull null
        val item = card(e.tmdb!!.id, type, e.name, e.posterPath)
        CalendarEvent(day, type, item.id, Kind.ANIME, false, anime = AnimeRelease(time, e.label, e.lang.uppercase(Locale.ROOT), e.state == "delayed", e.estimated)) to item
    }
}

enum class TopKind(val path: String) { MOVIES("movies"), TV("tv"), ANIME("anime") }
/** Ordre du classement : spectateurs uniques, heures visionnées, vues. */
enum class TopSort(val path: String) { VIEWERS("viewers"), HOURS("hours"), SESSIONS("sessions") }
enum class TopPeriod(val path: String) { DAY("day"), WEEK("week"), MONTH("month"), YEAR("year"), ALL("all") }

/** Données d'« Explorer », lues sur TMDB et la Main API ; un titre refusé par la limite d'âge n'en sort jamais. */
class ExploreRepository(private val api: TmdbApi, private val catalog: CatalogRepository, private val movix: MovixApi, private val json: Json) {
    private suspend fun allowed(items: List<MediaItem>): List<MediaItem> =
        catalog.allowedOnly(items, catalog.resolveAgeLimit() ?: throw AgeLimitUnknownException()) { TitleRef(it.type, it.id, it.adult) }

    suspend fun saga(id: Int): Saga {
        val c = api.collection(id)
        if (Found.sagaAdult(c.parts)) throw IOException("saga refusée")
        val films = Explore.sagaOrder(c.parts) { it.releaseDate }.mapNotNull { it.toMediaItem(MediaType.MOVIE) }
        return Saga(id, c.name.orEmpty(), c.overview.orEmpty(), c.posterPath, c.backdropPath, allowed(films))
    }

    /** Volet permis qui suit le film [film] dans la saga [id]. */
    suspend fun nextVolume(id: Int, film: Int): MediaItem? {
        val films = saga(id).films
        val next = Explore.sagaNext(films.map { it.id to it.date }, film, LocalDate.now().toString())
        return films.firstOrNull { it.id == next }
    }

    /** Complément de la recherche : en panne ou trop lent, il manque seulement sa rangée. */
    suspend fun search(query: String): Extras = coroutineScope {
        val sagas = async {
            orNone { each(Found.sagaIds(api.list("/search/collection", mapOf("query" to query)).results), 4) { saga(it) }.filter { s -> Found.sagaShown(s.films.map { it.posterPath }) } }
        }
        val people = async { orNone { Found.people(query, api.searchPeople(query)) } }
        Extras(sagas.await(), people.await())
    }

    private suspend fun <T> orNone(work: suspend () -> List<T>): List<T> = try {
        withTimeoutOrNull(SEARCH_TIMEOUT_MS) { work() }.orEmpty()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        android.util.Log.w("MovixExplore", "recherche : $e")
        emptyList()
    }

    /** Durée de chaque film, en minutes ; un film injoignable ou sans durée n'y est pas. */
    suspend fun sagaRuntimes(films: List<MediaItem>): Map<Int, Int> =
        each(films, 5) { f -> f.id to (catalog.info(MediaType.MOVIE, f.id).runtime ?: 0) }.filter { it.second > 0 }.toMap()

    suspend fun sagas(count: Int = RowRegistry.sagas.size): List<Saga> {
        val found = each(RowRegistry.sagas.take(count), 8) { saga(it) }
        if (found.isEmpty()) throw IOException("aucune saga")
        return found.filter { it.films.isNotEmpty() }
    }

    /** Les plus connues d'abord. */
    suspend fun providers(type: MediaType = MediaType.MOVIE): List<TmdbProvider> = api.providers(type).sortedBy { it.rank }.take(24)

    /** Plateformes de l'accueil, dans l'ordre de la liste commune. */
    suspend fun homeProviders(): List<TmdbProvider> {
        val found = api.providers(MediaType.MOVIE).associateBy { it.id }
        return RowRegistry.providers.mapNotNull { found[it] }
    }

    /** Trois premières pages de films et de séries, permises au profil ; une page en panne est laissée de côté. */
    suspend fun providerPage(provider: Int): List<ProviderRow> = coroutineScope {
        val pages = MediaType.entries.flatMap { type ->
            val spec = DiscoverFilter(type, provider = provider).spec()
            (1..ProviderPage.PAGES).map { page ->
                async { extra { api.list(spec.path, spec.params(), page).results.mapNotNull { r -> r.toMediaItem(type)?.let { ProviderPage.Title(it, r.genreIds, r.popularity) } } } }
            }
        }.awaitAll()
        if (pages.all { it == null }) throw IOException("plateforme $provider illisible")
        val titles = pages.filterNotNull().flatten()
        val ok = allowed(titles.map { it.item }).mapTo(HashSet()) { it.key }
        ProviderPage.rows(titles.filter { it.item.key in ok })
    }

    /** Ce que regardent les membres de Movix. */
    suspend fun topTen(kind: TopKind, period: TopPeriod, sort: TopSort): List<MediaItem> {
        val body = movix.getSource("api/top10/${kind.path}", mapOf("period" to period.path, "algo" to sort.path))?.body ?: throw IOException("Top 10 absent")
        return allowed(json.decodeFromString<TopTen>(body).top10.mapNotNull { it.toMediaItem(if (kind == TopKind.MOVIES) MediaType.MOVIE else MediaType.TV) })
    }

    suspend fun uhdBoard(quality: UhdQuality): UhdBoard {
        val lang = if (api.language().startsWith("fr")) "fr" else "en"
        val body = movix.getSource("api/vodix/4k", mapOf("quality" to quality.id, "lang" to lang))?.body?.ifEmpty { null } ?: throw IOException("liste 4K absente")
        return UhdBoard.of(json.parseToJsonElement(body).jsonObject)
    }

    suspend fun uhdPage(quality: UhdQuality): UhdPage = UhdPage(uhdBoard(quality)).also { page ->
        coroutineScope { listOf(page.movies, page.series, page.soon).map { async { more(it) } }.awaitAll() }
    }

    suspend fun more(row: UhdRow) = row.more { allowed(it) }

    /** Trente prochains jours : épisodes suivis, cinéma, plateformes, nouvelles séries, épisodes du moment, animés. */
    suspend fun releases(values: Map<String, String>, hidden: Map<String, String>, now: Instant = Instant.now()): Releases = coroutineScope {
        val from = Explore.day(now)
        val to = Explore.day(now + Duration.ofDays(Explore.CALENDAR_DAYS))
        val movies = mapOf("region" to Explore.region(api.language()), "release_date.gte" to from, "release_date.lte" to to)
        // Une source en panne ne retire que ses lignes ; la page le dit.
        val airing = async { extra { upcoming(airing(from, to), from, to, mine = false) } }
        val anime = async { extra { animes(from, to, now) } }
        val mine = async { upcoming(Explore.followedShows(values, hidden), from, to, mine = true) + alerted(Explore.alertEvents(values).filter { it.day in from..to }) +
                awaited(Shelves.entries(values, Shelf.WATCHLIST).filter { it.type == MediaType.MOVIE.path }.take(MAX_FILMS).map { it.id }, from, to) }
        val own = OwnDates.events(values[OwnDates.KEY], from, to)
        val all = try {
            coroutineScope {
                listOf(
                    async { released(MediaType.MOVIE, movies + ("with_release_type" to "3|2"), Kind.CINEMA, 3) },
                    async { released(MediaType.MOVIE, movies + ("with_release_type" to "4|5"), Kind.DIGITAL, 2) },
                    async { released(MediaType.TV, mapOf("first_air_date.gte" to from, "first_air_date.lte" to to, "without_genres" to Explore.NEW_SHOW_GENRES_EXCLUDED.joinToString(",")), Kind.SERIES, 2) },
                ).awaitAll()
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // Les épisodes suivis suffisent ; sans eux non plus, la page le dit.
            if (mine.await().isEmpty() && own.isEmpty()) throw e
            null
        }
        val followed = Shelves.entries(values, Shelf.WATCHLIST).mapTo(HashSet()) { it.key }
        val lists = listOf(mine.await()) + (all.orEmpty() + listOf(airing.await().orEmpty(), anime.await().orEmpty())).map { l -> l.map { (e, item) -> e.copy(mine = item.key in followed) to item } }
        val ok = allowed(lists.flatten().map { it.second }.distinctBy { it.key }).associateBy { it.key }
        // Sans fiche liée, rien à vérifier : c'est le texte du profil.
        val linked = allowed(own.filter { it.id != 0 }.map { MediaItem(it.id, it.type, it.own!!.title, it.own.poster, null, "", null, null) }.distinctBy { it.key }).mapTo(HashSet()) { it.key }
        val noted = own.filter { it.id == 0 || "${it.type.path}:${it.id}" in linked }
        Releases(from, to, listOf(noted) + lists.map { l -> l.filter { it.second.key in ok }.map { it.first } }, ok, partial = all == null || airing.await() == null || anime.await() == null)
    }

    /** Prochains épisodes de [shows] ; une série illisible est ignorée. */
    private suspend fun upcoming(shows: List<Int>, from: String, to: String, mine: Boolean): List<Pair<CalendarEvent, MediaItem>> = each(shows, 6) { id ->
        val show = catalog.info(MediaType.TV, id)
        val last = show.seasonNumbers.filter { show.episodeCounts[it] != 0 }.maxOrNull()
        if (show.ended || last == null || (!mine && !Explore.readable(show.item.title))) return@each emptyList()
        // La prochaine saison existe souvent sans épisode daté : l'avant-dernière peut être en cours.
        each(listOf(last, last - 1).filter { it > 0 }, 2) { n ->
            // Une quotidienne remplirait la page.
            api.season(id, n).episodes.filter { it.airDate != null && it.airDate in from..to }.take(MAX_EPISODES).map { n to it }
        }.flatten()
            .map { (n, e) -> CalendarEvent(e.airDate!!, MediaType.TV, show.item.id, Kind.EPISODE, mine, n, e.episodeNumber, name = e.name?.takeUnless { it.isBlank() || PLACEHOLDER_EPISODE.matches(it.trim()) }) to show.item }
    }.flatten()

    private suspend fun <T> extra(work: suspend () -> List<T>): List<T>? = try {
        work()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        android.util.Log.w("MovixExplore", "partie en panne : $e")
        null
    }

    /** Séries du moment, même non suivies : TMDB ne cherche que les séries, pas leurs épisodes. */
    private suspend fun airing(from: String, to: String): List<Int> = coroutineScope {
        val dates = mapOf("air_date.gte" to from, "air_date.lte" to to, "without_genres" to Explore.AIRING_GENRES_EXCLUDED.joinToString(","))
        fun list(path: String, pages: Int, params: Map<String, String>) = async { (1..pages).flatMap { api.list(path, params, it).results } }
        val today = list("/tv/airing_today", 1, mapOf("region" to Explore.region(api.language())))
        val week = list("/tv/on_the_air", 1, mapOf("region" to Explore.region(api.language())))
        val popular = list("/discover/tv", 2, dates + ("sort_by" to "popularity.desc"))
        val known = list("/discover/tv", 2, dates + ("sort_by" to "vote_count.desc"))
        Explore.airingShows(today.await(), week.await(), popular.await(), known.await())
    }

    /** Planning d'anime-sama ; il range chaque sortie au jour de la France, d'où un jour de marge. */
    private suspend fun animes(from: String, to: String, now: Instant): List<Pair<CalendarEvent, MediaItem>> {
        val dates = mapOf("from" to Explore.day(now - Duration.ofDays(1)), "to" to Explore.day(now + Duration.ofDays(Explore.CALENDAR_DAYS + 1)))
        val body = movix.getSource("anime/planning", dates)?.body ?: throw IOException("planning absent")
        return json.decodeFromString<AnimePlanning>(body).events(from, to)
    }

    /** Films d'« À voir » qui sortent, même peu connus : la liste des sorties n'a que les plus populaires. */
    private suspend fun awaited(films: List<Int>, from: String, to: String): List<Pair<CalendarEvent, MediaItem>> = each(films, 6) { id ->
        val film = catalog.info(MediaType.MOVIE, id)
        listOf(MovieRelease.CINEMA to Kind.CINEMA, MovieRelease.HOME to Kind.DIGITAL).mapNotNull { (release, kind) ->
            film.releases[release]?.takeIf { it in from..to }?.let { CalendarEvent(it, MediaType.MOVIE, id, kind, true) to film.item }
        }
    }.flatten()

    private suspend fun alerted(events: List<CalendarEvent>): List<Pair<CalendarEvent, MediaItem>> = each(events, 6) { it to catalog.info(it.type, it.id).item }

    private suspend fun released(type: MediaType, params: Map<String, String>, kind: Kind, pages: Int): List<Pair<CalendarEvent, MediaItem>> {
        val out = ArrayList<Pair<CalendarEvent, MediaItem>>()
        for (page in 1..pages) {
            val found = api.list("/discover/${type.path}", params + ("sort_by" to "popularity.desc"), page)
            found.results.forEach { raw ->
                val day = raw.day ?: return@forEach
                val item = raw.toMediaItem(type)?.takeIf { it.posterPath != null && Explore.readable(it.title) } ?: return@forEach
                out += CalendarEvent(day, type, item.id, kind, false) to item
            }
            if (page >= found.totalPages) break
        }
        return out
    }

    private val TmdbItem.day: String? get() = (releaseDate ?: firstAirDate)?.ifEmpty { null }

    /** [work] sur chaque élément, [size] à la fois ; un échec est laissé de côté. */
    private suspend fun <A, B : Any> each(all: List<A>, size: Int, work: suspend (A) -> B): List<B> = all.chunked(size).flatMap { some ->
        coroutineScope {
            some.map { a ->
                async {
                    try {
                        work(a)
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        android.util.Log.w("MovixExplore", "$a illisible : $e")
                        null
                    }
                }
            }.awaitAll().filterNotNull()
        }
    }

    @Serializable
    private class TopTen(val top10: List<TopTitle> = emptyList())

    /** Nombres reçus en texte ou en nombre selon la base. */
    @Serializable
    private class TopTitle(
        val contentId: JsonPrimitive? = null,
        val title: String? = null,
        val overview: String? = null,
        val posterPath: String? = null,
        val backdropPath: String? = null,
        val voteAverage: JsonPrimitive? = null,
        val releaseDate: String? = null,
    ) {
        fun toMediaItem(type: MediaType): MediaItem? {
            val id = contentId?.content?.toIntOrNull() ?: return null
            return TmdbItem(id, title, posterPath = posterPath, backdropPath = backdropPath, overview = overview, voteAverage = voteAverage?.content?.toDoubleOrNull(), releaseDate = releaseDate).toMediaItem(type)
        }
    }

    private companion object {
        const val SEARCH_TIMEOUT_MS = 3_000L
    }
}
