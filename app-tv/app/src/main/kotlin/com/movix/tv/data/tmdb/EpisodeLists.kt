package com.movix.tv.data.tmdb

import java.time.LocalDate

/**
 * Listes d'épisodes d'une série : TMDB, TVmaze (21 chapitres au lieu de 10 épisodes) ou le découpage de Netflix.
 * Mêmes règles et mêmes réglages que `src/utils/tvmazeEpisodes.ts`.
 */
class EpisodeLists(
    private val tmdb: Map<Int, Int>,
    private val tvmaze: List<Listed> = emptyList(),
    private val netflix: List<Listed> = emptyList(),
    private val onNetflix: Boolean = false,
) {
    enum class Kind(val label: String) { TMDB("TMDB"), TVMAZE("TVmaze"), NETFLIX("Netflix") }

    class Listed(val season: Int, val episode: Episode)

    /** Choix enregistré. [TVMAZE] : seulement quand ses numéros vont avec ceux de TMDB ; [ALL] : toujours. */
    private enum class Source(val key: String) { TVMAZE("tvmaze"), ALL("tvmaze_all"), TMDB("tmdb"), NETFLIX("netflix") }

    private fun list(kind: Kind) = when (kind) { Kind.TMDB -> emptyList(); Kind.TVMAZE -> tvmaze; Kind.NETFLIX -> netflix }

    private fun counts(list: List<Listed>) = list.groupingBy { it.season }.eachCount()

    private val known = tmdb.filter { it.key >= 1 && it.value > 0 }

    /** Épisodes d'une saison ; vide : la liste ne l'a pas, TMDB la donne. */
    fun episodes(kind: Kind, season: Int): List<Episode> = list(kind).filter { it.season == season }.map { it.episode }.sortedBy { it.number }

    /** Listes à proposer : TMDB, et celles qui comptent autrement. */
    val options: List<Kind> = Kind.entries.filter { it == Kind.TMDB || (list(it).isNotEmpty() && counts(list(it)) != known) }

    /** Mêmes saisons, et au moins un épisode de plus sur TVmaze : sinon les sources, numérotées comme TMDB, ne suivraient pas. */
    private val compatible = counts(tvmaze).let { found -> known.isNotEmpty() && found.keys == known.keys && known.all { found.getValue(it.key) >= it.value } && found != known }

    private fun resolve(source: Source, values: Map<String, String>): Kind = when (source) {
        Source.NETFLIX -> if (netflix.isEmpty()) resolve(general(values), values) else Kind.NETFLIX
        Source.TVMAZE -> if (compatible) Kind.TVMAZE else Kind.TMDB
        Source.ALL -> if (tvmaze.isEmpty()) Kind.TMDB else Kind.TVMAZE
        Source.TMDB -> Kind.TMDB
    }

    /** Une série Netflix suit d'office son découpage, sauf avec le choix général « TMDB ». */
    private fun usual(values: Map<String, String>): Kind {
        val source = general(values)
        return if (source != Source.TMDB && onNetflix && netflix.isNotEmpty()) Kind.NETFLIX else resolve(source, values)
    }

    /** Liste d'une série : son propre choix, sinon le choix général. */
    fun kind(show: Int, values: Map<String, String>): Kind = sourceOf(values[key(show)])?.let { resolve(it, values) } ?: usual(values)

    /** Valeur à enregistrer pour montrer [kind] ; `null` : le choix général y mène déjà. */
    fun choice(kind: Kind, values: Map<String, String>): String? = if (usual(values) == kind) null else when (kind) {
        Kind.TMDB -> Source.TMDB
        Kind.TVMAZE -> Source.ALL
        Kind.NETFLIX -> Source.NETFLIX
    }.key

    /** Nombre de saisons et d'épisodes d'une liste, épisodes spéciaux à part. */
    fun size(kind: Kind): Pair<Int, Int> = shownCounts(kind, tmdb).filter { it.key > 0 && it.value > 0 }.let { it.size to it.values.sum() }

    /** TVmaze complète TMDB ; Netflix remplace toutes ses saisons. */
    private fun shownCounts(kind: Kind, from: Map<Int, Int>) = (if (kind == Kind.NETFLIX) emptyMap() else from) + counts(list(kind)).ifEmpty { from }

    /** Fiche avec les saisons, les nombres d'épisodes et le dernier épisode sorti de la liste montrée ; l'alerte, elle, suit toujours TMDB. */
    fun apply(kind: Kind, d: Details, today: String = LocalDate.now().toString()): Details {
        if (kind == Kind.TMDB) return d
        val list = list(kind)
        val counts = counts(list)
        val aired = list.filter { l -> l.episode.airDate?.let { it <= today } ?: d.ended }
        val kept = d.seasonNumbers.filter { kind != Kind.NETFLIX && it !in counts }
        val started = kept - d.upcomingSeasons
        val seasons = (kept + counts.keys).sorted()
        val last = d.lastAired?.takeIf { it.first in kept }
        return d.copy(
            seasonNumbers = seasons,
            // Les noms suivent le découpage de TMDB.
            seasonNames = emptyMap(),
            upcomingSeasons = (seasons - started.toSet() - aired.map { it.season }.toSet()).toSet(),
            episodeCounts = shownCounts(kind, d.episodeCounts),
            airedEpisodes = aired.size + started.sumOf { d.episodeCounts[it] ?: 0 },
            lastAired = (aired.map { it.season to it.episode.number } + listOfNotNull(last)).maxWithOrNull(compareBy({ it.first }, { it.second })) ?: d.lastAired,
        )
    }

    companion object {
        const val KEY = "settings_episode_list_source"
        fun key(show: Int) = "${KEY}_tv_$show"

        private fun sourceOf(value: String?) = Source.entries.firstOrNull { it.key == value }

        private fun general(values: Map<String, String>) = sourceOf(values[KEY])?.takeIf { it != Source.NETFLIX } ?: Source.TVMAZE

        /** Le choix « TMDB » n'a pas besoin de TVmaze. */
        fun needed(show: Int, values: Map<String, String>) = (sourceOf(values[key(show)]) ?: general(values)) != Source.TMDB
    }
}
