import { useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { toast } from 'sonner';
import { Bell, BellRing } from 'lucide-react';
import { tmdbGet } from '@/services/calendarService';
import { useMovieAlert } from '@/hooks/useMovieAlert';
import { useShowAlert } from '@/hooks/useShowAlert';
import { connectionAdvice } from '@/utils/connectionAdvice';
import { parseMovieReleases } from '@/utils/movieRelease';

type Show = NonNullable<Parameters<typeof useShowAlert>[1]>;
type Movie = { release_date?: string; release_dates?: unknown };

const NO_RELEASE = parseMovieReleases(null);

/** Cloche d'une ligne du calendrier : la même alerte, et le même choix du délai, que sur la fiche. */
export function CalendarAlertBell({ type, id, title }: { type: 'movie' | 'tv'; id: number; title: string }) {
  const { t } = useTranslation();
  // Dates du titre, demandées au premier clic : une page en montre des dizaines.
  const [loaded, setLoaded] = useState<Movie & Show | null>(null);
  const [asked, setAsked] = useState(false);
  const movie = useMovieAlert(type === 'movie' ? id : 0, title, type === 'movie' && loaded ? parseMovieReleases(loaded.release_dates, loaded.release_date) : NO_RELEASE);
  const show = useShowAlert(type === 'tv' ? id : 0, type === 'tv' ? loaded ?? { name: title } : null);
  const { button, menu } = type === 'movie' ? movie : show;
  const active = Boolean(button?.active);

  // Les dates sont là : ouvrir le choix, demandé au clic.
  useEffect(() => {
    if (!asked || !loaded) return;
    setAsked(false);
    if (button) button.onClick();
    else toast.error(t('alerts.noUpcoming'));
  }, [asked, loaded, button, t]);

  const press = async () => {
    if (active) {
      button?.onClick();
      return;
    }
    if (!loaded) {
      const data = await tmdbGet<Movie & Show>(`/${type}/${id}`, type === 'movie' ? { append_to_response: 'release_dates' } : {});
      if (!data) {
        toast.error(t(connectionAdvice()));
        return;
      }
      setLoaded(data);
    }
    setAsked(true);
  };

  const Icon = active ? BellRing : Bell;
  const label = t(active ? 'alerts.movie.active' : 'alerts.movie.create');
  return (
    <>
      <button
        type="button"
        aria-pressed={active}
        aria-label={`${label} : ${title}`}
        title={label}
        onClick={() => { void press(); }}
        className={`flex h-11 w-11 shrink-0 items-center justify-center rounded-full transition-colors hover:bg-white/10 ${active ? 'text-red-500' : 'text-white/70 hover:text-white'}`}
      >
        <Icon className="h-5 w-5" aria-hidden="true" />
      </button>
      {menu}
    </>
  );
}
