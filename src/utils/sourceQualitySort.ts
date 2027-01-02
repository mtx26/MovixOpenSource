import { detectHoster } from './hosterRegistry';
import { loadHlsModule } from './loadHlsModule';
import { sortHostersByPriority } from './sourceAutoSelect';
import { getSourcePriorityPrefs } from './sourcePriorityPrefs';
import { forgetUnknownMeasures, getMeasure, setMeasure, type Measure, type QualityItem } from './sourceQuality';
import { isHevcPlayable } from './videoCodecSupport';
import type { TopLevelSourceId } from '../types/sourcePriority';

/** Attente au plus avant de lancer la vidéo, comme sur les télés. */
const LAUNCH_WAIT_MS = 4000;
/** Au-delà, le lien ne répond pas. */
const LINK_TIMEOUT_MS = 12000;
/** Peu de mesures à la fois une fois la vidéo lancée, pour ne pas gêner la lecture. */
const BACKGROUND_PROBES = 2;

/** Un film en 1920×800 est un 1080p dont on a retiré les bandes noires. */
const equivalentHeight = (width = 0, height = 0): number =>
  Math.max(height, Math.round((width * 9) / 16));

const heightsOf = (sizes: Array<{ width?: number; height?: number }>): number[] =>
  sizes.map(({ width, height }) => equivalentHeight(width, height)).filter((height) => height > 0);

async function probeHls(url: string, signal: AbortSignal): Promise<Measure> {
  const { default: Hls } = await loadHlsModule();
  if (signal.aborted) return 'dead';
  if (!Hls.isSupported()) return [];
  return new Promise((resolve) => {
    const hls = new Hls({ autoStartLoad: false });
    const finish = (measure: Measure | Promise<Measure>) => {
      signal.removeEventListener('abort', onAbort);
      hls.destroy();
      resolve(measure);
    };
    const onAbort = () => finish('dead');
    signal.addEventListener('abort', onAbort);
    hls.on(Hls.Events.MANIFEST_PARSED, (_event, { levels }) => {
      const playable = isHevcPlayable()
        ? levels
        : levels.filter((level) => !/^(hvc|hev|dvh)/.test(level.videoCodec ?? ''));
      finish(playable.length > 0 ? heightsOf(playable) : 'unreadable');
    });
    hls.on(Hls.Events.ERROR, (_event, { fatal, details, response }) => {
      if (!fatal) return;
      // Le lien répond, mais ce n'est pas une liste HLS : c'est un fichier.
      if (details === Hls.ErrorDetails.MANIFEST_PARSING_ERROR) finish(probeFile(url, signal));
      // 429 : trop de demandes, le lien n'est pas mort.
      else finish(response?.code === 429 ? [] : 'dead');
    });
    hls.loadSource(url);
  });
}

function probeFile(url: string, signal: AbortSignal): Promise<Measure> {
  return new Promise((resolve) => {
    const video = document.createElement('video');
    const finish = (measure: Measure) => {
      signal.removeEventListener('abort', onAbort);
      video.onloadedmetadata = null;
      video.onerror = null;
      video.removeAttribute('src');
      video.load();
      resolve(measure);
    };
    const onAbort = () => finish('dead');
    signal.addEventListener('abort', onAbort);
    video.preload = 'metadata';
    video.muted = true;
    video.onloadedmetadata = () => finish(heightsOf([{ width: video.videoWidth, height: video.videoHeight }]));
    video.onerror = () => finish('dead');
    video.src = url;
  });
}

export type Probe = { url?: string | null; isFile?: boolean };

const FILE_URL = /\.(mp4|mkv|webm|avi|mov|m4v)(\?|$)/i;
const isFileUrl = (url: string, fallback = false): boolean => !/\.m3u8/i.test(url) && (fallback || FILE_URL.test(url));

async function probe(url: string, isFile: boolean, signal: AbortSignal): Promise<Measure> {
  if (!isFile) return probeHls(url, signal);
  const measure = await probeFile(url, signal);
  // Adresse sans extension : ce qui n'est pas un fichier est peut-être une liste HLS.
  return measure === 'dead' && !signal.aborted && !FILE_URL.test(url) ? probeHls(url, signal) : measure;
}

/** Mesures en cours : arrêtées toutes ensemble quand on quitte l'épisode. */
let session = new AbortController();
const running = new Map<string, Promise<void>>();
let waiting: Array<{ url: string; isFile: boolean }> = [];
let backgroundRunning = 0;

/** Une seule mesure par lien : une demande pendant la mesure attend la même. */
function measure(url: string, isFile: boolean): Promise<void> {
  const current = running.get(url);
  if (current) return current;
  const { signal } = session;
  const own = new AbortController();
  const stop = () => own.abort();
  signal.addEventListener('abort', stop);
  const timer = setTimeout(stop, LINK_TIMEOUT_MS);
  setMeasure(url, 'pending');
  const task = probe(url, isFile, own.signal)
    .catch((): Measure => [])
    .then((result) => {
      clearTimeout(timer);
      signal.removeEventListener('abort', stop);
      if (signal.aborted) return;
      running.delete(url);
      // Le lecteur a pu lire ce lien entre-temps : ce qu'il a vu prime.
      if (getMeasure(url) === 'pending') setMeasure(url, result);
    });
  running.set(url, task);
  return task;
}

