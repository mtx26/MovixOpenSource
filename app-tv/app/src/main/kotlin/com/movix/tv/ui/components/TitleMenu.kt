package com.movix.tv.ui.components

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.movix.tv.R
import com.movix.tv.container
import com.movix.tv.data.local.Library
import com.movix.tv.data.local.Shelf
import com.movix.tv.data.local.ShelfEntry
import com.movix.tv.data.local.Shelves
import com.movix.tv.data.local.WatchMarks
import com.movix.tv.data.local.toShelfEntry
import com.movix.tv.data.movix.PlayRequest
import com.movix.tv.data.setMarked
import com.movix.tv.data.tmdb.MediaItem
import com.movix.tv.data.explore.Explore
import com.movix.tv.data.tmdb.MediaType
import com.movix.tv.data.tmdb.TmdbImage
import com.movix.tv.ui.player.PlayTarget
import kotlinx.coroutines.launch

/** Ouvre le menu de l'appui long d'une affiche, posé par la racine sur n'importe quel écran. */
val LocalTitleMenu = staticCompositionLocalOf { HeldOpener<MediaItem> { _, _ -> } }
/** Le même, sur une saga. */
val LocalSagaMenu = staticCompositionLocalOf { HeldOpener<ShelfEntry> { _, _ -> } }

/** [list] : la liste perso où l'affiche est montrée, le menu l'en retire. */
class HeldOpener<T>(private val open: (T, String?) -> Unit) {
    operator fun invoke(held: T, list: String? = null) = open(held, list)
}

/** À la fin du menu, depuis une liste perso. */
@Composable
private fun leaveList(entry: ShelfEntry, list: String?): List<HoldAction> {
    val container = LocalContext.current.container
    return listOfNotNull(list?.let { id ->
        HoldAction(MovixIcons.Minus, stringResource(R.string.list_remove_title)) {
            container.appScope.launch { container.store.update(Shelves.LISTS) { Shelves.toggleInList(it, id, entry) } }
        }
    })
}

/** Appui long sur une saga : elle ne se marque pas « Vu », ses films si. */
@Composable
fun SagaMenu(entry: ShelfEntry, list: String?, onOpen: () -> Unit, onLists: (ShelfEntry) -> Unit, onClose: () -> Unit) {
    val container = LocalContext.current.container
    val values by container.store.values.collectAsStateWithLifecycle()
    val listed = Shelves.has(values, Shelf.WATCHLIST, entry)
    val liked = Shelves.has(values, Shelf.FAVORITES, entry)
    fun toggle(shelf: Shelf): () -> Unit = { container.appScope.launch { container.store.update(shelf.key(entry.type)!!) { Shelves.toggle(it, entry) } } }
    HoldMenu(
        title = Explore.sagaName(entry.title),
        subtitle = stringResource(R.string.saga_badge),
        imageUrl = TmdbImage.poster(entry.poster).orEmpty(),
        actions = listOf(
            HoldAction(MovixIcons.Info, stringResource(R.string.saga_open), onClick = onOpen),
            HoldAction(if (listed) MovixIcons.MarkFull else MovixIcons.Mark, stringResource(if (listed) R.string.action_watchlist_remove else R.string.menu_watchlist_add), listed, onClick = toggle(Shelf.WATCHLIST)),
            HoldAction(if (liked) MovixIcons.HeartFull else MovixIcons.Heart, stringResource(if (liked) R.string.action_favorite_remove else R.string.menu_favorite_add), liked, onClick = toggle(Shelf.FAVORITES)),
            HoldAction(MovixIcons.ListPlus, stringResource(R.string.list_add_title)) { onLists(entry) },
        ) + leaveList(entry, list),
        onClose = onClose,
    )
}

/** Ma liste, favoris, « Vu » et listes perso : communs aux deux menus de l'appui long. [onLists] : ouvre le choix d'une liste ; [started] : titre en cours. */
@Composable
fun shelfActions(item: MediaItem, onLists: (ShelfEntry) -> Unit, started: Boolean = false): List<HoldAction> {
    val container = LocalContext.current.container
    val values by container.store.values.collectAsStateWithLifecycle()
    val listed = Shelves.has(values, Shelf.WATCHLIST, item.toShelfEntry())
    val liked = Shelves.has(values, Shelf.FAVORITES, item.toShelfEntry())
    val seen = Library.isWatched(values, item.type, item.id)
    // Une carte « Reprendre » n'a pas d'affiche : la fiche la donne, pour les listes et « Vu ».
    fun withPoster(action: suspend (MediaItem) -> Unit): () -> Unit = {
        container.appScope.launch {
            action(if (item.posterPath != null) item else runCatching { container.catalog.info(item.type, item.id).item }.getOrDefault(item))
        }
    }
    fun toggle(shelf: Shelf) = withPoster { container.store.update(shelf.key(it.type.path)!!) { raw -> Shelves.toggle(raw, it.toShelfEntry()) } }
    return listOfNotNull(
        if (!listed && (started || !WatchMarks.canWatchlist(values, item.toShelfEntry()))) null
        else HoldAction(if (listed) MovixIcons.MarkFull else MovixIcons.Mark, stringResource(if (listed) R.string.action_watchlist_remove else R.string.menu_watchlist_add), listed, onClick = toggle(Shelf.WATCHLIST)),
        HoldAction(if (liked) MovixIcons.HeartFull else MovixIcons.Heart, stringResource(if (liked) R.string.action_favorite_remove else R.string.menu_favorite_add), liked, onClick = toggle(Shelf.FAVORITES)),
        HoldAction(
            MovixIcons.Check,
            stringResource(if (seen) R.string.action_watched_remove else R.string.action_watched_add),
            seen,
            onClick = withPoster { container.setMarked(it, !seen) },
        ),
        HoldAction(MovixIcons.ListPlus, stringResource(R.string.list_add_title), onClick = withPoster { onLists(it.toShelfEntry()) }),
    )
}

/** Appui long sur une affiche. */
@Composable
fun TitleMenu(item: MediaItem, list: String?, onPlay: (PlayTarget) -> Unit, onLists: (ShelfEntry) -> Unit, onClose: () -> Unit) {
    val values by LocalContext.current.container.store.values.collectAsStateWithLifecycle()
    val tv = item.type == MediaType.TV
    val at = if (tv) Library.resumeEpisode(values, item.id) else null
    val started = if (tv) at != null else Library.progress(values, Library.movieProgressKey(item.id))?.let { !Library.isFinished(it) } == true
    val (season, episode) = at ?: (1 to 1)
    val target = PlayTarget(PlayRequest(item.type, item.id, season.takeIf { tv }, episode.takeIf { tv }), item.title, item.backdropPath)
    HoldMenu(
        title = item.title,
        subtitle = listOfNotNull(stringResource(if (tv) R.string.badge_tv else R.string.badge_movie), item.year).joinToString(" · "),
        imageUrl = TmdbImage.landscape(item.backdropPath) ?: TmdbImage.poster(item.posterPath).orEmpty(),
        actions = listOf(HoldAction(MovixIcons.Play, stringResource(if (started) R.string.action_resume else R.string.menu_play)) { onPlay(target) }) + shelfActions(item, onLists) + leaveList(item.toShelfEntry(), list),
        onClose = onClose,
    )
}
