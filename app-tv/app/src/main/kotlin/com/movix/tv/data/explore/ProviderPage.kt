package com.movix.tv.data.explore

import com.movix.tv.data.tmdb.MediaItem
import com.movix.tv.data.tmdb.MediaType

/** Rangée d'une plateforme ; [id] : `trending`, `tv`, `movie`, `best`, ou le numéro d'un genre. */
class ProviderRow(val id: String, val items: List<MediaItem>)

/** Page d'une plateforme : mêmes règles et mêmes rangées que le site (`ProviderContent.tsx`). Cas communs : `tests/fixtures/plateforme.json`. */
object ProviderPage {
    class Title(val item: MediaItem, val genres: List<Int>, val popularity: Double)

    const val PAGES = 3
    private const val LEAST = 4
    private const val LONGEST = 15
    private const val MOST_GENRES = 8
    private const val MOST_ROWS = 10
    private val CHINESE = Regex("[\\u4e00-\\u9fff]")

    fun rows(titles: List<Title>): List<ProviderRow> {
        // Titre resté en chinois : TMDB n'a pas de traduction.
        val all = titles.filter { it.item.posterPath != null && it.item.overview.isNotEmpty() && !CHINESE.containsMatchIn(it.item.title) }
            .distinctBy { it.item.key }.sortedByDescending { it.popularity }
        if (all.isEmpty()) return emptyList()
        fun row(id: String, list: List<Title>) = ProviderRow(id, list.take(LONGEST).map { it.item })
        fun recent(type: MediaType) = row(type.path, all.filter { it.item.type == type && !it.item.date.isNullOrEmpty() }.sortedByDescending { it.item.date })
        val genres = all.flatMap { it.genres }.distinct().sorted().map { g -> row("$g", all.filter { g in it.genres }) }
            .filter { it.items.size >= LEAST }.sortedByDescending { it.items.size }.take(MOST_GENRES)
        val wanted = listOf(recent(MediaType.TV), recent(MediaType.MOVIE)) + genres + row("best", all.sortedByDescending { it.item.rating ?: 0.0 })
        // Un titre n'est que dans une rangée, la première qui le veut ; les tendances, elles, montrent toujours les leurs.
        val used = HashSet<Int>()
        val rows = wanted.filter { it.items.size >= LEAST }.map { r -> ProviderRow(r.id, r.items.filter { used.add(it.id) }) }
            .filter { it.items.size >= LEAST }.take(MOST_ROWS)
        return listOf(ProviderRow("trending", all.take(10).map { it.item })) + rows
    }
}
