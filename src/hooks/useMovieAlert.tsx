import { useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Bell, BellRing, Film } from 'lucide-react';
import { toast } from 'sonner';
import AlertMenu, { AlertOption } from '@/components/AlertMenu';
import { AlertService } from '@/services/alertService';
import type { MovieAlertRelease, NotifyBeforeDays } from '@/types/alerts';
import type { MovieReleaseCatalog } from '@/types/movieRelease';
import { awaitedReleases, formatMovieReleaseDate, movieReleaseDays } from '@/utils/movieRelease';

const DELAYS: NotifyBeforeDays[] = [0, 1, 7];

/**
 * « M'alerter » pour un film pas encore sorti. Un seul état pour le bouton de la fiche et celui de la barre du haut.
 * `button` vaut null s'il n'y a plus de sortie à attendre ; une alerte posée se retire toujours.
 */
export function useMovieAlert(movieId: number, title: string, releases: MovieReleaseCatalog) {
  const { t, i18n } = useTranslation();
  const [active, setActive] = useState(false);
  const [open, setOpen] = useState(false);
  useEffect(() => setActive(AlertService.getMovieAlert(movieId) !== null), [movieId]);

  const now = new Date();
  const today = [now.getFullYear(), now.getMonth() + 1, now.getDate()].map((part) => String(part).padStart(2, '0')).join('-');
  const days = movieReleaseDays(releases);
  const awaited = awaitedReleases(days, today);
  const [chosen, setChosen] = useState<MovieAlertRelease | null>(null);
  const release = chosen && awaited.includes(chosen) ? chosen : awaited[0];
  if (!release && !active) return { button: null, menu: null };

  const toggle = () => {
    if (!active) {
      setOpen(true);
      return;
    }
    if (AlertService.removeAlert(`movie_${movieId}`)) setActive(false);
  };

  const confirm = (delay: NotifyBeforeDays) => {
    if (release && AlertService.addMovieAlert(movieId, title, release, days[release], delay)) {
      setActive(true);
      toast.success(t('alerts.movie.created'));
    }
    setOpen(false);
  };

  return {
    button: {
      icon: active ? BellRing : Bell,
      label: t(active ? 'alerts.movie.active' : 'alerts.movie.create'),
      active,
      'aria-pressed': active,
      onClick: toggle,
    },
    menu: release ? (
      <AlertMenu isOpen={open} onClose={() => setOpen(false)} onConfirm={confirm} title={title} airDate={days[release]} delays={DELAYS}>
        <fieldset className="mb-6">
          <legend className="text-white font-medium mb-4 flex items-center gap-2">
            <Film className="w-4 h-4" aria-hidden="true" />
            {t('alerts.movie.which')}
          </legend>
          <div className="space-y-3">
            {awaited.map((value) => (
              <AlertOption
                key={value}
                name="movieRelease"
                selected={value === release}
                onSelect={() => setChosen(value)}
                label={t(`alerts.movie.${value}`)}
                hint={formatMovieReleaseDate(days[value], i18n.language) ?? t('alerts.dateUnknown')}
              />
            ))}
          </div>
        </fieldset>
      </AlertMenu>
    ) : null,
  };
}
