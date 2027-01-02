package com.movix.tv.data.movix

import org.junit.Assert.assertEquals
import org.junit.Test

/** Qualité mesurée : quelles sources portent le badge « Meilleure qualité ». */
class QualityCheckTest {
    private fun measured(height: Int?, vararg unsupported: String) =
        QualityResult.Measured(SourceSelector.Rating(height, unsupported.toList()))

    @Test
    fun bestIsTheHighestReadableClassWithTies() {
        // 1776×1000 s'affiche « 1080p » comme un vrai 1080p : même classe, même badge.
        val results = mapOf(
            "a" to measured(1080),
            "b" to measured(1000),
            "c" to measured(720),
            "d" to QualityResult.Unavailable,
        )
        assertEquals(setOf("a", "b"), QualityCheck.best(results))
    }

    @Test
    fun sourcesThisTvCannotDecodeAreNeverBest() {
        // Un 4K en H.265 sans décodeur ne vaut rien ici : le 1080p lisible gagne.
        val results = mapOf("uhd" to measured(2160, "video/hevc"), "hd" to measured(1080))
        assertEquals(setOf("hd"), QualityCheck.best(results))
    }

    @Test
    fun nothingMeasuredMeansNoBest() {
        val results = mapOf(
            "b" to QualityResult.Unknown,
            "c" to QualityResult.Unavailable,
            "d" to measured(null), // codecs lus, résolution non annoncée
        )
        assertEquals(emptySet<String>(), QualityCheck.best(results))
        assertEquals(emptySet<String>(), QualityCheck.best(emptyMap()))
    }

    @Test
    fun noBadgeBeforeEverythingIsMeasured() {
        // Une source plus haute peut encore arriver.
        assertEquals(emptySet<String>(), QualityCheck.best(mapOf("a" to measured(1080), "b" to QualityResult.Checking)))
    }

    @Test
    fun onlyASilentLinkIsRatedDead() {
        assertEquals(true, QualityResult.Unavailable.rating.dead)
        assertEquals(null, (QualityResult.Checking as QualityResult).rating)
        assertEquals(null, (QualityResult.Unknown as QualityResult).rating)
    }
}
