package com.movix.tv.data.tmdb

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File

/** Règle commune à toutes les plateformes : `tests/fixtures/saisons.json`, à la racine du dépôt. */
class SeasonsTest {
    @Test
    fun `saisons - cas communs`() {
        val file = generateSequence(File("").absoluteFile) { it.parentFile }.map { File(it, "tests/fixtures/saisons.json") }.first { it.exists() }
        Json.parseToJsonElement(file.readText()).jsonArray.map { it.jsonObject }.forEach { c ->
            val details = TmdbDetails(id = 1, name = "S", seasons = Json.decodeFromJsonElement<List<TmdbSeasonSummary>>(c.getValue("seasons")))
            val expected = c.getValue("expected").jsonArray.map { it.jsonPrimitive.int }
            assertEquals(c.getValue("name").jsonPrimitive.content, expected, details.toDetails(MediaType.TV).seasonNumbers)
        }
    }
}
