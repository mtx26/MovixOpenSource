package com.movix.tv.ui.home

import com.movix.tv.data.local.TvKeys
import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.LocalDate

/** Même règle que `wrappedHomeBannerYear` du site, sans profil limité. */
class YearCardTest {
    @Test
    fun `annoncée en décembre, pour un compte, jusqu'à sa fermeture`() {
        val december = LocalDate.of(2026, 12, 3)
        assertEquals(2026, announcedYear(december, emptyMap(), true, 0))
        assertEquals(2026, announcedYear(december, mapOf(YEAR_CARD_KEY to "2025"), true, 0))
        for (none in listOf(
            announcedYear(LocalDate.of(2027, 1, 2), emptyMap(), true, 0), announcedYear(december, emptyMap(), false, 0),
            announcedYear(december, emptyMap(), true, 12), announcedYear(december, emptyMap(), true, null),
            announcedYear(december, mapOf(YEAR_CARD_KEY to "2026"), true, 0), announcedYear(december, mapOf(TvKeys.DATA_COLLECTION to "false"), true, 0),
        )) assertEquals(null, none)
    }
}
