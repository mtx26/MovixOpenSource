package com.movix.tv.ui.library

import android.content.Context
import android.text.format.DateFormat
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.tv.material3.Text
import com.movix.tv.R
import com.movix.tv.container
import com.movix.tv.data.explore.MovieRelease
import com.movix.tv.data.explore.PendingAlert
import com.movix.tv.data.explore.ReleaseAlerts
import com.movix.tv.data.local.ShelfEntry
import com.movix.tv.data.tmdb.MediaItem
import com.movix.tv.data.tmdb.TmdbImage
import com.movix.tv.ui.components.HoldAction
import com.movix.tv.ui.components.HoldMenu
import com.movix.tv.ui.components.MovixIcons
import com.movix.tv.ui.components.PosterCard
import com.movix.tv.ui.components.TopMark
import com.movix.tv.ui.home.PosterCells
import com.movix.tv.ui.profiles.ProfileIcons
import com.movix.tv.ui.profiles.tryFocus
import com.movix.tv.ui.theme.MovixColors
import com.movix.tv.ui.theme.MovixType
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

internal val PendingAlert.titleKey: String get() = ShelfEntry(titleId, type.path, title, null).key

/** « S3 É1 », « Tous les nouveaux épisodes » ou « Sortie au cinéma ». */
private fun awaited(context: Context, a: PendingAlert): String = when {
    a.release != null -> context.getString(if (a.release == MovieRelease.CINEMA) R.string.alert_cinema else R.string.alert_home)
    a.wholeShow || a.season == null || a.episode == null -> context.getString(R.string.alert_show_all)
    else -> context.getString(R.string.player_episode_short, a.season, a.episode)
}

/** « sort le lun. 11 janv. » : tient sous une affiche. */
private fun outOnShort(context: Context, a: PendingAlert): String {
    val day = a.airDate ?: return context.getString(R.string.alert_date_unknown)
    val locale = context.resources.configuration.locales[0]
    return context.getString(R.string.alert_on, LocalDate.parse(day).format(DateTimeFormatter.ofPattern(DateFormat.getBestDateTimePattern(locale, "EEEdMMM"), locale)))
}

private fun reminder(context: Context, days: Int): String = when (days) {
    0 -> context.getString(R.string.alert_same_day)
    1 -> context.getString(R.string.alert_day_before)
    else -> context.getString(R.string.alert_days_before, days)
}

/** « Mes alertes » : OK ouvre le menu d'une alerte (fiche, rappel, suppression). [onLast] : la dernière va être supprimée, la grille avec elle. */
@Composable
internal fun AlertGrid(alerts: List<PendingAlert>, filled: Map<String, ShelfEntry>, onOpen: (MediaItem) -> Unit, onLast: (PendingAlert) -> Unit) {
    val context = LocalContext.current
    val container = context.container
    val today = LocalDate.now()
    var asked by remember { mutableStateOf<PendingAlert?>(null) }
    // Carte à reprendre : celle de la fiche ouverte, ou la voisine d'une alerte supprimée.
    var target by rememberSaveable { mutableStateOf<String?>(null) }
    var removed by remember { mutableStateOf<String?>(null) }
    val card = remember { FocusRequester() }
    val window = LocalWindowInfo.current
    fun entry(a: PendingAlert) = filled[a.titleKey] ?: ShelfEntry(a.titleId, a.type.path, a.title, null)
    LazyVerticalGrid(
        columns = PosterCells,
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(top = 22.dp, bottom = 60.dp, start = 12.dp, end = 48.dp),
        horizontalArrangement = Arrangement.spacedBy(22.dp),
        verticalArrangement = Arrangement.spacedBy(22.dp),
    ) {
        items(alerts, key = { it.id }) { a ->
            val e = entry(a)
            Column(Modifier.width(92.dp)) {
                PosterCard(
                    TmdbImage.poster(e.poster), { asked = a }, {},
                    if (a.id == target) Modifier.focusRequester(card) else Modifier,
                    title = e.title,
                    corner = a.daysUntil(today)?.let { days ->
                        {
                            when {
                                days < 0 -> TopMark(stringResource(R.string.alert_released))
                                days == 0 -> TopMark(stringResource(R.string.calendar_today), MovixColors.Red)
                                days == 1 -> TopMark(stringResource(R.string.alert_tomorrow_mark), MovixColors.Text, MovixColors.Ink)
                                else -> TopMark(stringResource(R.string.alert_in_days, days))
                            }
                        }
                    },
                )
                Text(e.title, style = MovixType.CardTitle, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 9.dp))
                Text(awaited(context, a), style = MovixType.CardSub, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(outOnShort(context, a).replaceFirstChar { it.uppercase() }, style = MovixType.CardSub, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    Image(rememberVectorPainter(MovixIcons.Bell), null, Modifier.size(11.dp), colorFilter = ColorFilter.tint(MovixColors.Muted))
                    Text(reminder(context, a.daysBefore), style = MovixType.CardSub, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
        }
    }
    // Retour d'une fiche ouverte d'ici.
    LaunchedEffect(Unit) {
        if (target == null) return@LaunchedEffect
        delay(64)
        card.tryFocus()
    }
    // Alerte supprimée : sa voisine prend la sélection.
    LaunchedEffect(alerts) {
        if (removed == null || alerts.any { it.id == removed }) return@LaunchedEffect
        removed = null
        snapshotFlow { window.isWindowFocused }.first { it }
        delay(32)
        card.tryFocus()
    }
    asked?.let { a ->
        val e = entry(a)
        val backdrop by produceState<String?>(null, a.titleKey) { value = runCatching { container.catalog.info(a.type, a.titleId).item.backdropPath }.getOrNull() }
        fun edit(days: Int?) = container.appScope.launch { container.store.update(ReleaseAlerts.keyOf(a.id)) { ReleaseAlerts.edit(it, a.id, days) } }
        HoldMenu(
            title = e.title,
            subtitle = "${awaited(context, a)} · ${outOnShort(context, a)}",
            imageUrl = TmdbImage.landscape(backdrop) ?: TmdbImage.poster(e.poster).orEmpty(),
            actions = listOf(HoldAction(MovixIcons.Info, stringResource(R.string.action_open)) { target = a.id; e.toMediaItem()?.let(onOpen) }) +
                listOf(0, 1, 7).map { days -> HoldAction(if (days == a.daysBefore) MovixIcons.Check else MovixIcons.Bell, reminder(context, days)) { edit(days) } } +
                HoldAction(ProfileIcons.Trash, stringResource(R.string.alert_remove)) {
                    val at = alerts.indexOfFirst { it.id == a.id }
                    target = (alerts.getOrNull(at + 1) ?: alerts.getOrNull(at - 1))?.id
                    removed = a.id
                    if (alerts.size == 1) onLast(a)
                    edit(null)
                },
            onClose = { asked = null },
        )
    }
}
