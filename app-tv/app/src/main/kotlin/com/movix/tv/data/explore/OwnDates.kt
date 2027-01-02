package com.movix.tv.data.explore

import com.movix.tv.data.tmdb.MediaType
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/** Date ajoutée au calendrier sur le site ou l'iPhone ; [custom] : nom libre de la catégorie « Autre ». */
data class OwnDate(val entry: String, val title: String, val poster: String?, val time: String?, val category: Category, val custom: String?) {
    enum class Category { MOVIE, TV, ANIME, DOCUMENTARY, OTHER }
}

/** Dates personnelles, comme `src/utils/calendarEntries.ts` (cas communs : `tests/fixtures/dates-estime-affiche.json`). La télé les montre, sans les changer. */
object OwnDates {
    const val KEY = "movixCalendarEntries"
    private val TIME = Regex("^([01]\\d|2[0-3]):[0-5]\\d$")
    private val DAY = Regex("^\\d{4}-\\d{2}-\\d{2}$")
    /** Longueur que le site laisse saisir. */
    private const val CUSTOM_MAX = 24

    /** Sorties de [from] à [to] ; sans fiche liée, `id` vaut 0. Une entrée illisible n'efface pas les autres. */
    fun events(raw: String?, from: String, to: String): List<CalendarEvent> {
        val entries = raw?.let { runCatching { Json.parseToJsonElement(it) }.getOrNull() } as? JsonArray ?: return emptyList()
        val days = generateSequence(LocalDate.parse(from)) { it.plusDays(1) }.takeWhile { it <= LocalDate.parse(to) }.toList()
        return entries.filterIsInstance<JsonObject>().flatMap { e -> read(e, days) }
    }

    private fun JsonObject.text(name: String) = (this[name] as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull?.trim()?.ifEmpty { null }
    private fun day(text: String?) = text?.takeIf(DAY::matches)?.let { runCatching { LocalDate.parse(it) }.getOrNull() }

    private fun read(e: JsonObject, days: List<LocalDate>): List<CalendarEvent> {
        val id = e.text("id") ?: return emptyList()
        val title = e.text("title") ?: return emptyList()
        val start = day(e.text("date")) ?: return emptyList()
        val until = day(e.text("recurrenceUntil"))
        val category = OwnDate.Category.entries.firstOrNull { it.name.lowercase() == e.text("category") } ?: OwnDate.Category.OTHER
        val link = e["link"] as? JsonObject
        val type = MediaType.entries.firstOrNull { it.path == link?.text("mediaType") }
        val linked = type?.let { (link?.get("tmdbId") as? JsonPrimitive)?.contentOrNull?.toIntOrNull() }
        // Un 31 saute les mois courts, un 29 février les années courtes.
        fun falls(d: LocalDate) = d >= start && (until == null || d <= until) && when (e.text("recurrence")) {
            "weekly" -> ChronoUnit.DAYS.between(start, d) % 7 == 0L
            "monthly" -> d.dayOfMonth == start.dayOfMonth
            "yearly" -> d.dayOfMonth == start.dayOfMonth && d.month == start.month
            else -> d == start
        }
        val own = OwnDate(
            id, title, if (linked != null) link?.text("posterPath") else null, e.text("time")?.takeIf(TIME::matches), category,
            e.text("customCategory")?.take(CUSTOM_MAX)?.takeIf { category == OwnDate.Category.OTHER },
        )
        return days.filter(::falls).map { CalendarEvent("$it", if (linked != null) type!! else MediaType.MOVIE, linked ?: 0, CalendarEvent.Kind.OWN, mine = true, own = own) }
    }
}
