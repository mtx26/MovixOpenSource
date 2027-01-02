package com.movix.tv.ui.nav

import com.movix.tv.data.cinegraph.CineKind
import org.junit.Assert.assertEquals
import org.junit.Test

class NavigatorTest {
    private fun map(id: Int) = Route.CineMap(CineKind.MOVIE, id, "Film $id")

    @Test
    fun aMapAlreadyOnThePathIsReturnedTo() {
        val nav = Navigator()
        (1..3).forEach { nav.openMap(map(it)) }
        nav.openMap(map(1))
        assertEquals(listOf("Film 1"), nav.cineTrail())
        assertEquals(2, nav.depth)
        nav.openMap(map(4))
        assertEquals(listOf("Film 1", "Film 4"), nav.cineTrail())
    }

    @Test
    fun aMapBehindAnotherPageOpensAgain() {
        val nav = Navigator()
        nav.openMap(map(1))
        nav.push(Route.Person(5, "A", null))
        nav.openMap(map(1))
        assertEquals(4, nav.depth)
    }
}
