/** Dernière liste ouverte dans le direct, sur cet appareil. */
export const LIVE_TV_LAST_CATALOG_KEY = 'movix_live_tv_last_catalog';

/** Favoris sans la chaîne retirée : une chaîne peut avoir plusieurs serveurs, tous partent. */
export const withoutFavorites = <T extends { key: string }>(favorites: readonly T[], removed: readonly string[]): T[] =>
  favorites.filter((favorite) => !removed.includes(favorite.key));

/** Liste montrée à l'ouverture : la dernière regardée, sinon la première gratuite, sinon la première. */
export function startCatalog<T extends { id: string }>(
  catalogs: readonly T[],
  last: string | null,
  isAccessible: (id: string) => boolean,
  isFree: (id: string) => boolean,
): T | undefined {
  return catalogs.find((catalog) => catalog.id === last && isAccessible(catalog.id))
    ?? catalogs.find((catalog) => isFree(catalog.id))
    ?? catalogs[0];
}

/** Genres présents, le plus fourni d'abord, comme sur les télés. */
export function genresByCount(genres: ReadonlyArray<string | null | undefined>): string[] {
  const count = new Map<string, number>();
  for (const genre of genres) if (genre) count.set(genre, (count.get(genre) ?? 0) + 1);
  return [...count.keys()].sort((a, b) => count.get(b)! - count.get(a)! || (a < b ? -1 : 1));
}
