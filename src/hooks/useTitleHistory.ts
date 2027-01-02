// Historique serveur d'un titre pour sa fiche (film ou série). Un appel à
// l'ouverture de la fiche, puis au plus un toutes les 30 s au retour de
// `sync_storage_updated`. Invité, route absente, erreur ou import pas fini :
// null, la fiche garde son comportement local, sans message.

import { useEffect, useState } from 'react';
import { getTmdbLanguage } from '@/i18n';
import { marksDiffer } from '@/components/profile/watchMarks';
import { readLocalStorage } from '@/utils/browserStorage';
import { fetchTitleHistory, type TitleHistory } from '@/services/historyService';

const SYNC_REFRESH_MS = 30_000;

/** `ready` : la réponse du serveur est arrivée, même vide ou en échec. */
export function useTitleHistoryState(type: 'movie' | 'tv', id: string | number | null | undefined): { title: TitleHistory | null; ready: boolean } {
  const [state, setState] = useState<{ key: string; title: TitleHistory | null } | null>(null);
  const tmdbId = Number(id);
  const key = `${type}:${tmdbId}`;

  useEffect(() => {
    if (!Number.isInteger(tmdbId) || tmdbId <= 0) return;
    let cancelled = false;
    let lastFetch = 0;
    const load = () => {
      lastFetch = Date.now();
      void fetchTitleHistory({ type, id: tmdbId, language: getTmdbLanguage() }).then((result) => {
        if (cancelled) return;
        setState({ key, title: result.ok ? result.title : null });
        // « Vu » changé ailleurs : App relit les marques du profil.
        if (result.ok && result.title && marksDiffer(readLocalStorage, result.title)) window.dispatchEvent(new CustomEvent('watch_marks_stale'));
      });
    };
    const onSync = () => {
      if (Date.now() - lastFetch >= SYNC_REFRESH_MS) load();
    };
    load();
    window.addEventListener('sync_storage_updated', onSync);
    return () => {
      cancelled = true;
      window.removeEventListener('sync_storage_updated', onSync);
    };
  }, [type, tmdbId, key]);

  // Jamais les données d'un autre titre pendant le chargement du suivant.
  return state && state.key === key ? { title: state.title, ready: true } : { title: null, ready: false };
}

export const useTitleHistory = (type: 'movie' | 'tv', id: string | number | null | undefined): TitleHistory | null =>
  useTitleHistoryState(type, id).title;
