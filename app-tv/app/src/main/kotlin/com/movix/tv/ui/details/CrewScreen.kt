package com.movix.tv.ui.details

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.movix.tv.R
import com.movix.tv.container
import com.movix.tv.data.tmdb.CastMember
import com.movix.tv.data.tmdb.MediaType
import com.movix.tv.ui.components.Loading
import com.movix.tv.ui.components.TabPill
import com.movix.tv.ui.explore.Failed
import com.movix.tv.ui.explore.PageTitle
import com.movix.tv.ui.explore.Strip
import com.movix.tv.ui.explore.rememberLoad
import com.movix.tv.ui.explore.rememberReturnFocus
import com.movix.tv.ui.home.ContentStart
import com.movix.tv.ui.home.rememberGridColumns

/** Un métier sans traduction garde le mot de TMDB, comme sur le site. */
@Composable
internal fun jobText(job: String): String = when (job) {
    "Director" -> R.string.crew_director
    "Screenplay" -> R.string.crew_screenplay
    "Writer" -> R.string.crew_writer
    "Story" -> R.string.crew_story
    "Characters" -> R.string.crew_characters
    "Director of Photography" -> R.string.crew_director_of_photography
    "Original Music Composer" -> R.string.crew_original_music_composer
    "Music" -> R.string.crew_music
    "Sound" -> R.string.crew_sound
    "Editor" -> R.string.crew_editor
    "Producer" -> R.string.crew_producer
    "Executive Producer" -> R.string.crew_executive_producer
    "Production Design" -> R.string.crew_production_design
    "Art Direction" -> R.string.crew_art_direction
    "Set Decoration" -> R.string.crew_set_decoration
    "Costume Design" -> R.string.crew_costume_design
    else -> null
}?.let { stringResource(it) } ?: job

/** « Distribution et équipe » : tout le monde, acteurs d'un côté, équipe de l'autre. */
@Composable
fun CrewScreen(type: MediaType, id: Int, onPerson: (CastMember) -> Unit, modifier: Modifier = Modifier) {
    val catalog = LocalContext.current.container.catalog
    val load = rememberLoad("crew", type, id) { catalog.info(type, id) }
    val d = load.value
    var crew by rememberSaveable { mutableStateOf(false) }
    val tabs = listOf(false, true).filter { if (it) d?.crew?.isNotEmpty() == true else d?.actors?.isNotEmpty() == true }
    val tab = if (crew in tabs) crew else tabs.firstOrNull()
    val focus = rememberReturnFocus(ready = tab != null || load.failed)
    val people = (if (tab == true) d?.crew else d?.actors).orEmpty()
    val columns = rememberGridColumns()
    LazyColumn(modifier, contentPadding = PaddingValues(bottom = 48.dp)) {
        item(key = "title") { PageTitle(stringResource(R.string.crew_title)) }
        if (tab != null) item(key = "tabs") {
            Strip(6.dp, inset = ContentStart - 12.dp) {
                items(tabs, key = { it }) { t ->
                    TabPill(stringResource(if (t) R.string.crew_tab else R.string.details_cast), t == tab, { crew = t }, modifier = focus.at("tab:$t", default = t == tab))
                }
            }
        }
        if (load.failed) item(key = "failed") { Failed(R.string.error_title, focus.again(load.retry), focus.at("retry", default = true)) }
        else if (d == null) item(key = "loading") { Loading() }
        // Les cartes font 112 de large pour une photo de 96 : la photo s'aligne sur le titre.
        items(people.chunked(columns), key = { "$tab:${it.first().id}" }, contentType = { "people" }) { row ->
            Row(Modifier.padding(start = ContentStart - 8.dp, top = 8.dp, bottom = 14.dp), horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                row.forEach { c -> key(c.id) { CastCard(c, { onPerson(c) }, focus.at("$tab:${c.id}")) } }
            }
        }
    }
}
