package com.movix.tv.ui.details

import android.text.format.DateFormat
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.BringIntoViewSpec
import androidx.compose.foundation.gestures.LocalBringIntoViewSpec
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.focusRestorer
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.tv.material3.Text
import com.movix.tv.R
import com.movix.tv.container
import com.movix.tv.data.explore.Comment
import com.movix.tv.data.explore.TimeAgo
import com.movix.tv.data.tmdb.MediaItem
import com.movix.tv.ui.components.Loading
import com.movix.tv.ui.components.MovixIcons
import com.movix.tv.ui.components.rememberAgeLimit
import com.movix.tv.ui.explore.Tile
import com.movix.tv.ui.profiles.AvatarFace
import com.movix.tv.ui.profiles.avatarUrl
import com.movix.tv.ui.profiles.rememberSiteHost
import com.movix.tv.ui.profiles.tryFocus
import com.movix.tv.ui.theme.MovixColors
import com.movix.tv.ui.theme.MovixType
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay

@Composable
private fun ago(at: Long): String {
    val (unit, count) = TimeAgo.of(at)
    return when (unit) {
        TimeAgo.Unit.NOW -> stringResource(R.string.ago_now)
        TimeAgo.Unit.MINUTES -> stringResource(R.string.ago_minutes, count)
        TimeAgo.Unit.HOURS -> stringResource(R.string.ago_hours, count)
        TimeAgo.Unit.DAYS -> stringResource(R.string.ago_days, count)
        TimeAgo.Unit.DATE -> {
            val locale = LocalContext.current.resources.configuration.locales[0]
            Instant.ofEpochMilli(at).atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern(DateFormat.getBestDateTimePattern(locale, "dMMMy"), locale))
        }
    }
}

@Composable
private fun repliesText(n: Int) = if (n == 1) stringResource(R.string.comments_reply_one) else stringResource(R.string.comments_replies, n)

/** Auteur, badge et âge du message ; [strong] et [soft] : couleurs selon le focus. */
@Composable
private fun Author(c: Comment, strong: Color = MovixColors.Text, soft: Color = MovixColors.Muted) {
    val style = MovixType.CardSub.copy(fontSize = 12.sp, color = soft)
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
        AvatarFace(avatarUrl(c.avatar, rememberSiteHost()), c.author, c.author, 18.dp)
        Text(c.author, style = style.copy(color = strong, fontWeight = FontWeight.SemiBold), maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
        if (c.admin || c.vip) {
            Text(
                stringResource(if (c.admin) R.string.comments_admin else R.string.comments_vip),
                style = MovixType.Badge.copy(fontSize = 10.sp, lineHeight = 12.sp, color = strong),
                modifier = Modifier.background(strong.copy(alpha = 0.12f), RoundedCornerShape(5.dp)).padding(horizontal = 6.dp, vertical = 2.dp),
            )
        }
        Text(ago(c.at), style = style, maxLines = 1)
    }
}

@Composable
private fun Counts(c: Comment, soft: Color = MovixColors.Muted) {
    val style = MovixType.CardSub.copy(fontSize = 12.sp, color = soft)
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
        Image(rememberVectorPainter(MovixIcons.Heart), null, Modifier.size(12.dp), colorFilter = ColorFilter.tint(soft))
        Text("${c.likes}", style = style)
        if (c.replies > 0) Text(repliesText(c.replies), style = style)
    }
}

@Composable
private fun Hidden(soft: Color = MovixColors.Muted) = Row(horizontalArrangement = Arrangement.spacedBy(9.dp), verticalAlignment = Alignment.CenterVertically) {
    Image(rememberVectorPainter(MovixIcons.EyeOff), null, Modifier.size(18.dp), colorFilter = ColorFilter.tint(soft))
    Text("${stringResource(R.string.comments_spoiler)}\n${stringResource(R.string.comments_reveal)}", style = MovixType.Body.copy(fontSize = 12.5.sp, lineHeight = 17.sp, color = soft))
}

