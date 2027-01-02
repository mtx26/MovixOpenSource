import {
  isOverLimit, MAX_QUALITIES, playedHeight as playedHeightUnder, qualityKey, type MaxQuality, type QualitySort,
} from './qualityRule.ts';

export interface QualityItem {
  url?: string | null;
  label?: string | null;
  quality?: string | null;
  language?: string | null;
  category?: string | null;
  isVostfr?: boolean;
}

/** Propre à l'appareil : hors des préfixes que `syncStorage` envoie au compte. */
const MAX_QUALITY_KEY = 'movix_max_quality';

export function getMaxQuality(): MaxQuality {
  try {
    const stored = Number(localStorage.getItem(MAX_QUALITY_KEY));
    return MAX_QUALITIES.find((quality) => quality === stored) ?? 0;
  } catch {
    return 0;
  }
}

/**
 * Ce qu'on sait d'un lien : mesure en cours, muet, illisible par cet appareil,
 * ou les hauteurs lues dans le flux (vide : elles n'y sont pas écrites).
 */
export type Measure = 'pending' | 'dead' | 'unreadable' | number[];
const measures = new Map<string, Measure>();
const listeners = new Set<() => void>();

export const getMeasure = (url: string): Measure | undefined => measures.get(url);

/** `undefined` oublie le lien : il pourra être mesuré à nouveau. */
export function setMeasure(url: string, measure: Measure | undefined): void {
  if (measure) measures.set(url, measure);
  else measures.delete(url);
  listeners.forEach((listener) => listener());
}

/** Oublie ce qui n'a rien donné : mesures coupées et liens muets. */
export function forgetUnknownMeasures(): void {
  for (const [url, measure] of measures) {
    if (measure === 'pending' || measure === 'dead' || measure.length === 0) measures.delete(url);
  }
  listeners.forEach((listener) => listener());
}

export function onMeasure(listener: () => void): () => void {
  listeners.add(listener);
  return () => { listeners.delete(listener); };
}

/** Hauteur mesurée, selon la limite de l'appareil : 0 = muet ou illisible, `undefined` = inconnue. */
export function measuredHeight(url?: string | null): number | undefined {
  const measure = measures.get(url ?? '');
  if (measure === 'dead' || measure === 'unreadable') return 0;
  return Array.isArray(measure) && measure.length > 0 ? playedHeight(measure) : undefined;
}

export function setMaxQuality(quality: MaxQuality): void {
  if (quality) localStorage.setItem(MAX_QUALITY_KEY, String(quality));
  else localStorage.removeItem(MAX_QUALITY_KEY);
}

/** Hauteur que le lecteur choisira dans un flux, sur cet appareil. */
export const playedHeight = (heights: number[]): number => playedHeightUnder(heights, getMaxQuality());

/** Hauteur annoncée par un texte (« 4K », « WEB-DL 1080p »), 0 si aucune. */
export function heightOf(quality: unknown): number {
  const text = String(quality ?? '').toLowerCase();
  if (/2160|4k|uhd/.test(text)) return 2160;
  const match = /(\d{3,4})p/.exec(text);
  return match ? Number(match[1]) : 0;
}

/** La hauteur mesurée prime sur le libellé du site. */
function sourceHeight(item: QualityItem): number {
  return measuredHeight(item.url)
    ?? (heightOf(item.quality) || heightOf(item.label));
}

const versionText = (item: QualityItem): string =>
  [item.language, item.category, item.label].filter(Boolean).join(' ').toLowerCase();

/** Version annoncée VOSTFR. MULTI n'en est pas une, même si son libellé cite les deux. */
export function isVostfrSource(item: QualityItem): boolean {
  const text = versionText(item);
  return !/multi/.test(text) && (!!item.isVostfr || /vostfr/.test(text));
}

/** Langue annoncée (`vf`, `vostfr`, `vo`…). `undefined` : MULTI ou inconnue. */
export function sourceLanguage(item: QualityItem): string | undefined {
  const text = versionText(item);
  if (/multi/.test(text)) return undefined;
  if (isVostfrSource(item)) return 'vostfr';
  if (/\b(vf[fqi]?|(true)?french|fran[cç]ais)\b/.test(text)) return 'vf';
  return /\b(vo|vj|va|vkr|vcn)\b/.exec(text)?.[1];
}

/** Rang de langue. MULTI : rang 0, rien ne dit que la langue voulue manque. */
function languageRank(item: QualityItem, languages: readonly string[]): number {
  if (/multi/.test(versionText(item))) return 0;
  const language = sourceLanguage(item);
  // Langue non annoncée : après les langues voulues, avant celles qui sont éteintes.
  if (!language) return languages.length;
  const rank = languages.indexOf(language);
  return rank === -1 ? languages.length + 1 : rank;
}

export const compareLanguages = (
  a: QualityItem, b: QualityItem, languages: readonly string[],
): number => languageRank(a, languages) - languageRank(b, languages);

export const isItemOverLimit = (item: QualityItem): boolean => isOverLimit(sourceHeight(item), getMaxQuality());

export function compareHeights(a: QualityItem, b: QualityItem, sort: QualitySort): number {
  const [[rankA, valueA], [rankB, valueB]] = [a, b].map((item) =>
    qualityKey(sourceHeight(item), measuredHeight(item.url) === 0, sort, getMaxQuality()));
  return rankA - rankB || valueA - valueB;
}
