package com.movix.tv.data.tmdb

import com.movix.tv.Fixtures
import com.movix.tv.list
import com.movix.tv.str
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Test

/** Règle commune à toutes les plateformes : `tests/fixtures/equipe.json`. */
class CrewTest {
    @Test
    fun `équipe - cas communs`() = Fixtures("equipe").each("crew") { c ->
        val crew = c.list("crew").map { it.jsonObject }.map { TmdbCast(it.str("id")!!.toInt(), it.str("name").orEmpty(), job = it.str("job")) }
        assertEquals(c.list("ids").map { it.jsonPrimitive.int }, crewOf(crew).map { it.id })
    }
}
