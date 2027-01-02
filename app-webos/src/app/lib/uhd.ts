import { estimateRates, UhdRates } from '../../../../src/components/uhd/uhdProgress';
import { readUhdBoard, UhdBoard, UhdQuality, UhdTitle, UhdUpcoming } from '../../../../src/utils/uhdBoard';
import { uiLang } from './i18n';
import { api } from './service';
import { allowed, Item } from './tmdb';

/** Rangée lue par paquets : pour un profil limité, chaque titre demande sa fiche à TMDB. */
export interface UhdRow {
  titles: UhdTitle[];
  items: Item[];
  /** Premier titre pas encore lu. */
  next: number;
}
const BATCH = 20;
const ENOUGH = 10;

export const uhdBoard = async (quality: UhdQuality): Promise<UhdBoard> => readUhdBoard(await api(`api/vodix/4k?quality=${quality}&lang=${uiLang()}`));

const toItem = (x: UhdTitle): Item => ({ id: x.tmdb, type: x.kind, title: x.title, overview: x.overview || '', poster: x.poster, backdrop: x.backdrop, year: x.year || '', rating: 0 });

export async function moreTitles(row: UhdRow, permitted = allowed): Promise<UhdRow> {
  let { items, next } = row;
  const before = items.length;
  while (next < row.titles.length && items.length < before + ENOUGH) {
    items = items.concat(await permitted(row.titles.slice(next, next + BATCH).map(toItem)));
    next += BATCH;
  }
  return { ...row, items, next };
}

export interface UhdPage {
  board: UhdBoard;
  movies: UhdRow;
  series: UhdRow;
  soon: UhdRow;
}
export async function uhdPage(quality: UhdQuality): Promise<UhdPage> {
  const board = await uhdBoard(quality);
  const of = (kind: string) => board.available.filter((x) => x.kind === kind);
  const [movies, series, soon] = await Promise.all([of('movie'), of('tv'), board.upcoming].map((titles) => moreTitles({ titles, items: [], next: 0 })));
  return { board, movies, series, soon };
}

/** Avancement des titres en route, par clé ; les vitesses viennent de deux lectures. */
export interface Progress {
  [key: string]: { steps: UhdUpcoming; rates: UhdRates; at: number };
}
export const progressOf = (upcoming: UhdUpcoming[], before: Progress, at = Date.now()): Progress =>
  upcoming.reduce((all: Progress, steps) => {
    const key = `${steps.kind}:${steps.tmdb}`;
    all[key] = { steps, at, rates: estimateRates(before[key] || null, { steps, at }) };
    return all;
  }, {});
