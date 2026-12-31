// Saisons montrées et comptées. Module commun au site et à l'appli LG
// (`app-webos`) : sans import ni DOM. Android TV a la même règle dans
// `Seasons.kt`. Cas communs : `tests/fixtures/saisons.json`.

export interface SeasonSummary {
  season_number: number;
  episode_count?: number;
  air_date?: string | null;
}

export interface SeasonShow {
  status?: string;
  last_episode_to_air?: { season_number: number } | null;
  next_episode_to_air?: { season_number: number; episode_number: number; air_date?: string | null } | null;
}

/** Jour de l'appareil, au format de TMDB. */
export const localDay = (now = Date.now()): string => {
  const d = new Date(now);
  const two = (n: number) => (n < 10 ? `0${n}` : `${n}`);
  return `${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())}`;
};

/** TMDB annonce des saisons à venir encore vides : elles n'apparaissent pas. */
export const hasEpisodes = (season: SeasonSummary): boolean => (season.episode_count ?? 0) > 0;

/** Saisons à montrer, sans les épisodes spéciaux (saison 0). */
export const shownSeasons = <T extends SeasonSummary>(seasons: readonly T[] | null | undefined): T[] =>
  (seasons ?? []).filter((season) => season.season_number > 0 && hasEpisodes(season));

/**
 * Premier épisode sorti ? La date de la saison peut précéder celle de cet
 * épisode, et manque sur de vieilles séries : le prochain épisode, le dernier
 * diffusé, puis une série terminée, le disent aussi.
 */
export const seasonStarted = (season: SeasonSummary, show: SeasonShow, today = localDay()): boolean => {
  const next = show.next_episode_to_air;
  if (next?.season_number === season.season_number && next.episode_number === 1 && next.air_date && next.air_date > today) return false;
  if (season.air_date && season.air_date <= today) return true;
  if (show.last_episode_to_air && season.season_number <= show.last_episode_to_air.season_number) return true;
  return !season.air_date && (show.status === 'Ended' || show.status === 'Canceled');
};

/** Saisons à compter : celles dont le premier épisode est sorti. */
export const countedSeasons = <T extends SeasonSummary>(
  show: SeasonShow & { seasons?: readonly T[] | null },
  today = localDay(),
): T[] => shownSeasons(show.seasons).filter((season) => seasonStarted(season, show, today));
