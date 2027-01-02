package com.movix.tv.ui.person

import com.movix.tv.R
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PersonWordsTest {
    @Test
    fun professionAgreesWithTheGender() {
        assertEquals(
            listOf(R.string.person_job_acting, R.string.person_job_acting_female, R.string.person_job_acting, R.string.person_job_acting_neutral),
            (0..3).map { PersonWords.job("Acting", it) },
        )
        assertEquals(R.string.person_job_visual_effects, PersonWords.job("Visual Effects", 1))
        // Métier inconnu : le mot de TMDB reste.
        assertNull(PersonWords.job("Puppets", 2))
    }
}
