package com.movix.tv.data.local

import com.movix.tv.Fixtures
import com.movix.tv.raw
import com.movix.tv.str
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Test

class NextContentTest {
    @Test
    fun `lecture du réglage`() = Fixtures("episode-suivant").each("lire") { c ->
        val got = NextContent.of(c.raw("stored"))
        val want = c.getValue("expected").jsonObject
        assertEquals(
            listOf(want.str("trigger") == "segment", want.str("thresholdMode") == "percentage", want.str("percentage"), want.str("timeBeforeEnd"), want.str("autoplaySeconds")),
            listOf(got.onCredits, got.byPercentage, "${got.percentage}", "${got.timeBeforeEnd}", "${got.autoplaySeconds}"),
        )
    }

    @Test
    fun `moment de la proposition`() = Fixtures("episode-suivant").each("moment") { c ->
        val got = NextContent.of(c.raw("stored")).due(c.str("creditsStart")?.toDouble(), c.str("position")!!.toDouble(), c.str("duration")!!.toDouble())
        assertEquals(c.str("due"), "$got")
    }

    @Test
    fun `un choix garde les autres champs`() = Fixtures("episode-suivant").each("ecrire") { c ->
        val changes = c.getValue("changes").jsonObject.map { it.key to it.value }.toTypedArray()
        assertEquals(c.getValue("saved"), Json.parseToJsonElement(NextContent.of(c.raw("stored")).with(*changes)))
    }
}
