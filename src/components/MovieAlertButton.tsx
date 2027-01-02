import type { ReactNode } from 'react';
import { useMovieAlert } from '@/hooks/useMovieAlert';
import type { MovieReleaseCatalog } from '@/types/movieRelease';

interface MovieAlertButtonProps {
  movieId: number;
  title: string;
  releases: MovieReleaseCatalog;
  renderTrigger: (button: NonNullable<ReturnType<typeof useMovieAlert>['button']>) => ReactNode;
}

/** Cloche de l'ancienne fiche d'un film. */
export default function MovieAlertButton({ movieId, title, releases, renderTrigger }: MovieAlertButtonProps) {
  const { button, menu } = useMovieAlert(movieId, title, releases);
  return button && <>{renderTrigger(button)}{menu}</>;
}