/** Dernière rangée de la fiche ; rien si personne n'a écrit. Ouvrir un spoiler le montre. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun CommentsRow(item: MediaItem, title: @Composable () -> Unit) {
    val container = LocalContext.current.container
    val values by container.store.values.collectAsStateWithLifecycle()
    val on = Comment.shown(values, rememberAgeLimit())
    val found by produceState<Pair<List<Comment>, Int>?>(null, item.key, on) {
        value = null
        if (on) value = quietly { container.comments.of(item.type, item.id) }
    }
    var open by remember { mutableStateOf<Comment?>(null) }
    val (all, total) = found?.takeIf { it.first.isNotEmpty() } ?: return
    Row(verticalAlignment = Alignment.Bottom) {
        title()
        Text("$total", style = MovixType.Meta, modifier = Modifier.padding(start = 14.dp, bottom = 10.dp))
    }
    LazyRow(
        Modifier.fillMaxWidth().focusRestorer(),
        contentPadding = PaddingValues(start = Start, end = 48.dp, top = 8.dp, bottom = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(18.dp),
    ) {
        items(all, key = { it.id }) { c ->
            Tile(310.dp, 150.dp, 7.dp, { open = c }, Modifier) {
                Column(Modifier.fillMaxSize().padding(14.dp), verticalArrangement = Arrangement.SpaceBetween) {
                    Author(c)
                    if (c.spoiler) Hidden()
                    else Text(c.text, style = MovixType.Body.copy(fontSize = 12.5.sp, lineHeight = 18.sp, color = MovixColors.Text), maxLines = 3, overflow = TextOverflow.Ellipsis)
                    Counts(c)
                }
            }
        }
    }
    // La boîte défile à son rythme, pas à celui des rangées de la fiche.
    open?.let { c -> CompositionLocalProvider(LocalBringIntoViewSpec provides Near) { Thread(c) { open = null } } }
}

@OptIn(ExperimentalFoundationApi::class)
private val Near = object : BringIntoViewSpec {}

private suspend fun <T> quietly(read: suspend () -> T): T? = try {
    read()
} catch (e: CancellationException) {
    throw e
} catch (_: Exception) {
    null
}

/** Le commentaire en entier et ses réponses ; Retour ferme. */
@Composable
private fun Thread(c: Comment, onClose: () -> Unit) {
    val api = LocalContext.current.container.comments
    var failed by remember { mutableStateOf(false) }
    val replies by produceState<List<Comment>?>(null, c.id) {
        value = if (c.replies == 0) emptyList() else quietly { api.replies(c.id) }
        failed = value == null
    }
    var revealed by remember { mutableStateOf(emptySet<Int>()) }
    val first = remember { FocusRequester() }
    Dialog(onClose, DialogProperties(usePlatformDefaultWidth = false)) {
        Box(Modifier.fillMaxSize().background(MovixColors.Ink.copy(alpha = 0.8f)), contentAlignment = Alignment.Center) {
            Column(
                Modifier.width(520.dp).heightIn(max = 468.dp).clip(RoundedCornerShape(14.dp)).background(MovixColors.Panel).verticalScroll(rememberScrollState()).padding(12.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Message(c, false, Modifier.focusRequester(first)) {}
                if (failed) Text(stringResource(R.string.comments_error), style = MovixType.Body, modifier = Modifier.padding(12.dp))
                else if (replies == null) Loading()
                if (!replies.isNullOrEmpty()) Text(repliesText(c.replies), style = MovixType.Meta.copy(fontWeight = FontWeight.SemiBold), modifier = Modifier.padding(start = 12.dp, top = 12.dp, bottom = 6.dp))
                replies.orEmpty().forEach { r -> Message(r, r.spoiler && r.id !in revealed, Modifier) { revealed = revealed + r.id } }
            }
        }
        LaunchedEffect(Unit) { delay(32); first.tryFocus() }
    }
}

/** Un message de la boîte ; un long texte passe en petit : il tient en entier à l'écran. */
@Composable
private fun Message(c: Comment, hidden: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val source = remember { MutableInteractionSource() }
    val focused by source.collectIsFocusedAsState()
    val strong = if (focused) MovixColors.Ink else MovixColors.Text
    val soft = if (focused) MovixColors.Ink.copy(alpha = 0.75f) else MovixColors.Muted
    Column(
        modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).background(if (focused) MovixColors.Text else MovixColors.Panel)
            .clickable(interactionSource = source, indication = null, onClick = onClick).padding(horizontal = 12.dp, vertical = 9.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Author(c, strong, soft)
        if (hidden) Hidden(soft)
        else Text(c.text, style = if (c.text.length > 600) MovixType.Body.copy(fontSize = 11.sp, lineHeight = 15.sp, color = strong) else MovixType.Body.copy(color = strong))
        // Une réponse n'a pas de réponses, et le serveur donne ses mentions « J'aime » : seul le commentaire ouvert les montre.
        if (c.replies > 0 || c.likes > 0) Counts(c, soft)
    }
}
