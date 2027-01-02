package com.movix.tv.data.explore

import com.movix.tv.data.tmdb.MediaType
import com.movix.tv.data.tmdb.RowSpec
import java.time.Instant
import java.time.ZoneId

/** [genres] : genres de films TMDB ; [years] : première et dernière année, `null` jusqu'à aujourd'hui. */
data class SuggestionOption(val value: String, val genres: List<Int> = emptyList(), val length: String? = null, val years: Pair<Int, Int?>? = null)

data class SuggestionQuestion(val id: String, val options: List<SuggestionOption>, val many: Boolean = false)

/** Une recherche TMDB `/discover`. */
data class SuggestionSearch(val type: MediaType, val page: Int, val params: Map<String, String>) {
    fun spec() = RowSpec(id = "suggestion", title = "", titleEn = "", path = "/discover/${type.path}", fallbackType = type, params = { params }, described = true)
}

/** Questionnaire de « Suggestions », la règle du site (`suggestionQuiz.ts`). */
object Suggestions {
    private fun option(value: String, vararg genres: Int) = SuggestionOption(value, genres.toList())

    val QUESTIONS = listOf(
        SuggestionQuestion("mood", listOf(option("happy", 35, 12, 16), option("sad", 18, 10749), option("relaxed", 35, 10751, 99), option("excited", 28, 12, 53))),
        SuggestionQuestion("company", listOf(option("alone", 53, 9648, 27, 878), option("partner", 10749, 35, 18), option("friends", 35, 28, 12, 27), option("family", 10751, 16, 12, 14))),
        SuggestionQuestion(
            "genres",
            listOf(
                option("action", 28), option("adventure", 12), option("animation", 16), option("comedy", 35), option("crime", 80), option("documentary", 99),
                option("drama", 18), option("family", 10751), option("fantasy", 14), option("history", 36), option("horror", 27), option("music", 10402),
                option("mystery", 9648), option("romance", 10749), option("scifi", 878), option("thriller", 53), option("war", 10752), option("western", 37),
            ),
            many = true,
        ),
        SuggestionQuestion("duration", listOf(SuggestionOption("any")) + listOf("short", "medium", "long", "series").map { SuggestionOption(it, length = it) }),
        SuggestionQuestion(
            "era",
            listOf(
                SuggestionOption("recent", years = 2020 to null), SuggestionOption("modern", years = 2010 to 2019), SuggestionOption("2000s", years = 2000 to 2009),
                SuggestionOption("90s", years = 1990 to 1999), SuggestionOption("80s", years = 1980 to 1989), SuggestionOption("classic", years = 1900 to 1979), SuggestionOption("any"),
            ),
        ),
        SuggestionQuestion("intention", listOf(option("learn", 99, 36, 878), option("escape", 14, 12, 878, 10752), option("laugh", 35, 10402), option("netflix", 10749, 18, 53))),
    )

    /** TMDB classe autrement les genres des séries ; un genre absent d'ici n'y existe pas. */
    private val TV_GENRES = listOf(16, 18, 35, 37, 80, 99, 9648, 10751).associateWith { it } + mapOf(12 to 10759, 28 to 10759, 14 to 10765, 878 to 10765, 10752 to 10768)
    private val RUNTIMES = mapOf(
        "short" to mapOf("with_runtime.lte" to "90"),
        "medium" to mapOf("with_runtime.gte" to "90", "with_runtime.lte" to "120"),
        "long" to mapOf("with_runtime.gte" to "120"),
    )

    /** Recherches à essayer dans l'ordre, jusqu'au premier titre qui convient : les trois genres les plus cités, puis le premier seul. */
    fun searches(answers: Collection<SuggestionOption>, now: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()): List<SuggestionSearch> {
        val length = answers.firstNotNullOfOrNull { it.length }
        val years = answers.firstNotNullOfOrNull { it.years }
        val type = if (length == "series") MediaType.TV else MediaType.MOVIE
        val genres = answers.flatMap { it.genres }.mapNotNull { if (type == MediaType.TV) TV_GENRES[it] else it }
            .groupingBy { it }.eachCount().entries.sortedWith(compareBy({ -it.value }, { it.key })).take(3).map { it.key }
        val date = if (type == MediaType.MOVIE) "primary_release_date" else "first_air_date"
        fun search(ids: List<Int>, votes: Int, page: Int) = SuggestionSearch(type, page, buildMap {
            put("sort_by", "popularity.desc")
            put("include_adult", "false")
            put("vote_count.gte", "$votes")
            put("$date.lte", listOfNotNull(Explore.day(now, zone), years?.second?.let { "$it-12-31" }).min())
            years?.let { put("$date.gte", "${it.first}-01-01") }
            putAll(RUNTIMES[length].orEmpty())
            if (ids.isNotEmpty()) put("with_genres", ids.joinToString(","))
        })
        return (1..3).map { search(genres, 50, it) } + if (genres.size > 1) listOf(search(genres.take(1), 100, 1)) else emptyList()
    }
}
