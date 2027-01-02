package com.movix.tv.data.local

import kotlin.math.roundToInt
import com.movix.tv.data.tmdb.MediaType
import kotlinx.serialization.Serializable
import java.time.Instant

/** Ce que le compte sait d'un titre (`GET /api/history/title`), lecteurs web du site compris. */
@Serializable
data class TitleHistory(
    val animeMode: Boolean = false,
    /** La position vient d'un lecteur web : estimée. */
    val estimated: Boolean = false,
    val position: Double? = null,
    val duration: Double? = null,
    val season: Int? = null,
    val episode: Int? = null,
    val lastWatchedAt: String? = null,
    val episodes: List<Episode> = emptyList(),
    /** `in_progress`, `watched`… : l'état du titre, décidé par le serveur. */
    val status: String? = null,
    /** Retiré d'« En cours » à la main, et pas relu depuis. */
    val retired: Boolean = false,
) {
    @Serializable
    data class Episode(val season: Int, val episode: Int, val position: Double? = null, val duration: Double? = null, val watched: Boolean = false) {
        /** Part regardée, ou `null` si la durée est inconnue. */
        val ratio: Float? get() = if ((position ?: 0.0) > 0 && (duration ?: 0.0) > 0) (position!! / duration!!).toFloat().coerceAtMost(1f) else null
    }

    fun of(season: Int, episode: Int): Episode? = if (animeMode) null else episodes.firstOrNull { it.season == season && it.episode == episode }

    /**
     * Épisode à reprendre d'après le compte, le suivant s'il est fini ; `null` : celui de la télé ([local], regardé à
     * [localAt]) est plus récent, ou la fiche ne montre pas cet épisode. [counts] vide : la fiche est en mode anime.
     * Port de `seriesResume` (`src/utils/titleHistoryMerge.ts`).
     */
    fun resume(local: Pair<Int, Int>?, localAt: Instant?, counts: Map<Int, Int>, lastAired: Pair<Int, Int>?): Pair<Int, Int>? {
        val s = season ?: return null
        val e = episode ?: return null
        if (s < 0 || e < 1 || animeMode != counts.isEmpty()) return null
        if (!animeMode && !shown(s, e, counts, lastAired)) return null
        val exact = !estimated && (position ?: 0.0) > 0 && (duration ?: 0.0) > 0
        if (local != null) {
            val at = lastWatchedAt?.let { runCatching { Instant.parse(it) }.getOrNull() } ?: return null
            if (localAt != null && !at.isAfter(localAt)) return null
            if (!exact && local == s to e) return null
        }
        if (animeMode) return s to e
        val over = if (exact) Library.isOver(Progress(position!!, duration!!, ""), false) else of(s, e)?.watched == true
        return if (over) Library.nextEpisode(counts, lastAired, s, e) ?: (s to e) else s to e
    }

    /**
     * Pourcentage estimé du film, ou de l'épisode [at] ; [local] : la télé a sa propre position, elle gagne.
     * Mêmes seuils que `movieResume` du site : plus de 30 s vues, moins de 95 %.
     */
    fun estimate(type: MediaType, at: Pair<Int, Int>?, local: Boolean): Int? {
        if (!estimated || local || (type == MediaType.TV && (at == null || at != season to episode))) return null
        val p = position?.takeIf { it > 30 } ?: return null
        val percent = p / (duration?.takeIf { it > 0 } ?: return null) * 100
        return if (percent < 95) percent.roundToInt() else null
    }

    private fun shown(s: Int, e: Int, counts: Map<Int, Int>, lastAired: Pair<Int, Int>?) =
        s > 0 && e <= (counts[s] ?: 0) && (lastAired == null || s < lastAired.first || (s == lastAired.first && e <= lastAired.second))
}
