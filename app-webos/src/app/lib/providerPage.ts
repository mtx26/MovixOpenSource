import { makeExclusiveCategories } from '../../../../src/utils/exclusiveCategories';
import { discover } from './explore';
import { allowed, Item, keyOf, tmdb, toItem } from './tmdb';

/** Page d'une plateforme : mêmes règles et mêmes rangées que le site (`ProviderContent.tsx`). Cas communs : `tests/fixtures/plateforme.json`. */
export interface Title extends Item {
  genres: number[];
  popularity: number;
}
export interface ProviderRow {
  /** `trending`, `tv`, `movie`, `best`, ou le numéro d'un genre. */
  id: string;
  items: Title[];
}
const LEAST = 4;
const LONGEST = 15;
const PAGES = 3;

export function providerRows(titles: Title[]): ProviderRow[] {
  const seen = new Set<string>();
  const all = titles
    // Titre resté en chinois : TMDB n'a pas de traduction.
    .filter((i) => i.poster && i.overview && !/[\u4e00-\u9fff]/.test(i.title) && !seen.has(keyOf(i)) && !!seen.add(keyOf(i)))
    .sort((a, b) => b.popularity - a.popularity);
  const recent = (type: string) => all.filter((i) => i.type === type && i.date).sort((a, b) => (a.date! < b.date! ? 1 : a.date! > b.date! ? -1 : 0));
  const row = (id: string, items: Title[]) => ({ id, title: '', items: items.slice(0, LONGEST) });
  const ids = Array.from(new Set(all.reduce((l: number[], i) => l.concat(i.genres), []))).sort((a, b) => a - b);
  const genres = ids.map((g) => row(String(g), all.filter((i) => i.genres.indexOf(g) >= 0))).filter((r) => r.items.length >= LEAST).sort((a, b) => b.items.length - a.items.length).slice(0, 8);
  const wanted = [row('tv', recent('tv')), row('movie', recent('movie')), ...genres, row('best', all.slice().sort((a, b) => b.rating - a.rating))].filter((r) => r.items.length >= LEAST);
  // Un titre n'est que dans une rangée, la première qui le veut ; les tendances, elles, montrent toujours les leurs.
  const rows = makeExclusiveCategories(wanted, { minItems: LEAST, limit: 10 }).map(({ id, items }) => ({ id, items }));
  return all.length ? [{ id: 'trending', items: all.slice(0, 10) }].concat(rows) : [];
}
/** Trois premières pages de films et de séries, permises au profil ; une page en panne est laissée de côté. */
export async function providerPage(provider: number): Promise<ProviderRow[]> {
  const asked = (['movie', 'tv'] as const).reduce((l: Array<Promise<Title[] | null>>, type) => {
    const spec = discover({ type, provider });
    return l.concat(
      Array.from({ length: PAGES }, (_x, n) =>
        tmdb(spec.path, { ...spec.params, page: String(n + 1) }).then(
          (r) => ((r.results || []) as any[]).map((x) => ({ ...toItem(x, type)!, genres: x.genre_ids || [], popularity: x.popularity || 0 })),
          () => null,
        ),
      ),
    );
  }, []);
  const pages = await Promise.all(asked);
  if (pages.every((p) => !p)) throw new Error('plateforme');
  return providerRows((await allowed(pages.reduce((l: Title[], p) => l.concat(p || []), []))) as Title[]);
}
