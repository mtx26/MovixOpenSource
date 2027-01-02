import './setup';
import { deepStrictEqual as same } from 'node:assert';
import { test } from 'node:test';
import cases from '../../tests/fixtures/dates-estime-affiche.json';
import * as explore from '../src/app/lib/explore';
import * as library from '../src/app/lib/library';
import { roomPoster } from '../src/app/lib/party';
import { followedCodes } from '../src/app/lib/sharedLists';
import * as store from '../src/app/lib/store';
import { merge } from '../src/app/lib/syncMerge';

const fill = (values: { [key: string]: string }) => {
  Object.keys(store.all()).forEach((k) => store.set(k, null, true));
  Object.keys(values).forEach((k) => store.set(k, values[k], true));
};
for (const c of cases.own)
  test(c.name, () => {
    fill({ movixCalendarEntries: JSON.stringify(c.entries) });
    same(
      explore.ownEvents(c.from, c.to).map(({ day, title, time, category, custom, type, id, poster }) => ({ day, title, time: time || null, category, custom: custom || null, type, id, poster })),
      c.events as any,
    );
  });
for (const c of cases.estimate as any[])
  test(c.name, () => {
    const at = c.at && { season: c.at[0], episode: c.at[1] };
    fill(c.local ? { progress_7: '{"position":5,"duration":6000}' } : {});
    same(library.estimate(c.type, 7, { episodes: [], season: null, episode: null, ...c.server }, at), c.percent);
  });
for (const c of cases.roomPoster) test(c.name, () => same(roomPoster(c.raw), c.path));

test('Date personnelle : jamais effacée par une sortie du même titre, et rangée par catégorie', () => {
  fill({ movixCalendarEntries: JSON.stringify([{ id: 'a', title: 'Anime', date: '2026-03-10', category: 'anime', link: { mediaType: 'movie', tmdbId: 5 } }, { id: 'b', title: 'Concert', date: '2026-03-10', category: 'other' }]) });
  const own = explore.ownEvents('2026-03-01', '2026-03-31');
  const out = { day: '2026-03-10', type: 'movie' as const, id: 5, kind: 'anime' as const, label: '1', lang: 'VF', mine: false };
  same(explore.calendar<explore.Event>([own, [out]], '2026-03-01', '2026-03-31')[0].events.map((e) => e.kind), ['own', 'own', 'anime']);
  same(own.map((e) => [explore.isAbout(e, 'movie'), explore.isAbout(e, 'tv')]), [[false, true], [false, false]]);
});
test('Progression remise à zéro : un épisode, ou toute la série, jamais une autre', () => {
  const values = { progress_tv_12_s1_e1: '{}', progress_tv_12_s2_e3: '{}', progress_tv_123_s1_e1: '{}', progress_12: '{}' };
  fill(values);
  library.resetProgress('tv', 12, 1, 1);
  same(Object.keys(store.all()).sort(), ['progress_12', 'progress_tv_123_s1_e1', 'progress_tv_12_s2_e3']);
  fill(values);
  library.resetProgress('tv', 12, 1, 1, true);
  same(Object.keys(store.all()).sort(), ['progress_12', 'progress_tv_123_s1_e1']);
});
test('Dates et listes suivies : reçues du compte, jamais renvoyées', () => {
  const r = merge({ shared_list_favorites: '[1]' }, { shared_list_favorites: '[]', movixCalendarEntries: '[]' }, {});
  same([r.apply, r.send], [{ shared_list_favorites: '[]', movixCalendarEntries: '[]' }, []]);
  fill({ shared_list_favorites: '[{"shareCode":"abcd"},{"x":1},null]' });
  same(followedCodes(), ['abcd']);
});
