/** Vidéo au bout : lancer la suite, laisser sa carte (toujours après un film : la suite de sa saga ou « Tu pourrais aimer »), ou fermer. Cas communs aux télés : `tests/fixtures/fin-video.json`. */
export const endOfVideo = (next: boolean, autoplay: boolean, film = false): 'suite' | 'carte' | 'ferme' => (next ? (autoplay ? 'suite' : 'carte') : film ? 'carte' : 'ferme');
