package com.movix.tv.data.explore

import com.movix.tv.Fixtures
import com.movix.tv.str
import java.time.Instant
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Test

class CommentsTest {
    private val cases = Fixtures("commentaires")

    @Test
    fun `âge d'un message`() = cases.each("age") { c ->
        assertEquals(TimeAgo(TimeAgo.Unit.valueOf(c.str("unit")!!.uppercase()), c.str("count")!!.toInt()), TimeAgo.of(Instant.parse(c.str("at")).toEpochMilli(), Instant.parse(c.str("now")).toEpochMilli()))
    }

    @Test
    fun `commentaire lu`() = cases.each("lecture") { c ->
        val want = (c.getValue("comment").takeIf { it != JsonNull } as JsonObject?)?.let {
            Comment(
                it.str("id")!!.toInt(), it.str("author")!!, it.str("avatar"), it.str("vip") == "true", it.str("admin") == "true", it.str("spoiler") == "true",
                it.str("text")!!, it.str("likes")!!.toInt(), it.str("replies")!!.toInt(), it.str("at")!!.toLong(),
            )
        }
        assertEquals(want, Comment.of(c.getValue("raw").jsonObject))
    }

    @Test
    fun `montrés ou non`() = cases.each("montres") { c ->
        assertEquals(c.str("shown") == "true", Comment.shown(c.getValue("values").jsonObject.mapValues { it.value.jsonPrimitive.content }, c.str("age")!!.toInt()))
    }
}
