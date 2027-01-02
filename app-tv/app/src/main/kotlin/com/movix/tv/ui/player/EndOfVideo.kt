package com.movix.tv.ui.player

/** Vidéo au bout : lancer la suite, laisser sa carte, ou fermer. Cas communs aux télés : `tests/fixtures/fin-video.json`. */
enum class EndOfVideo {
    SUITE, CARTE, FERME;

    companion object {
        fun of(next: Boolean, autoplay: Boolean, film: Boolean = false): EndOfVideo = when {
            next -> if (autoplay) SUITE else CARTE
            film -> CARTE
            else -> FERME
        }
    }
}
