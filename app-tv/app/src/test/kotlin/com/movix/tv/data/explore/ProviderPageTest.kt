package com.movix.tv.data.explore

import com.movix.tv.Fixtures
import com.movix.tv.data.tmdb.MediaItem
import com.movix.tv.data.tmdb.MediaType
import com.movix.tv.list
import com.movix.tv.str
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Test

/** Règle commune à toutes les plateformes : `tests/fixtures/plateforme.json`. */
class ProviderPageTest {
    @Test
    fun `rangées - cas communs`() = Fixtures("plateforme").each("rows") { c ->
        val titles = c.list("titles").map { it.jsonObject }.map { t ->
            val item = MediaItem(
                t.str("id")!!.toInt(), MediaType.entries.first { it.path == t.str("type") }, t.str("title")!!, t.str("poster"), null,
                t.str("overview")!!, t.str("rating")!!.toDouble(), null, date = t.str("date"),
            )
            ProviderPage.Title(item, t.list("genres").map { it.jsonPrimitive.int }, t.str("popularity")!!.toDouble())
        }
        val want = c.list("rows").map { it.jsonObject }.map { r -> r.str("id") to r.list("items").map { it.jsonPrimitive.int } }
        assertEquals(want, ProviderPage.rows(titles).map { r -> r.id to r.items.map { it.id } })
    }
}
