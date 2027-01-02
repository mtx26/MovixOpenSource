import catalog from '../data/rows.json';
import { readLocalStorage, removeLocalStorage, writeLocalStorage } from './browserStorage';

/** Rangées de l'accueil, au même format et avec les mêmes règles que les applis. */
export interface HomeRows {
  /** Rangées dans l'ordre voulu ; les autres suivent dans l'ordre par défaut. */
  order: string[];
  hidden: string[];
}

/** Rangées propres au site, absentes de la liste commune. */
export const RESUME_ROW = 'reprendre';
export const TEAM_ROW = 'equipe';

export const HOME_ROWS_KEY = 'settings_home_rows';
export const HOME_ROWS_EVENT = 'home_rows_changed';
/** Ancien réglage « Masquer les plateformes » : vaut tant que les rangées n'ont pas été rangées. */
const OLD_PLATFORMS_KEY = 'settings_hide_streaming_platforms';

export const DEFAULT_HOME = [RESUME_ROW, ...catalog.pages.home.flatMap((id) => (id === 'sagas' ? [id, TEAM_ROW] : [id]))];
const CHOICES = [...new Set([...DEFAULT_HOME, ...catalog.homeExtras])];

const strings = (value: unknown): string[] => (Array.isArray(value) ? value.filter((item) => typeof item === 'string') : []);

export function readHomeRows(read: (key: string) => string | null = readLocalStorage): HomeRows {
  const raw = read(HOME_ROWS_KEY);
  if (raw === null) return { order: [], hidden: read(OLD_PLATFORMS_KEY) === 'true' ? ['plateformes'] : [] };
  try {
    const value = JSON.parse(raw);
    return { order: strings(value?.order), hidden: strings(value?.hidden) };
  } catch {
    return { order: [], hidden: [] };
  }
}

/** `null` : disposition par défaut. Faux si l'enregistrement est refusé. */
export function saveHomeRows(rows: HomeRows | null): boolean {
  const saved = rows
    ? writeLocalStorage(HOME_ROWS_KEY, JSON.stringify(rows))
    : removeLocalStorage(HOME_ROWS_KEY) && removeLocalStorage(OLD_PLATFORMS_KEY);
  if (saved) window.dispatchEvent(new Event(HOME_ROWS_EVENT));
  return saved;
}

const picked = (rows: HomeRows) => [...new Set(rows.order)].filter((id) => CHOICES.includes(id));

/** Rangées affichées. Jamais vide : tout caché redonne la disposition par défaut. */
export function visibleHomeRows(rows: HomeRows): string[] {
  const shown = [...new Set([...picked(rows), ...DEFAULT_HOME])].filter((id) => !rows.hidden.includes(id));
  return shown.length > 0 ? shown : DEFAULT_HOME;
}

/** Ordre complet montré dans les réglages : celui du réglage, puis les autres rangées proposées. */
export const homeOrder = (rows: HomeRows): string[] => [...new Set([...picked(rows), ...CHOICES])];

/** Réglage qui affiche exactement les rangées de `visible`, dans l'ordre `order`. */
export const customHomeRows = (order: string[], visible: string[]): HomeRows => ({ order, hidden: order.filter((id) => !visible.includes(id)) });
