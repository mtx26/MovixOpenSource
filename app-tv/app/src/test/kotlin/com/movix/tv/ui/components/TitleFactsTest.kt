package com.movix.tv.ui.components

import org.junit.Assert.assertEquals
import org.junit.Test

class TitleFactsTest {
    @Test
    fun `deux genres au plus, le second en minuscules`() {
        assertEquals("Science-Fiction, aventure", genresText(listOf("Science-Fiction", "Aventure", "Drame")))
        assertEquals("Drame", genresText(listOf("Drame")))
        assertEquals("", genresText(emptyList()))
    }
}
