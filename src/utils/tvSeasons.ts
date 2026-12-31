// Saisons comptées et montrées. Même règle sur les télés ; cas communs :
// `tests/fixtures/saisons.json`.

interface SeasonSummary {
  season_number: number;
  episode_count?: number;
}

/** TMDB annonce des saisons à venir encore vides : elles n'apparaissent pas. */
export const hasEpisodes = (season: SeasonSummary): boolean => (season.episode_count ?? 0) > 0;

/** Saisons à compter : celles qui ont un épisode, sans les épisodes spéciaux (saison 0). */
export const countedSeasons = <T extends SeasonSummary>(seasons: readonly T[] | undefined): T[] =>
  (seasons ?? []).filter((season) => season.season_number > 0 && hasEpisodes(season));
