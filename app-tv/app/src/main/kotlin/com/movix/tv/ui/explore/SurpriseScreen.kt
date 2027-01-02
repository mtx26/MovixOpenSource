package com.movix.tv.ui.explore

import androidx.activity.compose.BackHandler
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.tv.material3.Text
import com.movix.tv.R
import com.movix.tv.container
import com.movix.tv.data.explore.DiscoverFilter
import com.movix.tv.data.explore.Explore
import com.movix.tv.data.explore.SuggestionOption
import com.movix.tv.data.explore.Suggestions
import com.movix.tv.data.local.Shelf
import com.movix.tv.data.local.Shelves
import com.movix.tv.data.local.WatchMarks
import com.movix.tv.data.local.toShelfEntry
import com.movix.tv.data.tmdb.CatalogRepository
import com.movix.tv.data.tmdb.MediaItem
import com.movix.tv.data.tmdb.MediaType
import com.movix.tv.data.tmdb.RowSpec
import com.movix.tv.data.tmdb.TmdbImage
import com.movix.tv.ui.components.Badge
import com.movix.tv.ui.components.MovixIcons
import com.movix.tv.ui.components.PillButton
import com.movix.tv.ui.components.ProgressLine
import com.movix.tv.ui.components.Spinner
import com.movix.tv.ui.components.TabPill
import com.movix.tv.ui.components.TmdbImage
import com.movix.tv.ui.components.failureText
import com.movix.tv.ui.components.stars
import com.movix.tv.ui.home.ContentStart
import com.movix.tv.ui.home.genreLabel
import com.movix.tv.ui.theme.LocalLowRam
import com.movix.tv.ui.theme.MovixColors
import com.movix.tv.ui.theme.MovixType
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

private enum class Lucky(val label: Int, vararg val filters: DiscoverFilter) {
    ALL(R.string.surprise_all, DiscoverFilter(minRating = 6), DiscoverFilter(MediaType.TV, minRating = 6)),
    MOVIE(R.string.badge_movie, DiscoverFilter(minRating = 6)),
    TV(R.string.badge_tv, DiscoverFilter(MediaType.TV, minRating = 6)),
    ANIME(R.string.surprise_anime, anime(MediaType.MOVIE), anime(MediaType.TV)),
}

/** Un animé, comme sur le site : film ou série d'animation avec le mot-clé « anime ». */
private fun anime(type: MediaType) = DiscoverFilter(type, setOf(16), minRating = 6, keyword = DiscoverFilter.ANIME_KEYWORD)

/** Tirage d'« Au hasard » : gardé pendant qu'une fiche est ouverte par-dessus. */
private class SurpriseViewModel(private val catalog: CatalogRepository) : ViewModel() {
    var kind by mutableStateOf(Lucky.ALL)
        private set
    var pick by mutableStateOf<MediaItem?>(null)
        private set
    var failed by mutableStateOf<Explore.LuckyError?>(null)
        private set
    /** Question en cours du questionnaire ; `null` : il est fermé, [Suggestions.QUESTIONS].size : son titre est choisi. */
    var step by mutableStateOf<Int?>(null)
        private set
    var answers by mutableStateOf(emptyMap<String, List<SuggestionOption>>())
        private set
    var suggestion by mutableStateOf<MediaItem?>(null)
        private set
    var suggestionFailed by mutableStateOf<Explore.LuckyError?>(null)
        private set
    /** On revient du questionnaire : son bouton reprend le focus. */
    var asked = false
        private set
    private val seen = HashSet<String>()
    private var asking: Job? = null
    private val pools = HashMap<Lucky, List<MediaItem>>()
    private var session: String? = null
    private var job: Job? = null

    fun open(session: String) {
        if (session == this.session) return
        this.session = session
        pools.clear()
        close()
        asked = false
        select(Lucky.ALL)
    }

    fun select(kind: Lucky) {
        this.kind = kind
        pick = null
        draw()
    }

    fun draw() {
        job?.cancel()
        failed = null
        job = viewModelScope.launch {
            val (pool, error) = pools[kind]?.takeIf { it.isNotEmpty() }?.let { it to null } ?: fill(kind.filters)
            pools[kind] = pool.drop(1)
            if (pool.isEmpty()) failed = error else pick = pool.first()
        }
    }

