package com.movix.tv.ui.explore

import android.content.Context
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.tv.material3.Text
import com.movix.tv.R
import com.movix.tv.container
import com.movix.tv.data.explore.SoonState
import com.movix.tv.data.explore.UhdPage
import com.movix.tv.data.explore.UhdQuality
import com.movix.tv.data.explore.UhdRow
import com.movix.tv.data.tmdb.MediaItem
import com.movix.tv.data.tmdb.MediaType
import com.movix.tv.data.tmdb.TmdbImage
import com.movix.tv.ui.components.Loading
import com.movix.tv.ui.components.LocalTitleMenu
import com.movix.tv.ui.components.PosterCard
import com.movix.tv.ui.components.TabPill
import com.movix.tv.ui.components.TopMark
import com.movix.tv.ui.components.lengthText
import com.movix.tv.ui.components.rememberAgeLimit
import com.movix.tv.ui.home.ContentStart
import com.movix.tv.ui.theme.MovixColors
import com.movix.tv.ui.theme.MovixType
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Le serveur relit sa liste au plus une fois par minute. */
private const val REFRESH_MS = 60_000L

@Composable
private fun UhdQuality.name(): String = label ?: stringResource(if (this == UhdQuality.ALL) R.string.calendar_all else R.string.uhd_other)

/** « Films en 4K » ; « Tout » et « Autres » ne se disent pas « en … ». */
@Composable
private fun UhdQuality.say(text: Int, plain: Int): String = label?.let { stringResource(text, it) } ?: stringResource(plain)

private fun soonText(context: Context, state: SoonState?): String = when (state?.unit) {
    null, SoonState.Unit.READY -> context.getString(R.string.uhd_ready)
    SoonState.Unit.WAITING -> context.getString(R.string.uhd_waiting)
    SoonState.Unit.WORKING -> context.getString(R.string.uhd_working)
    SoonState.Unit.MINUTE, SoonState.Unit.TIME -> context.getString(R.string.uhd_ready_in, lengthText(context, MediaType.MOVIE, 0, state.count))
    SoonState.Unit.DAYS -> context.getString(R.string.uhd_ready_days, state.count)
}

/** Page 4K du site, sans sa grande image : ce qui se regarde avec notre source, puis ce qui arrive. */
@Composable
fun UhdScreen(openedAt: Long, onOpen: (MediaItem) -> Unit, modifier: Modifier = Modifier) {
    val explore = LocalContext.current.container.explore
    var quality by rememberSaveable { mutableStateOf(UhdQuality.UHD) }
    val limit = rememberAgeLimit()
    val load = rememberLoad("uhd", openedAt, quality, limit) { uhdPage(quality) }
    val page = load.value
    var qualities by remember { mutableStateOf(page?.board?.qualities.orEmpty()) }
    val focus = rememberReturnFocus(ready = page != null || load.failed)
    LaunchedEffect(page) {
        if (page == null) return@LaunchedEffect
        qualities = page.board.qualities
        while (page.soon.items.isNotEmpty()) {
            delay(REFRESH_MS)
            try {
                page.refresh(explore.uhdBoard(quality))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                android.util.Log.w("MovixExplore", "4K : $e")
            }
        }
    }
    val shown = page?.board?.quality ?: quality
    val first = page?.let { p -> listOf(p.movies, p.series, p.soon).firstOrNull { it.items.isNotEmpty() } }
    LazyColumn(modifier, contentPadding = PaddingValues(bottom = 60.dp)) {
        item(key = "title") { PageTitle(shown.say(R.string.uhd_in, if (shown == UhdQuality.ALL) R.string.uhd_in_all else R.string.uhd_in_other)) }
        if (qualities.size > 1) {
            item(key = "filter") {
                Strip(6.dp, inset = ContentStart - 12.dp) {
                    items(qualities, key = { it }) { q ->
                        TabPill(q.name(), q == quality, { quality = q }, modifier = focus.at("$q", default = page != null && first == null && q == quality))
                    }
                }
            }
        }
        when {
            load.failed -> item(key = "failed") { Failed(R.string.sagas_error, focus.again(load.retry), focus.at("retry", default = true), movix = true) }
            page == null -> item(key = "loading") { Loading() }
            first == null -> item(key = "empty") { Note(if (limit != null && limit > 0) stringResource(R.string.age_grid_empty) else shown.say(R.string.uhd_empty, R.string.uhd_empty_plain)) }
            else -> {
                item(key = "movies:$shown") { Titles(page.movies, shown.say(R.string.uhd_movies, R.string.nav_movies), shown, focus, "m", page.movies == first, onOpen) }
                item(key = "series:$shown") { Titles(page.series, shown.say(R.string.uhd_series, R.string.nav_series), shown, focus, "s", page.series == first, onOpen) }
                item(key = "soon:$shown") {
                    Titles(page.soon, shown.say(R.string.uhd_soon, R.string.uhd_soon_plain), shown, focus, "b", page.soon == first, onOpen, page, shown.say(R.string.uhd_hint, R.string.uhd_hint_plain))
                }
                item(key = "note") {
                    val note = when (shown) { UhdQuality.UHD -> R.string.uhd_note_4k; UhdQuality.OTHER -> R.string.uhd_note_other; else -> R.string.uhd_note }
                    Text(stringResource(note), style = MovixType.Meta, modifier = Modifier.padding(start = ContentStart, end = ContentStart, top = 18.dp))
                }
            }
        }
    }
}

/** Les affiches suivantes arrivent quand on approche du bout ; [soon] : la page, pour dire où en est chaque titre. */
@Composable
private fun Titles(row: UhdRow, title: String, quality: UhdQuality, focus: ReturnFocus, id: String, opening: Boolean, onOpen: (MediaItem) -> Unit, soon: UhdPage? = null, note: String? = null) {
    val context = LocalContext.current
    val menu = LocalTitleMenu.current
    val scope = rememberCoroutineScope()
    if (row.items.isEmpty()) return
    val bests = remember(row) { if (quality.label == null) row.titles.associate { it.item.key to it.best } else emptyMap() }
    fun near(n: Int) {
        if (n >= row.items.size - 10 && row.next < row.titles.size) scope.launch { runCatching { context.container.explore.more(row) } }
    }
    Column {
        Row(Modifier.padding(start = ContentStart, end = 48.dp, top = 14.dp, bottom = 10.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            Text(title, style = MovixType.Row, maxLines = 1, modifier = Modifier.alignByBaseline())
            if (note != null) Text(note, style = MovixType.Meta, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.alignByBaseline())
        }
        Strip(18.dp) {
            itemsIndexed(row.items, key = { _, i -> i.key }) { n, item ->
                val best = bests[item.key]
                val mark: (@Composable BoxScope.() -> Unit)? = best?.let { b -> { if (b == "4K") TopMark(b, MovixColors.Text, MovixColors.Ink) else TopMark(b) } }
                Column(Modifier.width(92.dp)) {
                    PosterCard(
                        TmdbImage.poster(item.posterPath), { onOpen(item) }, { near(n) }, focus.at("$id:${item.key}", default = opening && n == 0),
                        onHold = { menu(item) }, title = item.title, corner = mark,
                    )
                    if (soon != null) {
                        Text(item.title, style = MovixType.CardTitle, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 9.dp))
                        Text(soonText(context, soon.states[item.key]), style = MovixType.CardSub, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
            }
        }
    }
}
