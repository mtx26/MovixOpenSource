package com.movix.tv.data.local

import kotlin.math.roundToInt
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull

/**
 * Quand proposer l'épisode suivant, et quand le lancer : réglage du site,
 * suivi d'un appareil à l'autre. Même règle que `nextContentPrefs.ts`, avec
 * les mêmes cas (`tests/fixtures/episode-suivant.json`).
 */
class NextContent private constructor(private val root: JsonObject) {
    private fun text(name: String) = (root[name] as? JsonPrimitive)?.contentOrNull
    private fun number(name: String, range: ClosedFloatingPointRange<Double>, default: Int) =
        (root[name] as? JsonPrimitive)?.doubleOrNull?.takeIf { it.isFinite() }?.coerceIn(range)?.roundToInt() ?: default

    /** Au générique, s'il est connu ; sinon, toujours au temps choisi. */
    val onCredits = text("trigger") != "threshold"
    /** Seuil en pourcentage : choisi sur le site seulement. */
    val byPercentage = text("thresholdMode") == "percentage"
    val percentage = number("percentage", 50.0..99.0, 99)
    val timeBeforeEnd = number("timeBeforeEnd", 25.0..300.0, 25)

    /** Secondes entre la carte et l'épisode suivant ; 0 : la carte attend OK ou la fin de la vidéo. */
    val autoplaySeconds = number("autoplaySeconds", 0.0..30.0, 10).let { if (it in 1..2) 3 else it }

    /** La suite est à proposer. Tout en secondes ; [creditsStart] `null` : générique inconnu. */
    fun due(creditsStart: Double?, position: Double, duration: Double): Boolean = when {
        onCredits && creditsStart != null -> position >= creditsStart
        duration <= 0 -> false
        byPercentage -> position / duration * 100 >= percentage
        else -> duration - position <= timeBeforeEnd
    }

    /** Valeur à enregistrer : les autres champs restent, le site y range aussi l'affichage de sa proposition. */
    fun with(vararg changes: Pair<String, JsonElement>): String = JsonObject(root + changes).toString()

    companion object {
        const val KEY = "playerNextContent"

        fun read(values: Map<String, String>) = of(values[KEY])

        /** Une valeur absente ou illisible garde le choix par défaut. */
        fun of(stored: String?) =
            NextContent(stored?.let { runCatching { Json.parseToJsonElement(it) }.getOrNull() } as? JsonObject ?: JsonObject(emptyMap()))
    }
}
