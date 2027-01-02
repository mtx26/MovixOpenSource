import { useEffect, useRef, useSyncExternalStore } from 'react';
import { useTranslation } from 'react-i18next';
import { qualityName } from '../utils/qualityRule';
import { getMeasure, measuredHeight, onMeasure } from '../utils/sourceQuality';
import { measureInBackground, stopMeasuring, type Probe } from '../utils/sourceQualitySort';

/**
 * Qualité d'un lien à écrire à côté de sa source : « … » pendant la mesure,
 * « 1080p », « Ne répond pas », ou `null` si rien ne se sait.
 */
export function useMeasuredQuality(url?: string | null): string | null {
  const { t } = useTranslation();
  const measure = useSyncExternalStore(onMeasure, () => getMeasure(url ?? ''));
  if (measure === 'pending') return '…';
  if (measure === 'dead') return t('watch.sourceNotResponding');
  const height = measuredHeight(url);
  return height ? qualityName(height) : null;
}

/** Mesure les sources d'une page une fois la vidéo lancée ([ready]) ; tout s'arrête quand on la quitte. */
export function useBackgroundMeasures(probes: Probe[], ready: boolean, playingUrl?: string | null): void {
  const latest = useRef(probes);
  latest.current = probes;
  // Le lien en cours de lecture est lu par le lecteur lui-même.
  const key = ready ? probes.map(({ url }) => url).filter((url) => url && url !== playingUrl).join('\n') : '';
  useEffect(() => {
    if (key) measureInBackground(latest.current.filter(({ url }) => url !== playingUrl));
  }, [key, playingUrl]);
  useEffect(() => stopMeasuring, []);
}
