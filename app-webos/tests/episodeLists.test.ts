import './setup';
import { deepStrictEqual as same, strictEqual as eq } from 'node:assert';
import { test } from 'node:test';
import * as lists from '../src/app/lib/episodeLists';
import * as store from '../src/app/lib/store';

(globalThis as any).dispatchEvent = () => true;
const list = (season: number, count: number, date = '2026-01-05') =>
  Array.from({ length: count }, (_x, n) => ({ id: n, season, number: n + 1, name: `É${n + 1}`, airdate: date, runtime: 15, image: null, summary: '' }));
const show = { status: 'Returning Series', seasons: [{ season_number: 0, episode_count: 2 }, { season_number: 1, episode_count: 10, air_date: '2026-01-05' }], last_episode_to_air: { season_number: 1, episode_number: 10 } };
const d = { id: 7, seasons: [], specials: true, aired: 10, lastAired: null } as any;

test('liste d’épisodes : TVmaze suivi d’office quand ses saisons vont avec TMDB, puis le choix de la série', () => {
  const l: lists.Lists = { show, tmdbCounts: { 0: 2, 1: 10 }, tvmaze: list(1, 21) };
  same(lists.options(l), ['tmdb', 'tvmaze']);
  eq(lists.kindOf(7, l), 'tvmaze');
  same([lists.size(l, 'tmdb'), lists.size(l, 'tvmaze')], [{ seasons: 1, episodes: 10 }, { seasons: 1, episodes: 21 }]);
  const seen = lists.withList(d, l);
  same([seen.seasons[0].count, seen.aired, seen.lastAired, seen.specials], [21, 21, { season: 1, episode: 21 }, true]);
  lists.choose(7, l, 'tmdb');
  eq(store.get('settings_episode_list_source_tv_7'), 'tmdb');
  eq(lists.kindOf(7, l), 'tmdb');
  eq(lists.withList(d, l), d);
  // Le choix général y mène déjà : l'exception est retirée.
  lists.choose(7, l, 'tvmaze');
  eq(store.get('settings_episode_list_source_tv_7'), null);
});
test('liste d’épisodes : Netflix remplace toutes les saisons, et un épisode à venir n’est pas compté', () => {
  const l: lists.Lists = { show, tmdbCounts: { 0: 2, 1: 10 }, netflix: list(1, 5).concat(list(2, 5), list(3, 4, '2999-01-01')), onNetflix: true };
  eq(lists.kindOf(7, l), 'netflix');
  const seen = lists.withList(d, l);
  same([seen.seasons.map((s) => [s.number, s.count, s.upcoming]), seen.aired, seen.specials], [[[1, 5, false], [2, 5, false], [3, 4, true]], 10, false]);
});
test('liste d’épisodes : rien à choisir sans TVmaze, ou si elle compte pareil', () => {
  same(lists.options(null), []);
  same(lists.options({ show, tmdbCounts: { 1: 10 }, tvmaze: list(1, 10) }), ['tmdb']);
});
