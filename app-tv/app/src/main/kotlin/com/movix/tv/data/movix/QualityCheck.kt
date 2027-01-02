package com.movix.tv.data.movix

import androidx.compose.runtime.Immutable
import com.movix.tv.player.qualityClass

/** Mesure de la qualité d'une source. */
@Immutable
sealed interface QualityResult {
    /** Note pour ranger la source, `null` tant qu'on ne sait rien. */
    val rating: SourceSelector.Rating? get() = null

    /** Extraction sur la télé ou lecture de la playlist en cours. */
    data object Checking : QualityResult

    /** Pas de réponse dans le délai, lien mort ou extraction ratée. */
    data object Unavailable : QualityResult {
        override val rating = SourceSelector.Rating(null, dead = true)
    }

    /** Le flux répond mais n'annonce pas sa résolution (playlist de segments, format inconnu). */
    data object Unknown : QualityResult

    /** Meilleure variante lisible ici, ou codecs que la télé ne sait pas décoder ([SourceSelector.rate]). */
    data class Measured(override val rating: SourceSelector.Rating) : QualityResult
}

/** Badge « Meilleure qualité » (fonctions pures, testées sans Android). */
object QualityCheck {
    /**
     * Sources de la meilleure classe, une fois toutes les mesures finies :
     * celles qui partagent l'étiquette la plus haute (un 1920×800 vaut un
     * 1920×1080). Une source illisible ici (H.265 sans décodeur…) n'est
     * jamais la meilleure.
     */
    fun best(results: Map<String, QualityResult>): Set<String> {
        if (QualityResult.Checking in results.values) return emptySet()
        val top = results.values.mapNotNull { readableClass(it) }.maxOrNull() ?: return emptySet()
        return results.filterValues { readableClass(it) == top }.keys
    }

    private fun readableClass(r: QualityResult): Int? =
        r.rating?.takeIf { it.playableHere }?.height?.let(::qualityClass)
}
