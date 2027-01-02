import { hasLatinTitle } from '../../../../src/utils/calendarRules';
import { SuggestionAnswers, suggestionSearches } from '../../../../src/utils/suggestionQuiz';
import { discover, Filter, lucky } from './explore';
import { Item, keyOf, list } from './tmdb';

export const shuffled = <T,>(all: T[]): T[] => all.map((x) => ({ x, at: Math.random() })).sort((a, b) => a.at - b.at).map((e) => e.x);

/** Pages au hasard parmi les vingt premières ; un profil limité en a moins, d'où la première en secours. */
export async function popular(filters: Filter[]): Promise<ReturnType<typeof lucky<Item>>> {
  const specs = filters.map((f) => discover(f));
  const found: Array<Item[] | null> = [];
  for (const page of shuffled(Array.from({ length: 19 }, (_x, n) => n + 2)).slice(0, 2).concat(1)) {
    found.push(...(await Promise.all(specs.map((spec) => list(spec, page).then((p) => p.items, () => null)))));
    if (lucky(found).pool.length >= 30) break;
  }
  const got = lucky(found);
  return { pool: shuffled(got.pool), error: got.error };
}

/** Un titre pour ces réponses, jamais un de [seen] ; rien ne convient : un titre au hasard, du même type. */
export async function suggest(answers: SuggestionAnswers, seen: string[]): Promise<{ item?: Item; error: 'down' | 'none' | null }> {
  const fresh = (items: Item[]) => items.filter((i) => seen.indexOf(keyOf(i)) < 0);
  const searches = suggestionSearches(answers);
  for (const { type, page, params } of searches) {
    const spec = { id: `suggestion-${JSON.stringify(params)}-${type}`, fr: '', en: '', path: `/discover/${type}`, type, params, described: true };
    const items = await list(spec, page).then((p) => p.items, () => []);
    const { pool } = lucky([fresh(items).filter((i) => hasLatinTitle(i.title))]);
    if (pool.length) return { item: shuffled(pool)[0], error: null };
  }
  const { pool, error } = await popular([{ type: searches[0].type, minRating: 6 }]);
  return { item: fresh(pool)[0] || pool[0], error };
}
