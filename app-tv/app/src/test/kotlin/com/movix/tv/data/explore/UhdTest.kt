package com.movix.tv.data.explore

import com.movix.tv.Fixtures
import com.movix.tv.list
import com.movix.tv.str
import com.movix.tv.data.tmdb.MediaItem
import com.movix.tv.data.tmdb.MediaType
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Test

class UhdTest {
    private fun steps(e: JsonElement) = e.jsonArray.map { it.jsonPrimitive.doubleOrNull }.let { (d, t, n, eta) -> UhdSteps(d!!, t!!, n!!, eta) }

    @Test
    fun `liste du serveur`() = Fixtures("page-4k").each("liste") { c ->
        val got = UhdBoard.of(c.getValue("reponse").jsonObject)
        val want = c.getValue("attendu").jsonObject
        assertEquals(want.str("quality"), got.quality.id)
        assertEquals(want.list("qualities").map { it.jsonPrimitive.content }, got.qualities.map { it.id })
        assertEquals(want.list("available").map { it.jsonArray.map { x -> x.jsonPrimitive.contentOrNull } }, got.available.map { listOf(it.item.key, it.best?.lowercase()) })
        assertEquals(want.list("upcoming").map { it.jsonArray }.map { it[0].jsonPrimitive.content to steps(JsonArray(it.drop(1))) }, got.upcoming.map { it.item.key to it.steps })
    }

    @Test
    fun `où en est un titre qui arrive`() = Fixtures("page-4k").each("bientot") { c ->
        val got = UhdBoard.soonState(steps(c.getValue("maintenant")), c.getValue("avant").takeIf { it !is JsonNull }?.let(::steps), c.str("secondes")!!.toDouble())
        assertEquals(c.str("nom"), c.str("etat") to c.str("nombre"), got.unit.name.lowercase() to "${got.count}")
    }

    @Test
    fun `une rangée continue tant que le profil limité a trop peu de titres`() = runBlocking {
        val row = UhdRow((1..70).map { UhdTitle(MediaItem(it, MediaType.MOVIE, "$it", null, null, "", null, null), null, UhdSteps(0.0, 0.0, 0.0, null)) })
        row.more { all -> all.filter { it.id % 5 == 0 } }
        assertEquals(12 to 60, row.items.size to row.next)
        row.more { all -> all.filter { it.id % 5 == 0 } }
        assertEquals(14, row.items.size)
    }
}