    /** Questions vides, du début. */
    fun restart() {
        asking?.cancel()
        seen.clear()
        answers = emptyMap()
        step = 0
    }

    fun close() {
        asking?.cancel()
        asked = true
        step = null
    }

    /** Question précédente ; depuis le titre ou la première, « Au hasard ». */
    fun back() {
        val at = step ?: return
        if (at == 0 || at == Suggestions.QUESTIONS.size) close() else step = at - 1
    }

    fun toggle(question: String, option: SuggestionOption) {
        val given = answers[question].orEmpty()
        answers = answers + (question to if (option in given) given - option else given + option)
    }

    fun answer(question: String, option: SuggestionOption) {
        answers = answers + (question to listOf(option))
        next()
    }

    fun next() {
        step = (step ?: return) + 1
        if (step == Suggestions.QUESTIONS.size) suggest()
    }

    /** Un titre pour ces réponses, jamais deux fois le même ; rien ne convient : un titre au hasard, du même type. */
    fun suggest() {
        asking?.cancel()
        suggestion = null
        suggestionFailed = null
        asking = viewModelScope.launch {
            val searches = Suggestions.searches(answers.values.flatten())
            val fitting = searches.firstNotNullOfOrNull { search ->
                val items = read(search.spec(), search.page).orEmpty().filter { it.key !in seen && Explore.readable(it.title) }
                Explore.lucky(listOf(items)).first.randomOrNull()
            }
            val (pool, error) = if (fitting != null) listOf(fitting) to null else fill(arrayOf(DiscoverFilter(searches.first().type, minRating = 6)))
            val found = pool.firstOrNull { it.key !in seen } ?: pool.firstOrNull()
            found?.let { seen += it.key }
            suggestion = found
            suggestionFailed = error
        }
    }

    /** `null` : page en panne. */
    private suspend fun read(spec: RowSpec, page: Int): List<MediaItem>? = try {
        catalog.page(spec, page).items
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        android.util.Log.w("MovixExplore", "tirage, page $page : $e")
        null
    }

    /** Pages au hasard parmi les vingt premières ; un profil limité en a moins, d'où la première en secours. */
    private suspend fun fill(filters: Array<out DiscoverFilter>): Pair<List<MediaItem>, Explore.LuckyError?> {
        val found = ArrayList<List<MediaItem>?>()
        for (page in (2..20).shuffled().take(2) + 1) {
            for (filter in filters) found.add(read(filter.spec(), page))
            if (Explore.lucky(found).first.size >= 30) break
        }
        return Explore.lucky(found).let { (pool, error) -> pool.shuffled() to error }
    }
}