/** Liens à mesurer, une fois chacun ; [withPending] : aussi ceux dont la mesure est en cours. */
const unmeasured = (probes: Probe[], withPending = false): Array<{ url: string; isFile: boolean }> => {
  const found = new Map<string, boolean>();
  for (const { url, isFile } of probes) {
    if (!url || url === '#') continue;
    const known = getMeasure(url);
    if (!known || (withPending && known === 'pending')) found.set(url, isFileUrl(url, isFile));
  }
  return [...found].map(([url, isFile]) => ({ url, isFile }));
};

/** Avant le lancement : tout à la fois, 4 s au plus ; ce qui reste finit en arrière-plan. */
async function measureForLaunch(probes: Probe[]): Promise<void> {
  const tasks = unmeasured(probes, true).map(({ url, isFile }) => measure(url, isFile));
  if (tasks.length === 0) return;
  let timer: ReturnType<typeof setTimeout> | undefined;
  await Promise.race([
    Promise.all(tasks),
    new Promise<void>((resolve) => { timer = setTimeout(resolve, LAUNCH_WAIT_MS); }),
  ]);
  clearTimeout(timer);
}

function runWaiting(): void {
  while (backgroundRunning < BACKGROUND_PROBES && waiting.length > 0) {
    const { url, isFile } = waiting.shift()!;
    // Déjà lu entre-temps, par le lecteur ou par un lancement.
    if (getMeasure(url) !== 'pending') continue;
    const { signal } = session;
    backgroundRunning += 1;
    void measure(url, isFile).then(() => {
      if (signal.aborted) return;
      backgroundRunning -= 1;
      runWaiting();
    });
  }
}

/** Une fois la vidéo lancée : les sources pas encore mesurées, peu à la fois. */
export function measureInBackground(probes: Probe[]): void {
  const added = unmeasured(probes);
  waiting.push(...added);
  added.forEach(({ url }) => setMeasure(url, 'pending'));
  runWaiting();
}

/** Changement d'épisode ou fermeture : tout s'arrête, et un lien muet aura une nouvelle chance. */
export function stopMeasuring(): void {
  session.abort();
  session = new AbortController();
  running.clear();
  waiting = [];
  backgroundRunning = 0;
  forgetUnknownMeasures();
}

interface MeasurableSources<H, B, M> {
  nexus_hls: H[];
  bravo: B[];
  mp4: M[];
}

/**
 * Mesure les sources directes allumées, puis trie chaque liste : le lancement,
 * le menu du lecteur et le passage au lien suivant suivent ainsi le même ordre.
 */
export async function sortSourcesByQuality<
  H extends QualityItem, B extends QualityItem, M extends QualityItem,
>(sources: MeasurableSources<H, B, M>): Promise<MeasurableSources<H, B, M>> {
  const enabled = new Set(
    getSourcePriorityPrefs().categories.moviesTv.sourceOrder.filter((e) => e.enabled).map((e) => e.id),
  );
  const probesOf = (id: keyof typeof sources, isFile: boolean): Probe[] =>
    enabled.has(id) ? sources[id].map((item: QualityItem) => ({ url: item.url, isFile })) : [];
  await measureForLaunch([
    ...probesOf('nexus_hls', false),
    ...probesOf('bravo', false),
    ...probesOf('mp4', true),
  ]);
  return {
    nexus_hls: sortByQuality(sources.nexus_hls, 'nexus_hls'),
    bravo: sortByQuality(sources.bravo, 'bravo'),
    mp4: sortByQuality(sources.mp4, 'mp4'),
  };
}

/** Animés : les flux que Movix joue lui-même. */
export const directAnimeProbes = (sources: Array<{ url: string; isM3u8?: boolean }>): Probe[] =>
  sources.filter(({ isM3u8 }) => isM3u8).map(({ url }) => ({ url, isFile: true }));

export const measureDirectSources = (sources: Array<{ url: string; isM3u8?: boolean }>): Promise<void> =>
  measureForLaunch(directAnimeProbes(sources));

export function sortByQuality<T extends QualityItem>(items: T[], topLevel: TopLevelSourceId): T[] {
  const { patternOverrides, customHosters } = getSourcePriorityPrefs();
  const options = { patternOverrides, customHosters };
  const typed = items.map((item) => ({
    ...item,
    type: (item as { seekKind?: string }).seekKind
      ? 'seekstreaming'
      : detectHoster(item.url ?? '', options) ?? detectHoster(item.label ?? '', options) ?? 'unknown',
    original: item,
  }));
  return sortHostersByPriority(typed as (typeof typed[number] & { language?: string; category?: string })[], {
    category: 'moviesTv', topLevel,
  }).map(({ original }) => original);
}
