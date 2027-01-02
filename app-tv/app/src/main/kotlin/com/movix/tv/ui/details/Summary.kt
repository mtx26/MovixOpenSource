package com.movix.tv.ui.details

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.tv.material3.Text
import com.movix.tv.R
import com.movix.tv.data.tmdb.MediaItem
import com.movix.tv.ui.components.MovixIcons
import com.movix.tv.ui.profiles.tryFocus
import com.movix.tv.ui.theme.MovixColors
import com.movix.tv.ui.theme.MovixType
import kotlinx.coroutines.delay

/** Résumé sur trois lignes. OK l'ouvre en entier ; caché par l'anti-spoil ([secret]), OK le montre d'abord. */
@Composable
internal fun Summary(item: MediaItem, secret: Boolean) {
    var shown by remember(item.id) { mutableStateOf(false) }
    var open by remember(item.id) { mutableStateOf(false) }
    val source = remember { MutableInteractionSource() }
    val focused by source.collectIsFocusedAsState()
    val color = if (focused) MovixColors.Ink else MovixColors.Soft
    val hidden = secret && !shown
    // Le texte reste aligné sur le titre : le fond blanc du focus déborde autour.
    Box(
        Modifier.offset(x = (-12).dp).requiredWidth(484.dp).clip(RoundedCornerShape(10.dp)).background(if (focused) MovixColors.Text else Color.Transparent)
            .clickable(interactionSource = source, indication = null) { if (hidden) shown = true else open = true }.padding(horizontal = 12.dp, vertical = 4.dp),
    ) {
        if (hidden) Row(horizontalArrangement = Arrangement.spacedBy(9.dp), verticalAlignment = Alignment.CenterVertically) {
            Image(rememberVectorPainter(MovixIcons.EyeOff), null, Modifier.size(18.dp), colorFilter = ColorFilter.tint(color))
            Text("${stringResource(R.string.spoiler_overview)}\n${stringResource(R.string.spoiler_overview_show)}", style = MovixType.Body.copy(color = color))
        }
        else Text(item.overview, style = MovixType.Body.copy(color = color), maxLines = 3, overflow = TextOverflow.Ellipsis)
    }
    if (open) Dialog({ open = false }, DialogProperties(usePlatformDefaultWidth = false)) {
        val box = remember { FocusRequester() }
        Box(Modifier.fillMaxSize().background(MovixColors.Ink.copy(alpha = 0.8f)), contentAlignment = Alignment.Center) {
            Column(
                Modifier.width(520.dp).clip(RoundedCornerShape(14.dp)).background(MovixColors.Panel).focusRequester(box)
                    .clickable(interactionSource = null, indication = null) { open = false }.padding(28.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                Text(item.title, style = MovixType.Panel, maxLines = 2, overflow = TextOverflow.Ellipsis)
                Text(item.overview, style = if (item.overview.length > 900) MovixType.Body.copy(fontSize = 11.sp, lineHeight = 15.sp) else MovixType.Body)
            }
        }
        LaunchedEffect(Unit) { delay(32); box.tryFocus() }
    }
}
