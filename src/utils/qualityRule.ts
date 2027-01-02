// Règle de qualité commune au site et à l'appli LG, sans dépendance. Android TV et
// Apple TV la réécrivent ; tests/fixtures/sources.json vérifie que toutes disent pareil.

/** `manual` = « Auto » : la plus haute qualité jusqu'à 1080p, l'ordre des sources départage. */
export const QUALITY_SORTS = ['manual', 'best', 'lowest'] as const;
export type QualitySort = typeof QUALITY_SORTS[number];

/** Qualités maximales proposées, 0 = sans limite. */
export const MAX_QUALITIES = [0, 1080, 720, 480] as const;
export type MaxQuality = typeof MAX_QUALITIES[number];

/** Un « 1080p » peut mesurer 1088 : on coupe à mi-chemin de la classe au-dessus. */
const CEILINGS: Record<MaxQuality, number> = { 0: Infinity, 1080: 1259, 720: 899, 480: 527 };

export const isOverLimit = (height: number | null, limit: MaxQuality): boolean => (height ?? 0) > CEILINGS[limit];

/** Hauteur que le lecteur choisira dans un flux : la meilleure sous la limite, sinon la plus basse. */
export function playedHeight(heights: number[], limit: MaxQuality): number {
  const allowed = heights.filter((height) => !isOverLimit(height, limit));
  return allowed.length > 0 ? Math.max(...allowed) : Math.min(...heights);
}

/** Limite suivie au lancement : « Auto » s'arrête à 1080p. */
export const launchLimit = (sort: QualitySort, limit: MaxQuality): MaxQuality => (sort === 'manual' && limit === 0 ? 1080 : limit);

/**
 * Clé de tri d'une source : sous la limite selon [sort], puis hauteur inconnue, puis
 * au-dessus de la limite (la plus basse d'abord), puis lien muet ou illisible.
 * En `manual`, la limite est 1080p au plus, et les hauteurs d'une même classe sont à égalité.
 */
export function qualityKey(
  height: number | null, dead: boolean, sort: QualitySort, limit: MaxQuality,
): [rank: number, value: number] {
  if (dead) return [3, 0];
  const max = launchLimit(sort, limit);
  if (isOverLimit(height, max)) return [2, height!];
  if (!height) return [1, 0];
  if (sort === 'manual') {
    if (height > CEILINGS[720]) return [0, -1080];
    return [0, height > CEILINGS[480] ? -720 : -height];
  }
  return [0, sort === 'lowest' ? height : -height];
}

/** Classe de qualité la plus proche : 972 → 1080p, 2160 → 4K. */
export function qualityName(height: number): string {
  const nearest = [2160, 1440, 1080, 720, 576, 480, 360, 240]
    .reduce((a, b) => (Math.abs(b - height) < Math.abs(a - height) ? b : a));
  return nearest === 2160 ? '4K' : `${nearest}p`;
}