/** Un titre tiré parmi les populaires, à ouvrir ou à relancer ; ou choisi par le questionnaire. */
@Composable
fun SurpriseScreen(session: String, onOpen: (MediaItem) -> Unit, modifier: Modifier = Modifier) {
    val catalog = LocalContext.current.container.catalog
    val vm: SurpriseViewModel = viewModel(key = "surprise") { SurpriseViewModel(catalog) }
    remember(session) { vm.open(session) }
    val step = vm.step
    if (step != null) {
        BackHandler(onBack = vm::back)
        // Chaque question choisit de nouveau où va le focus.
        key(step) { if (step == Suggestions.QUESTIONS.size) Suggested(vm, onOpen, modifier) else Question(vm, step, modifier) }
        return
    }
    val focus = rememberReturnFocus()
    val pick = vm.pick
    Drawn(pick, vm.failed, modifier) {
        val down = vm.failed == Explore.LuckyError.DOWN
        PillButton(stringResource(if (down) R.string.action_retry else R.string.surprise_again), vm::draw, focus.at("again", default = !vm.asked), icon = MovixIcons.Dice.takeUnless { down })
        PillButton(stringResource(R.string.sugg_quiz), vm::restart, focus.at("quiz", default = vm.asked), icon = MovixIcons.Question)
        if (pick != null) {
            PillButton(stringResource(R.string.action_open), { onOpen(pick) }, focus.at("open"), icon = MovixIcons.Info)
            Later(pick, focus.at("list"))
        }
        Row(Modifier.padding(start = 18.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Lucky.entries.forEach { k -> TabPill(stringResource(k.label), k == vm.kind, { vm.select(k) }, modifier = focus.at("$k")) }
        }
    }
}

/** Le titre tiré, et ses boutons. */
@Composable
private fun Drawn(pick: MediaItem?, failed: Explore.LuckyError?, modifier: Modifier, buttons: @Composable RowScope.() -> Unit) {
    Box(modifier) {
        Crossfade(pick, animationSpec = tween(if (LocalLowRam.current) 0 else 220), label = "surprise") { m ->
            if (m != null) Box(Modifier.fillMaxSize()) {
                if (m.backdropPath != null) TmdbImage(TmdbImage.backdrop(m.backdropPath), 960.dp, 540.dp, Modifier.fillMaxSize())
                Box(Modifier.fillMaxSize().background(Brush.horizontalGradient(0.04f to MovixColors.Ink, 0.30f to MovixColors.Ink.copy(alpha = 0.85f), 0.66f to MovixColors.Ink.copy(alpha = 0.10f))))
                Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.55f to MovixColors.Ink.copy(alpha = 0f), 1f to MovixColors.Ink)))
                if (m.backdropPath == null) TmdbImage(TmdbImage.poster(m.posterPath), 240.dp, 360.dp, Modifier.align(Alignment.TopEnd).padding(top = 84.dp, end = 84.dp).size(240.dp, 360.dp).clip(RoundedCornerShape(6.dp)))
            }
        }
        if (pick == null && failed == null) Spinner(Modifier.align(Alignment.Center))
        Column(Modifier.align(Alignment.BottomStart).padding(start = ContentStart, bottom = 68.dp)) {
            if (pick != null) {
                Badge(stringResource(if (pick.type == MediaType.TV) R.string.badge_tv else R.string.badge_movie))
                Text(pick.title, style = MovixType.Hero, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 12.dp, bottom = 10.dp).width(560.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    pick.rating?.let { Text(stars(LocalContext.current, it), style = MovixType.Rating) }
                    pick.year?.let { Text(it, style = MovixType.Meta) }
                }
                Text(pick.overview, style = MovixType.Body, minLines = 2, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 10.dp).width(380.dp))
            }
            if (failed == Explore.LuckyError.DOWN) Text(stringResource(R.string.surprise_error), style = MovixType.Row)
            failed?.let { Text(if (it == Explore.LuckyError.DOWN) failureText(LocalContext.current) else stringResource(R.string.age_grid_empty), style = MovixType.Body, modifier = Modifier.padding(top = 10.dp)) }
            Spacer(Modifier.height(26.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically, content = buttons)
        }
    }
}

/** « À voir », si ce titre peut y aller. */
@Composable
private fun Later(item: MediaItem, modifier: Modifier) {
    val container = LocalContext.current.container
    val values by container.store.values.collectAsStateWithLifecycle()
    val entry = item.toShelfEntry()
    if (!WatchMarks.canWatchlist(values, entry)) return
    val listed = Shelves.has(values, Shelf.WATCHLIST, entry)
    PillButton(
        stringResource(R.string.nav_watchlist),
        { container.appScope.launch { container.store.update(Shelf.WATCHLIST.key(entry.type)!!) { Shelves.toggle(it, entry) } } },
        modifier,
        icon = if (listed) MovixIcons.MarkFull else MovixIcons.Mark,
        selected = listed,
    )
}

/** Le titre qui répond au questionnaire. */
@Composable
private fun Suggested(vm: SurpriseViewModel, onOpen: (MediaItem) -> Unit, modifier: Modifier) {
    val pick = vm.suggestion
    val focus = rememberReturnFocus(ready = pick != null || vm.suggestionFailed != null)
    Drawn(pick, vm.suggestionFailed, modifier) {
        if (pick != null) PillButton(stringResource(R.string.action_open), { onOpen(pick) }, focus.at("open", default = true), icon = MovixIcons.Info)
        PillButton(stringResource(R.string.sugg_another), vm::suggest, focus.at("another", default = pick == null), icon = MovixIcons.Dice)
        if (pick != null) Later(pick, focus.at("list"))
        PillButton(stringResource(R.string.sugg_restart), vm::restart, focus.at("restart"), icon = MovixIcons.Back)
    }
}

