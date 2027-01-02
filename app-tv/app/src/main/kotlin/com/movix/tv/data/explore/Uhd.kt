package com.movix.tv.data.explore

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.movix.tv.data.tmdb.MediaItem
import com.movix.tv.data.tmdb.MediaType
import kotlin.math.ceil
import kotlin.math.roundToInt
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull

/** Listes de la page 4K, dans l'ordre du filtre ; [label] : `null` quand elle mélange les qualités. */
enum class UhdQuality(val id: String, val label: String?) {
    ALL("all", null), UHD("4k", "4K"), FHD("1080p", "1080p"), OTHER("other", null);

    companion object {
        fun of(id: String?): UhdQuality? = entries.firstOrNull { it.id == id }
    }
}

/** Avancement de chaque étape, de 0 à 100 ; [eta] : secondes avant la fin du téléchargement. */
data class UhdSteps(val download: Double, val transfer: Double, val encoding: Double, val eta: Double?)

/** [best] : sa meilleure qualité, en clair ; [steps] : pour un titre qui arrive. */
data class UhdTitle(val item: MediaItem, val best: String?, val steps: UhdSteps)

/** Où en est un titre qui arrive ; [count] : minutes ([TIME]) ou jours ([DAYS]). */
data class SoonState(val unit: Unit, val count: Int = 0) {
    enum class Unit { READY, WAITING, WORKING, MINUTE, TIME, DAYS }
}

/** Page 4K du site : ce que rend `/api/vodix/4k` (`uhdBoard.ts` et `uhdProgress.ts`). */
data class UhdBoard(val quality: UhdQuality, val qualities: List<UhdQuality>, val available: List<UhdTitle>, val upcoming: List<UhdTitle>) {
    companion object {
        private val BESTS = mapOf("4k" to "4K", "1080p" to "1080p", "720p" to "720p", "sd" to "SD")

        private fun text(e: JsonElement?): String? = (e as? JsonPrimitive)?.contentOrNull
        private fun number(e: JsonElement?): Double? = (e as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull

        private fun titles(e: JsonElement?): List<UhdTitle> = (e as? JsonArray).orEmpty().filterIsInstance<JsonObject>().mapNotNull { r ->
            val type = MediaType.entries.firstOrNull { it.path == text(r["kind"]) } ?: return@mapNotNull null
            val id = (r["tmdb"] as? JsonPrimitive)?.intOrNull ?: return@mapNotNull null
            val download = number(r["download"]) ?: 0.0
            UhdTitle(
                MediaItem(id, type, text(r["title"]).orEmpty(), text(r["poster"]), text(r["backdrop"]), text(r["overview"]).orEmpty(), null, text(r["year"])?.ifEmpty { null }),
                BESTS[text(r["best"])],
                // Un serveur pas encore à jour ne rend pas la copie : elle suit alors le téléchargement.
                UhdSteps(download, number(r["transfer"]) ?: if (download >= 100) 100.0 else 0.0, number(r["encoding"]) ?: 0.0, number(r["eta"])),
            )
        }

        fun of(r: JsonObject) = UhdBoard(
            // Un serveur pas encore à jour ignore la qualité demandée et rend la 4K.
            quality = UhdQuality.of(text(r["quality"])) ?: UhdQuality.UHD,
            qualities = (r["qualities"] as? JsonArray).orEmpty().mapNotNull { UhdQuality.of(text(it)) }.ifEmpty { listOf(UhdQuality.UHD) },
            available = titles(r["available"]),
            upcoming = titles(r["upcoming"]),
        )

        /** Le temps restant ne se sait que pendant l'encodage, une fois sa vitesse vue depuis [before], lu [seconds] plus tôt. */
        fun soonState(now: UhdSteps, before: UhdSteps?, seconds: Double): SoonState {
            val current = listOf(now.download, now.transfer, now.encoding).firstOrNull { it < 100 } ?: return SoonState(SoonState.Unit.READY)
            val downloading = now.download < 100
            if (current <= 0 && !(downloading && (now.eta ?: 0.0) > 0)) return SoonState(SoonState.Unit.WAITING)
            val speed = if (before != null && seconds > 0) (now.encoding - before.encoding) / seconds else 0.0
            if (downloading || now.transfer < 100 || speed <= 0) return SoonState(SoonState.Unit.WORKING)
            val minutes = ceil((100 - now.encoding) / speed / 60).toInt()
            return when {
                minutes <= 1 -> SoonState(SoonState.Unit.MINUTE, 1)
                minutes / 60 < 48 -> SoonState(SoonState.Unit.TIME, minutes)
                else -> SoonState(SoonState.Unit.DAYS, (minutes / 60 / 24.0).roundToInt())
            }
        }
    }
}

/** Rangée lue par paquets : pour un profil limité, chaque titre demande sa fiche à TMDB. */
class UhdRow(val titles: List<UhdTitle>) {
    var items by mutableStateOf(emptyList<MediaItem>())
        private set
    /** Premier titre pas encore lu. */
    var next = 0
        private set
    private var busy = false

    suspend fun more(permitted: suspend (List<MediaItem>) -> List<MediaItem>) {
        if (busy) return
        busy = true
        try {
            val before = items.size
            while (next < titles.size && items.size < before + ENOUGH) {
                items = items + permitted(titles.drop(next).take(BATCH).map { it.item })
                next += BATCH
            }
        } finally {
            busy = false
        }
    }

    private companion object {
        const val BATCH = 20
        const val ENOUGH = 10
    }
}

/** Page chargée ; gardée pendant qu'une fiche est ouverte par-dessus, rangées allongées comprises. */
class UhdPage(val board: UhdBoard) {
    val movies = UhdRow(board.available.filter { it.item.type == MediaType.MOVIE })
    val series = UhdRow(board.available.filter { it.item.type == MediaType.TV })
    val soon = UhdRow(board.upcoming)
    /** Par `MediaItem.key` ; un titre sorti de la liste depuis l'ouverture se regarde. */
    var states by mutableStateOf(board.upcoming.associate { it.item.key to UhdBoard.soonState(it.steps, null, 0.0) })
        private set
    private var last = board.upcoming.associate { it.item.key to it.steps }
    private var readAt = System.nanoTime()

    fun refresh(now: UhdBoard) {
        val at = System.nanoTime()
        val seconds = (at - readAt) / 1e9
        states = now.upcoming.associate { it.item.key to UhdBoard.soonState(it.steps, last[it.item.key], seconds) }
        last = now.upcoming.associate { it.item.key to it.steps }
        readAt = at
    }
}
