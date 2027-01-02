package com.movix.tv.ui.explore

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.tv.material3.Text
import com.movix.tv.R
import com.movix.tv.data.explore.DiscoverFilter
import com.movix.tv.data.explore.ProviderRow
import com.movix.tv.data.tmdb.MediaItem
import com.movix.tv.data.tmdb.MediaType
import com.movix.tv.data.tmdb.RowRegistry
import com.movix.tv.data.tmdb.TmdbImage
import com.movix.tv.ui.components.Loading
import com.movix.tv.ui.components.LocalTitleMenu
import com.movix.tv.ui.components.MovixIcons
import com.movix.tv.ui.components.PillButton
import com.movix.tv.ui.components.PosterCard
import com.movix.tv.ui.components.rememberAgeLimit
import com.movix.tv.ui.home.ContentStart
import com.movix.tv.ui.home.SeeAllCard
import com.movix.tv.ui.home.genreLabel
import com.movix.tv.ui.theme.MovixType
import com.movix.tv.ui.theme.appLanguage

/** Mêmes noms que les rangées de l'accueil. */
private val NAMES = mapOf("trending" to "tendances", "tv" to "series-recentes", "movie" to "films-recents", "best" to "animes-mieux-notes")

@Composable
private fun ProviderRow.title(): String =
    NAMES[id]?.let { RowRegistry.find(it) }?.titleIn(appLanguage()) ?: id.toIntOrNull()?.let(::genreLabel)?.let { stringResource(it) }.orEmpty()

/** Page d'une plateforme : tout le catalogue de films ou de séries, puis les rangées du site. */
@Composable
fun ProviderScreen(id: Int, name: String, openedAt: Long, onOpen: (MediaItem) -> Unit, onDiscover: (DiscoverFilter) -> Unit, modifier: Modifier = Modifier) {
    val limit = rememberAgeLimit()
    val load = rememberLoad("provider", id, openedAt, limit) { providerPage(id) }
    val rows = load.value
    val focus = rememberReturnFocus()
    val card = rememberCardFocus(!rows.isNullOrEmpty(), focus, "movie")
    val menu = LocalTitleMenu.current
    fun open(type: MediaType, genre: Int? = null) = onDiscover(DiscoverFilter(type, setOfNotNull(genre), provider = id))
    LazyColumn(modifier, contentPadding = PaddingValues(bottom = 60.dp)) {
        item(key = "title") { PageTitle(name) }
        item(key = "types") {
            Strip(10.dp) {
                items(MediaType.entries, key = { it }) { type ->
                    val movie = type == MediaType.MOVIE
                    PillButton(
                        stringResource(if (movie) R.string.nav_movies else R.string.nav_series), { open(type) }, focus.at(type.path, default = movie),
                        icon = if (movie) MovixIcons.Film else MovixIcons.Tv,
                    )
                }
            }
        }
        when {
            load.failed -> item(key = "failed") { Failed(R.string.error_title, { runCatching { focus.first.requestFocus() }; load.retry() }, focus.at("retry")) }
            rows == null -> item(key = "loading") { Loading() }
            rows.isEmpty() -> item(key = "empty") { Note(stringResource(if (limit != null && limit > 0) R.string.age_grid_empty else R.string.grid_empty)) }
            else -> items(rows, key = { it.id }, contentType = { "row" }) { row ->
                Column {
                    Text(row.title(), style = MovixType.Row, maxLines = 1, modifier = Modifier.padding(start = ContentStart, top = 14.dp, bottom = 10.dp))
                    Strip(18.dp) {
                        items(row.items, key = { it.key }) { item ->
                            val at = "${row.id}:${item.key}"
                            PosterCard(
                                TmdbImage.poster(item.posterPath), { onOpen(item) }, {},
                                if (row == rows.first() && item == row.items.first()) card(at) else focus.at(at),
                                onHold = { menu(item) }, title = item.title,
                            )
                        }
                        // La suite d'une rangée est un filtre ; les tendances n'en ont pas.
                        if (row.id != "trending") item(key = "more") {
                            SeeAllCard({ open(row.items.first().type, row.id.toIntOrNull()) }, {}, focus.at("${row.id}:more"))
                        }
                    }
                }
            }
        }
    }
}
