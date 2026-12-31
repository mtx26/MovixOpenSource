import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { nextAnimeSource, orderAnimeSources } from '../src/utils/animeSources.ts';
import { sourceFunction } from './helpers/sourceFunction.mjs';

const PAGE = 'src/pages/Watch/WatchAnime.tsx';
const source = (url: string, language: string, isM3u8 = true) => ({ url, language, isM3u8 });
const urls = (list: Array<{ url: string }>) => list.map(({ url }) => url);

test('la langue voulue, puis la VF, puis le reste ; les flux avant les pages', () => {
  const sources = [
    source('vo', 'vo'), source('vf', 'VF'), source('page', 'vostfr', false), source('b', 'vostfr'), source('a', 'vostfr'),
  ];
  assert.deepEqual(urls(orderAnimeSources(sources, 'vostfr')), ['b', 'a', 'page', 'vf', 'vo']);
});

test("l'ordre réglé par la personne passe avant tout hébergeur favori", () => {
  const sources = [source('voe', 'vostfr'), source('vidmoly', 'vostfr'), source('sibnet', 'vostfr')];
  assert.deepEqual(urls(orderAnimeSources(sources, 'vostfr')), ['voe', 'vidmoly', 'sibnet']);
});

test('jamais deux fois une source en panne, puis plus rien', () => {
  const sources = [source('a', 'vostfr'), source('b', 'vostfr')];
  assert.equal(nextAnimeSource(sources, 'vostfr', new Set(['a']))?.url, 'b');
  assert.equal(nextAnimeSource(sources, 'vostfr', new Set(['a', 'b'])), null);
});

test('une source casse : la page lance la suivante, le dit, puis ouvre la liste à la fin', () => {
  const played: string[] = [];
  const messages: string[] = [];
  let menu = false;
  const failedSourcesRef = { current: new Set<string>() };
  const fail = (url: string) => sourceFunction(PAGE, 'handleSourceError', {
    useCallback: (callback: unknown) => callback,
    hlsPlayerSrc: url,
    selectedSource: source(url, 'vostfr'),
    selectedLanguage: 'vf',
    videoSources: [source('vf', 'vf'), source('a', 'vostfr'), source('b', 'vostfr')],
    failedSourcesRef,
    nextAnimeSource,
    playAnimeSource: (next: { url: string }) => played.push(next.url),
    toast: (message: string) => messages.push(message),
    t: (key: string) => key,
    setShowEmbedQuality: (open: boolean) => { menu = open; },
  })();

  fail('a');
  fail('b');
  assert.deepEqual(played, ['b', 'vf']);
  assert.deepEqual(messages, ['watch.sourceFailedNext', 'watch.sourceFailedNext']);
  assert.equal(menu, false);
  fail('vf');
  assert.deepEqual(played, ['b', 'vf']);
  assert.equal(menu, true);
});

test("ouvrir ou quitter un anime n'écrit aucune marque « Vu »", () => {
  const page = readFileSync(new URL(`../${PAGE}`, import.meta.url), 'utf8');
  assert.doesNotMatch(page, /useWatchStatus|toggleWatched|beforeunload/);
});

test('anime : ni sous-titres en ligne ni passages, rangés selon les numéros de TMDB', () => {
  const query = (isAnime: boolean) => sourceFunction('src/components/HLSPlayer.tsx', 'externalQuery', {
    useMemo: (make: () => unknown) => make(), isAnime, tvShowId: '37854', seasonNumber: 2, episodeNumber: 1, movieId: undefined,
  });
  assert.equal(query(true), null);
  assert.deepEqual(query(false), { type: 'tv', tmdbId: '37854', season: 2, episode: 1 });
  const player = readFileSync(new URL('../src/components/HLSPlayer.tsx', import.meta.url), 'utf8');
  assert.match(player, /enabled: !isWatchPartyGuest && !disableSegmentSkips && !isAnime,/);
});
