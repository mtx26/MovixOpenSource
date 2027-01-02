import { useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { fetchTmdb } from '@/components/profile/storage';
import { useAgeLimit } from '@/hooks/useAgeUnrestricted';
import { filterContentByAge } from '@/utils/contentAgeFilter';
import { nextInSaga } from '@/utils/sagaInfo';
import { hasAdultFilm } from '@/utils/searchExtras';
import { localDay } from '@/utils/tvSeasons';

export interface FilmIdea {
  id: number;
  adult?: boolean;
  title: string;
  overview: string;
  release_date: string;
  vote_average: number;
  poster_path: string;
}

export interface AfterFilm {
  /** La suite de la saga, si elle est sortie. */
  sequel: FilmIdea | null;
  /** « Tu pourrais aimer » : les trois premières recommandations de TMDB. */
  ideas: FilmIdea[];
}

const NOTHING: AfterFilm = { sequel: null, ideas: [] };

const allowed = (films: FilmIdea[], ageLimit: number) =>
  filterContentByAge(films, ageLimit, (film) => ({ ...film, media_type: 'movie' }));

async function findSequel(saga: number, film: number, ageLimit: number): Promise<FilmIdea | null> {
  const parts = (await fetchTmdb<{ parts?: FilmIdea[] }>(`/collection/${saga}`))?.parts ?? [];
  return hasAdultFilm(parts) ? null : nextInSaga(await allowed(parts, ageLimit), film, localDay());
}

/** Ce que le lecteur propose à la fin d'un film, permis au profil. Mêmes règles que les télés. */
export function useAfterFilm(id: string | number | null): AfterFilm {
  const ageLimit = useAgeLimit();
  const { i18n } = useTranslation();
  const [after, setAfter] = useState(NOTHING);

  useEffect(() => {
    let cancelled = false;
    setAfter(NOTHING);
    if (!id) return undefined;
    void (async () => {
      const film = await fetchTmdb<{ belongs_to_collection?: { id: number } | null; recommendations?: { results?: FilmIdea[] } }>(`/movie/${id}?append_to_response=recommendations`);
      if (!film) return;
      const known = (film.recommendations?.results ?? []).filter((idea) => idea.poster_path && idea.id !== Number(id)).slice(0, 20);
      const [sequel, ideas] = await Promise.all([
        film.belongs_to_collection ? findSequel(film.belongs_to_collection.id, Number(id), ageLimit) : null,
        allowed(known, ageLimit),
      ]);
      if (!cancelled) setAfter({ sequel, ideas: ideas.slice(0, 3) });
    })();
    return () => { cancelled = true; };
  }, [id, ageLimit, i18n.language]);

  return after;
}
