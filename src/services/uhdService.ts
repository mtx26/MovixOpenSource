import axios from 'axios';
import { readUhdBoard, type UhdBoard, type UhdQuality } from '@/utils/uhdBoard';

export type * from '@/utils/uhdBoard';

const MAIN_API = import.meta.env.VITE_MAIN_API || '';

/** Tableau d'une liste de la page sur Vodix (titres TMDB dans la langue demandée). */
export async function fetchUhdBoard(lang: 'fr' | 'en', quality: UhdQuality, signal?: AbortSignal): Promise<UhdBoard> {
  const params: Record<string, string> = {};
  if (lang === 'en') params.lang = lang;
  if (quality !== '4k') params.quality = quality;
  const { data } = await axios.get<Partial<UhdBoard>>(`${MAIN_API}/api/vodix/4k`, {
    params: Object.keys(params).length ? params : undefined,
    timeout: 20000,
    signal,
  });
  return readUhdBoard(data);
}
