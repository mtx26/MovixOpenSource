import { getTvAiringSchedule } from '../../../../src/services/tvAiringService';
import { localDay } from '../../../../src/utils/tvSeasons';
import { EpisodeListKind, episodeListChoice, episodeListStorage, getEpisodeListSource, getShowEpisodeList, groupTvmazeSeasons, isTvmazeListDifferent, setEpisodeListSource, ShowEpisodeLists } from '../../../../src/utils/tvmazeEpisodes';
import { getJson, HttpError } from './service';
import * as store from './store';
import { Details, Episode, episodes, seasonFacts, tmdb } from './tmdb';

/** Listes d'épisodes d'une série : TMDB, TVmaze ou le découpage de Netflix. Règles et réglages du site (`tvmazeEpisodes.ts`). */
episodeListStorage.get = store.get;
episodeListStorage.set = (key, value) => store.set(key, value);

export type Kind = EpisodeListKind;
export const NAMES: { [kind in Kind]: string } = { tmdb: 'TMDB', tvmaze: 'TVmaze', netflix: 'Netflix' };
/** TVmaze lent : la fiche et la lecture ne l'attendent pas. */
const WAIT_MS = 4000;
const read = (path: string) =>
  getJson(`https://api.tvmaze.com${path}`, { timeoutMs: 5000 }).catch((e) => {
    if (e instanceof HttpError && e.status === 404) return null;
    throw e;
  });

/** Fiche TMDB d'une série et ses autres listes. */
export interface Lists extends ShowEpisodeLists {
  show: any;
}
/** `null` : série inconnue de TVmaze, ou TVmaze en panne ; TMDB reste alors la seule liste. */
export async function load(id: number): Promise<Lists | null> {
  const work = async () => {
    const show = await tmdb(`/tv/${id}`, { append_to_response: 'external_ids' });
    const found = await getTvAiringSchedule(show.external_ids, read);
    if (!found) return null;
    const tmdbCounts: { [season: number]: number } = {};
    ((show.seasons || []) as any[]).forEach((s) => (tmdbCounts[s.season_number] = s.episode_count || 0));
    return { show, tmdbCounts, tvmaze: found.episodeList, netflix: found.netflixEpisodeList, onNetflix: found.onNetflix };
  };
  return Promise.race([work().catch(() => null), new Promise<null>((ok) => setTimeout(() => ok(null), WAIT_MS))]);
}
const listOf = (l: Lists, kind: Kind) => (kind === 'tmdb' ? [] : (kind === 'netflix' ? l.netflix : l.tvmaze) || []);
/** Liste montrée : le choix fait pour la série, sinon le choix général. */
export const kindOf = (id: number, l: Lists | null): Kind => (l ? getShowEpisodeList(id, l) : 'tmdb');
/** Garde le choix pour cette série ; le choix général y mène déjà : rien à garder. */
export const choose = (id: number, l: Lists, kind: Kind) => setEpisodeListSource(id, episodeListChoice(kind, l));
/** Listes à proposer : TMDB, et celles qui comptent autrement. Une seule : rien à choisir. */
export const options = (l: Lists | null): Kind[] => (!l ? [] : (['tmdb', 'tvmaze', 'netflix'] as Kind[]).filter((k) => k === 'tmdb' || isTvmazeListDifferent(l.tmdbCounts, listOf(l, k))));
/** Saisons et épisodes d'une liste, épisodes spéciaux à part. */
export function size(l: Lists, kind: Kind): { seasons: number; episodes: number } {
  const counts = patched(l, kind).seasons.filter((s: any) => s.season_number > 0 && s.episode_count > 0).map((s: any) => s.episode_count);
  return { seasons: counts.length, episodes: counts.reduce((a: number, b: number) => a + b, 0) };
}

/** Fiche TMDB avec les saisons de la liste [kind] : TVmaze complète TMDB, Netflix remplace toutes ses saisons. Les noms, eux, suivent le découpage de TMDB. */
function patched(l: Lists, kind: Kind, today = localDay()): any {
  if (kind === 'tmdb') return l.show;
  const found = groupTvmazeSeasons(listOf(l, kind));
  const kept = kind === 'netflix' ? [] : ((l.show.seasons || []) as any[]).filter((s) => !found[s.season_number]).map((s) => ({ ...s, name: '' }));
  const added = Object.keys(found).map((n) => ({ season_number: Number(n), episode_count: found[Number(n)].length, air_date: found[Number(n)][0].air_date || null }));
  const ended = l.show.status === 'Ended' || l.show.status === 'Canceled';
  const last = l.show.last_episode_to_air;
  const aired = Object.keys(found)
    .reduce((all: any[], n) => all.concat(found[Number(n)].filter((e) => (e.air_date ? e.air_date <= today : ended))), [])
    .concat(last && kept.some((s) => s.season_number === last.season_number) ? last : [])
    .sort((a, b) => a.season_number - b.season_number || a.episode_number - b.episode_number);
  return { ...l.show, seasons: kept.concat(added).sort((a, b) => a.season_number - b.season_number), last_episode_to_air: aired[aired.length - 1] || last, next_episode_to_air: null };
}
/** Fiche avec les saisons et le nombre d'épisodes de la liste montrée ; l'alerte, elle, suit toujours TMDB. */
export const withList = (d: Details, l: Lists | null, kind = kindOf(d.id, l)): Details => (l && kind !== 'tmdb' ? { ...d, ...seasonFacts(patched(l, kind)) } : d);
/** Le choix « TMDB » n'a pas besoin de TVmaze. */
const loadIfUsed = async (id: number) => (getEpisodeListSource(id) === 'tmdb' ? null : load(id));
export const series = async (d: Details): Promise<Details> => withList(d, await loadIfUsed(d.id));
/** Épisodes d'une saison dans la liste montrée. */
export async function listedEpisodes(id: number, season: number, known?: Lists | null): Promise<Episode[]> {
  const l = known === undefined ? await loadIfUsed(id) : known;
  const found = l && groupTvmazeSeasons(listOf(l, kindOf(id, l)))[season];
  if (!found) return episodes(id, season);
  return found.map((e) => ({ number: e.episode_number, title: e.name, overview: e.overview, still: e.still_url, runtime: e.runtime || 0, airDate: e.air_date }));
}
/** Lecture de TMDB pour « Vu » : mêmes réponses, avec les saisons et les épisodes de la liste montrée. */
export async function listedTmdb(id: number): Promise<(path: string) => Promise<any>> {
  const l = await loadIfUsed(id);
  const kind = kindOf(id, l);
  if (!l || kind === 'tmdb') return (path) => tmdb(path);
  const found = groupTvmazeSeasons(listOf(l, kind));
  return async (path) => {
    const season = /\/season\/(\d+)$/.exec(path);
    if (!season) return patched(l, kind);
    return found[Number(season[1])] ? { season_number: Number(season[1]), episodes: found[Number(season[1])] } : tmdb(path);
  };
}
