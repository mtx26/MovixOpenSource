package com.movix.tv.ui.person

import android.content.Context
import com.movix.tv.R
import com.movix.tv.data.tmdb.EpisodeDates
import com.movix.tv.data.tmdb.PersonPage
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/** Naissance, décès et métier accordés au genre TMDB. Mêmes règles et mêmes mots que `personLabels.ts` du site. */
object PersonWords {
    /** « Née le 27 décembre 1995 » ou « Né le … · Mort le … ». */
    fun life(context: Context, page: PersonPage): String? {
        fun say(day: LocalDate?, base: Int, female: Int, male: Int) = day?.let {
            val text = when (page.gender) { 1 -> female; 2 -> male; else -> base }
            context.getString(text, it.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.LONG).withLocale(EpisodeDates.locale(context))))
        }
        return listOfNotNull(
            say(page.birthday, R.string.person_born, R.string.person_born_female, R.string.person_born_male),
            say(page.deathday, R.string.person_died, R.string.person_died_female, R.string.person_died_male),
        ).joinToString(" · ").ifEmpty { null }
    }

    /** Un métier inconnu garde le mot de TMDB. */
    fun profession(context: Context, page: PersonPage): String? = job(page.department, page.gender)?.let(context::getString) ?: page.department

    internal fun job(department: String?, gender: Int): Int? {
        val (base, female, neutral) = when (department) {
            "Acting" -> Triple(R.string.person_job_acting, R.string.person_job_acting_female, R.string.person_job_acting_neutral)
            "Directing" -> Triple(R.string.person_job_directing, R.string.person_job_directing_female, R.string.person_job_directing_neutral)
            "Production" -> Triple(R.string.person_job_production, R.string.person_job_production_female, R.string.person_job_production_neutral)
            "Creator" -> Triple(R.string.person_job_creator, R.string.person_job_creator_female, R.string.person_job_creator_neutral)
            "Writing" -> same(R.string.person_job_writing)
            "Sound" -> same(R.string.person_job_sound)
            "Camera" -> same(R.string.person_job_camera)
            "Editing" -> same(R.string.person_job_editing)
            "Art" -> same(R.string.person_job_art)
            "Costume & Make-Up" -> same(R.string.person_job_costume)
            "Visual Effects" -> same(R.string.person_job_visual_effects)
            "Lighting" -> same(R.string.person_job_lighting)
            "Crew" -> same(R.string.person_job_crew)
            else -> return null
        }
        return when (gender) { 1 -> female; 3 -> neutral; else -> base }
    }

    private fun same(text: Int) = Triple(text, text, text)
}
