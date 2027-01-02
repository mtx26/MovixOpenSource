package com.movix.tv.data.explore

import com.movix.tv.Fixtures
import com.movix.tv.list
import com.movix.tv.str
import java.time.Instant
import java.time.ZoneId
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Test

class SuggestionsTest {
    @Test
    fun `recherches du questionnaire`() = Fixtures("suggestions").each("recherches") { c ->
        val given = c.getValue("answers").jsonObject.mapValues { (_, v) -> v.jsonArray.map { it.jsonPrimitive.content } }
        val answers = Suggestions.QUESTIONS.flatMap { q -> q.options.filter { it.value in given[q.id].orEmpty() } }
        val want = c.list("searches").map { it.jsonObject }.map { s -> Triple(s.str("type"), s.str("page"), s.getValue("params").jsonObject.mapValues { it.value.jsonPrimitive.content }) }
        assertEquals(want, Suggestions.searches(answers, Instant.parse(c.str("now")), ZoneId.of("UTC")).map { Triple(it.type.path, "${it.page}", it.params) })
    }
}
