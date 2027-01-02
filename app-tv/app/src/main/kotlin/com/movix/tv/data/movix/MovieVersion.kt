package com.movix.tv.data.movix

import androidx.annotation.StringRes
import com.movix.tv.R
import com.movix.tv.data.tmdb.MediaItem
import com.movix.tv.data.tmdb.MediaType

/**
 * Autre version d'un film (ressortie enrichie, version longue), absente de TMDB.
 * Copie de `src/config/movieVersions.ts` : le film TMDB donne les infos et
 * l'historique, [linksId] les seuls liens de cette version.
 */
class MovieVersion(val tmdbId: Int, val linksId: Int, @StringRes val name: Int, val runtime: Int?) {
    companion object {
        private val ALL = listOf(MovieVersion(299534, 1825463, R.string.version_encore, 184))

        fun of(item: MediaItem): List<MovieVersion> = if (item.type == MediaType.MOVIE) ALL.filter { it.tmdbId == item.id } else emptyList()
    }
}
