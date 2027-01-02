// « Tu pourrais aimer », à la fin d'un film : trois films au choix, avec les infos de celui qui est choisi.
// Une fiche s'ouvre, rien ne se lance. Mêmes infos et même ordre que la fiche et les télés.

import React, { memo, useEffect, useRef, useState } from 'react';
import { Star, X } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { Button } from './ui/button';
import { useViewportShape } from '../hooks/useViewportShape';
import { fetchTmdb } from './profile/storage';
import type { FilmIdea } from '../hooks/useAfterFilm';
import { ageCertification, getClassificationLabel, pickMovieCertification, type TmdbReleaseRegion } from '../utils/certificationUtils';
import { formatDuration } from '../utils/duration';
import { formatRating } from './sagas/sagaFormat';

interface FilmFacts {
  adult?: boolean;
  runtime?: number;
  genres?: Array<{ name: string }>;
  release_dates?: { results?: TmdbReleaseRegion[] };
}

interface FilmIdeasPanelProps {
  films: FilmIdea[];
  /** Film choisi, gardé par le lecteur : Entrée ouvre sa fiche. */
  selected: number;
  onSelect: (index: number) => void;
  onOpen: (film: FilmIdea) => void;
  onReplay: () => void;
  onDismiss: () => void;
}

const FilmIdeasPanel: React.FC<FilmIdeasPanelProps> = ({ films, selected, onSelect, onOpen, onReplay, onDismiss }) => {
  const { t, i18n } = useTranslation();
  const shape = useViewportShape();
  const drawer = shape.isMobile && !shape.isLandscape;
  // Durée, âge et genres ne sont que dans la fiche ; le reste s'affiche sans l'attendre.
  const [facts, setFacts] = useState<Record<number, FilmFacts>>({});
  useEffect(() => {
    let cancelled = false;
    films.forEach((film) => {
      void fetchTmdb<FilmFacts>(`/movie/${film.id}?append_to_response=release_dates`).then((found) => {
        if (found && !cancelled) setFacts((known) => ({ ...known, [film.id]: found }));
      });
    });
    return () => { cancelled = true; };
  }, [films]);

  // Au doigt, le premier appui choisit et le second ouvre ; à la souris, le survol a déjà choisi.
  const chosenBefore = useRef(selected);

  const film = films[selected] ?? films[0];
  const more = facts[film.id];
  const certification = more ? ageCertification(pickMovieCertification(more.release_dates?.results), more.adult) : '';
  const stop = (event: React.SyntheticEvent) => { event.stopPropagation(); };
  const genres = (more?.genres ?? []).slice(0, 3).map(({ name }) => name).join(', ');

  const posters = films.map((idea, index) => (
    <button
      key={idea.id}
      type="button"
      aria-label={idea.title}
      aria-pressed={index === selected}
      onMouseEnter={() => onSelect(index)}
      onFocus={() => onSelect(index)}
      onPointerDown={(event) => { chosenBefore.current = event.pointerType === 'mouse' ? index : selected; }}
      onClick={(event) => {
        // `detail` à 0 : ouvert au clavier.
        if (event.detail > 0 && chosenBefore.current !== index) onSelect(index);
        else onOpen(idea);
      }}
      className={`shrink-0 self-start overflow-hidden rounded-xl bg-gray-800 outline outline-2 outline-offset-[3px] ${drawer ? 'w-[calc((100%-24px)/3)]' : 'w-[clamp(84px,24vh,150px)]'} ${index === selected ? 'outline-white' : 'outline-transparent'}`}
    >
      <img src={`https://image.tmdb.org/t/p/w342${idea.poster_path}`} alt="" className="aspect-[2/3] w-full object-cover" />
    </button>
  ));

  const info = (
    <div className={drawer ? 'mt-4' : 'ml-3 flex min-w-0 flex-1 flex-col'}>
      <p className={`font-bold leading-tight text-white ${drawer ? 'text-lg' : 'text-2xl [@media(max-height:560px)]:text-lg'}`}>{film.title}</p>
      <p className={`mt-1.5 flex flex-wrap gap-x-3 gap-y-0.5 text-gray-300 ${drawer ? 'text-[13px]' : 'text-sm'}`}>
        {film.release_date && <span>{film.release_date.slice(0, 4)}</span>}
        {certification && <span>{getClassificationLabel(certification, t)}</span>}
        {film.vote_average > 0 && (
          <span className="inline-flex items-center gap-1 font-semibold text-yellow-400">
            <Star size={13} aria-hidden="true" className="fill-current" />
            {formatRating(film.vote_average, i18n.language)}
          </span>
        )}
        {Boolean(more?.runtime) && <span>{formatDuration(more?.runtime ?? 0, i18n.language)}</span>}
        {genres && <span>{genres}</span>}
      </p>
      {film.overview && (
        <p className={`mt-2 max-w-[620px] leading-relaxed text-gray-300 ${drawer ? 'line-clamp-4 min-h-[85px] text-[13px]' : 'line-clamp-4 text-sm [@media(max-height:700px)]:line-clamp-2 [@media(max-height:360px)]:hidden'}`}>
          {film.overview}
        </p>
      )}
      <div className={drawer ? 'mt-4 flex flex-col gap-2' : 'mt-auto flex gap-3 pt-3'}>
        <Button type="button" onClick={() => onOpen(film)} className="rounded-[14px] shadow-none">{t('home.viewDetails')}</Button>
        <Button type="button" variant="secondary" onClick={onReplay} className="rounded-[14px]">{t('watch.rewatch')}</Button>
      </div>
    </div>
  );

  return (
    <section
      data-player-controls=""
      aria-label={t('watch.ideasTitle')}
      onMouseDown={stop}
      onClick={stop}
      className={drawer
        ? 'absolute inset-x-0 bottom-0 z-[60] max-h-[92%] overflow-y-auto rounded-t-2xl border-t border-white/10 bg-gray-800 px-4 pb-5 pt-4'
        : 'absolute inset-0 z-[60] flex flex-col justify-end bg-gradient-to-t from-black from-[8%] via-black/90 via-50% to-black/35 px-10 py-8 [@media(max-height:560px)]:py-4'}
    >
      <div className={`flex items-start justify-between gap-3 ${drawer ? 'mb-3' : 'mb-[18px] [@media(max-height:560px)]:mb-3'}`}>
        <h2 className={`font-bold leading-tight text-white ${drawer ? 'text-xl' : 'text-[28px] [@media(max-height:560px)]:text-xl'}`}>{t('watch.ideasTitle')}</h2>
        <button type="button" onClick={onDismiss} aria-label={t('common.close')} className="-mr-1 rounded p-1 text-gray-400 transition-colors hover:text-white">
          <X size={18} />
        </button>
      </div>
      {drawer ? (
        <>
          <div className="flex gap-3">{posters}</div>
          {info}
        </>
      ) : (
        <div className="flex items-stretch gap-5">
          {posters}
          {info}
        </div>
      )}
    </section>
  );
};

export default memo(FilmIdeasPanel);
