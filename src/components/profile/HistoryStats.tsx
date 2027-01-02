// Chiffres du profil, les mêmes que sur l'iPhone : films vus et séries de la
// liste « Vu », puis les heures du bilan (celui de l'année passée en janvier).

import { useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Skeleton } from '@/components/ui/Skeleton';
import { useProfile } from '@/context/ProfileContext';
import { useAgeUnrestricted } from '@/hooks/useAgeUnrestricted';
import { fetchWrappedData } from '@/services/wrappedService';
import { defaultWrappedYear } from '@/utils/wrappedYear';
import type { WatchItem } from './types';

/** Heures du bilan ; `undefined` pendant le chargement, `null` s'il n'y en a pas. */
function useYearHours(year: number): number | null | undefined {
  const profileId = useProfile().currentProfile?.id;
  // Le bilan est réservé aux profils sans limite d'âge.
  const open = useAgeUnrestricted();
  const [hours, setHours] = useState<number | null | undefined>(undefined);

  useEffect(() => {
    if (!open) {
      setHours(null);
      return undefined;
    }
    const controller = new AbortController();
    setHours(undefined);
    void fetchWrappedData(year, { signal: controller.signal }).then(({ wrapped, progress }) => {
      if (controller.signal.aborted) return;
      const minutes = wrapped?.stats.totalMinutes ?? progress?.current.minutes;
      setHours(minutes === undefined ? null : Math.floor(minutes / 60));
    });
    return () => controller.abort();
  }, [year, open, profileId]);

  return hours;
}

export default function HistoryStats({ watched }: { watched: WatchItem[] }) {
  const { t, i18n } = useTranslation();
  const year = defaultWrappedYear();
  const hours = useYearHours(year);
  const movies = watched.filter((item) => item.type === 'movie').length;
  const series = watched.filter((item) => item.type === 'tv').length;
  const stats = [
    { key: 'movies', label: t('profilePage.history.stats.moviesSeen', { count: movies }), value: movies.toLocaleString(i18n.language) },
    { key: 'series', label: t('profilePage.history.stats.series', { count: series }), value: series.toLocaleString(i18n.language) },
    ...(hours === null ? [] : [{
      key: 'hours',
      label: t('profilePage.history.stats.inYear', { year }),
      value: hours === undefined ? null : t('profilePage.history.stats.hours', { hours: hours.toLocaleString(i18n.language) }),
    }]),
  ];
  return (
    <dl className="flex gap-3">
      {stats.map((stat) => (
        <div key={stat.key} className="flex min-w-0 flex-1 flex-col gap-1 rounded-xl bg-white/5 px-4 py-3 sm:max-w-48">
          <dt className="order-2 truncate text-[13px] text-white/55">{stat.label}</dt>
          <dd className="order-1 text-xl font-semibold tabular-nums tracking-tight text-white sm:text-2xl">
            {stat.value ?? <Skeleton inline width={44} className="!h-[0.8em] animate-skeleton-fade motion-reduce:animate-none" />}
          </dd>
        </div>
      ))}
    </dl>
  );
}
