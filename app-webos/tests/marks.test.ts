import './setup';
import { deepStrictEqual as same } from 'node:assert';
import { test } from 'node:test';
import * as marks from '../src/app/lib/marks';
import * as store from '../src/app/lib/store';
import type { Item } from '../src/app/lib/tmdb';

(globalThis as any).location = { search: '' };
/** Saison que TMDB ne donne pas. */
let missing = 0;
(globalThis as any).fetch = async (_url: string, o: any) => {
  const season = Number((/\/season\/(\d+)/.exec(JSON.parse(o.body).url) || [])[1]);
  const body = season
    ? { season_number: season, episodes: [1, 2, 3].map((n) => ({ season_number: season, episode_number: n, air_date: season === 3 && n === 3 ? '2999-01-01' : '2020-01-01' })) }
    : { status: 'Returning Series', seasons: [0, 1, 2, 3].map((n) => ({ season_number: n, episode_count: 3 })) };
  return { ok: true, json: async () => ({ status: season && season === missing ? 503 : 200, body: JSON.stringify(body) }) };
};
const show = (id: number) => ({ id, type: 'tv', title: 'Série', poster: null }) as Item;
const seen = (id: number) => Object.keys(store.json<any>(`watched_episodes_tv_${id}`, {})).sort();

test('Marquer vu jusqu’ici : S3 É2 marque les saisons 1 et 2, puis S3 É1 et É2', async () => {
  same(await marks.markUpTo(show(71), 3, 2), true);
  same(seen(71), ['S1E1', 'S1E2', 'S1E3', 'S2E1', 'S2E2', 'S2E3', 'S3E1', 'S3E2']);
});
test('Marquer vu jusqu’ici : une saison ne se charge pas, rien n’est marqué', async () => {
  missing = 1;
  same(await marks.markUpTo(show(72), 3, 2), false);
  same(seen(72), []);
});