private val TITLES = listOf(R.string.sugg_mood, R.string.sugg_company, R.string.sugg_genres, R.string.sugg_duration, R.string.sugg_era, R.string.sugg_intention)
private val LABELS = mapOf(
    "mood_happy" to R.string.sugg_mood_happy, "mood_sad" to R.string.sugg_mood_sad, "mood_relaxed" to R.string.sugg_mood_relaxed, "mood_excited" to R.string.sugg_mood_excited,
    "company_alone" to R.string.sugg_company_alone, "company_partner" to R.string.sugg_company_partner, "company_friends" to R.string.sugg_company_friends, "company_family" to R.string.sugg_company_family,
    "duration_any" to R.string.sugg_duration_any, "duration_short" to R.string.sugg_duration_short, "duration_medium" to R.string.sugg_duration_medium, "duration_long" to R.string.sugg_duration_long, "duration_series" to R.string.sugg_duration_series,
    "era_recent" to R.string.sugg_era_recent, "era_modern" to R.string.sugg_era_modern, "era_2000s" to R.string.sugg_era_2000s, "era_90s" to R.string.sugg_era_90s, "era_80s" to R.string.sugg_era_80s, "era_classic" to R.string.sugg_era_classic, "era_any" to R.string.sugg_era_any,
    "intention_learn" to R.string.sugg_intention_learn, "intention_escape" to R.string.sugg_intention_escape, "intention_laugh" to R.string.sugg_intention_laugh, "intention_netflix" to R.string.sugg_intention_netflix,
)
private val EMOJIS = mapOf("mood" to listOf("😄", "😢", "😌", "🤩"), "company" to listOf("🧘", "💑", "👥", "👨‍👩‍👧"), "intention" to listOf("📚", "🌍", "😂", "🛋️"))

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Question(vm: SurpriseViewModel, step: Int, modifier: Modifier) {
    val question = Suggestions.QUESTIONS[step]
    val given = vm.answers[question.id].orEmpty()
    // La réponse donnée d'abord, sinon la première.
    val start = remember { given.firstOrNull() ?: question.options.first() }
    val focus = rememberReturnFocus()
    Column(modifier) {
        PageTitle(stringResource(TITLES[step]))
        val many = if (question.many) " · ${stringResource(R.string.sugg_many)}" else ""
        Text(stringResource(R.string.sugg_step, step + 1, Suggestions.QUESTIONS.size) + many, style = MovixType.Meta, modifier = Modifier.padding(start = ContentStart, top = 8.dp))
        ProgressLine((step + 1f) / Suggestions.QUESTIONS.size, Modifier.padding(start = ContentStart, top = 9.dp).width(210.dp))
        if (question.many) {
            FlowRow(
                Modifier.padding(start = ContentStart - 12.dp, top = 28.dp).width(780.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                question.options.forEach { o ->
                    TabPill(stringResource(genreLabel(o.genres.first())!!), o in given, { vm.toggle(question.id, o) }, modifier = focus.at(o.value, default = o == start))
                }
            }
            if (given.isNotEmpty()) PillButton(stringResource(R.string.party_next), vm::next, Modifier.padding(start = ContentStart, top = 20.dp).then(focus.at("next")))
        } else {
            FlowRow(
                Modifier.padding(start = ContentStart, top = 32.dp).width(860.dp),
                horizontalArrangement = Arrangement.spacedBy(22.dp), verticalArrangement = Arrangement.spacedBy(22.dp),
            ) {
                question.options.forEachIndexed { n, o ->
                    Tile(150.dp, 95.dp, 7.dp, { vm.answer(question.id, o) }, focus.at(o.value, default = o == start)) {
                        Column(Modifier.fillMaxSize().padding(14.dp), verticalArrangement = Arrangement.SpaceBetween) {
                            val emoji = EMOJIS[question.id]?.get(n)
                            val icon = if (o.length == "series") MovixIcons.Tv else if (question.id == "era") MovixIcons.Calendar else MovixIcons.Clock
                            if (emoji != null) Text(emoji, fontSize = 24.sp, lineHeight = 28.sp)
                            else Image(rememberVectorPainter(icon), null, Modifier.size(24.dp), colorFilter = ColorFilter.tint(MovixColors.Red))
                            Text(stringResource(LABELS.getValue("${question.id}_${o.value}")), style = MovixType.Button.copy(fontSize = 14.sp, lineHeight = 17.sp), maxLines = 2)
                        }
                    }
                }
            }
        }
    }
}
