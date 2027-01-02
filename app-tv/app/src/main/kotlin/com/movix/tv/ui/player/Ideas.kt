package com.movix.tv.ui.player

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Text
import com.movix.tv.R
import com.movix.tv.container
import com.movix.tv.data.tmdb.Details
import com.movix.tv.data.tmdb.MediaItem
import com.movix.tv.data.tmdb.TmdbImage
import com.movix.tv.ui.components.PosterCard
import com.movix.tv.ui.components.genresText
import com.movix.tv.ui.components.lengthText
import com.movix.tv.ui.components.stars
import com.movix.tv.ui.details.certificationLabel
import com.movix.tv.ui.home.ContentStart
import com.movix.tv.ui.home.genreNames
import com.movix.tv.ui.theme.MovixType

/** « Tu pourrais aimer » : trois films à la fin d'un film. Le film choisi montre ses infos ; OK ouvre sa fiche. */
@Composable
internal fun Ideas(films: List<MediaItem>, onOpen: (MediaItem) -> Unit) {
    val context = LocalContext.current
    val first = remember { FocusRequester() }
    var at by remember(films) { mutableIntStateOf(0) }
    // Durée, âge et genres ne sont que dans la fiche ; le reste s'affiche sans l'attendre.
    val full by produceState(emptyMap<Int, Details>(), films) {
        films.forEach { f -> runCatching { context.container.catalog.info(f.type, f.id) }.onSuccess { value = value + (f.id to it) } }
    }
    LaunchedEffect(films) { runCatching { first.requestFocus() } }
    val film = films[at]
    Box(
        Modifier.fillMaxSize().background(Brush.verticalGradient(0f to Color.Black.copy(alpha = 0.35f), 0.52f to Color.Black.copy(alpha = 0.88f), 0.92f to Color.Black)),
        contentAlignment = Alignment.BottomStart,
    ) {
        Column(Modifier.padding(start = ContentStart, end = 48.dp, bottom = 48.dp)) {
            Text(stringResource(R.string.player_ideas_title), style = MovixType.Title.copy(fontSize = 32.sp, lineHeight = 34.sp))
            Spacer(Modifier.height(20.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(22.dp)) {
                films.forEachIndexed { i, f ->
                    PosterCard(
                        TmdbImage.poster(f.posterPath), onClick = { onOpen(f) }, onFocused = { at = i }, title = f.title,
                        modifier = if (i == 0) Modifier.focusRequester(first) else Modifier,
                    )
                }
                Box(Modifier.padding(start = 18.dp).weight(1f).height(138.dp)) {
                    Column {
                        Text(film.title, style = MovixType.Panel.copy(fontSize = 22.sp, lineHeight = 25.sp), maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Spacer(Modifier.height(6.dp))
                        // Mêmes infos et même ordre que la fiche.
                        Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                            val line = Modifier.alignByBaseline()
                            val d = full[film.id]
                            film.year?.let { Text(it, style = MovixType.Meta, modifier = line) }
                            d?.certification?.let { Text(certificationLabel(it), style = MovixType.Meta, maxLines = 1, modifier = line) }
                            film.rating?.let { Text(stars(context, it), style = MovixType.Rating, modifier = line) }
                            d?.let { lengthText(context, film.type, 0, it.runtime) }?.let { Text(it, style = MovixType.Meta, modifier = line) }
                            if (!d?.genres.isNullOrEmpty()) Text(genresText(film.type, genreNames(d!!.genres)), style = MovixType.Meta, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = line.weight(1f, fill = false))
                        }
                        Spacer(Modifier.height(7.dp))
                        Text(film.overview, style = MovixType.Body, maxLines = 3, overflow = TextOverflow.Ellipsis, modifier = Modifier.widthIn(max = 430.dp))
                    }
                    Text(stringResource(R.string.player_ideas_keys), style = MovixType.Meta, modifier = Modifier.align(Alignment.BottomStart).offset(y = 22.dp))
                }
            }
        }
    }
}
