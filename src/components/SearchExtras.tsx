import { useEffect, useState } from 'react';
import axios from 'axios';
import { useTranslation } from 'react-i18next';
import { getTmdbLanguage } from '@/i18n';
import { PrefetchLink as Link } from '@/routing/PrefetchLink';

const fold = (text: string) => text.trim().toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '');
const words = (text: string) => fold(text).split(/[^a-z0-9\u00c0-\uffff]+/).filter(Boolean);
const read = (kind: string, query: string) => axios.get(`https://api.themoviedb.org/3/search/${kind}`, { params: { api_key: import.meta.env.VITE_TMDB_API_KEY, language: getTmdbLanguage(), query, include_adult: false } }).then((r) => r.data.results || []).catch(() => []);
const JOB = (p: any) => (p.known_for_department === 'Directing' ? 'Réalisation' : p.known_for_department === 'Acting' ? (p.gender === 1 ? 'Actrice' : 'Acteur') : '');

/** Sagas (4) puis personnes (6) trouvées, comme sur les télés. */
export function SearchExtras({ query }: { query: string }) {
  const { t } = useTranslation();
  const [found, setFound] = useState<{ sagas: any[]; people: any[] }>({ sagas: [], people: [] });
  useEffect(() => {
    let alive = true;
    void Promise.all([read('collection', query), read('person', query)]).then(([sagas, people]) => {
      if (!alive) return;
      const typed = words(query);
      setFound({
        sagas: sagas.filter((s: any) => s.poster_path).slice(0, 4),
        people: people.filter((p: any) => p.profile_path && p.known_for?.length && typed.every((w) => words(p.name).some((n) => n.startsWith(w)))).slice(0, 6),
      });
    });
    return () => { alive = false; };
  }, [query]);
  return <>
    {found.sagas.length > 0 && <section className="mb-8"><h2 className="movix-row-title mb-3 text-xl font-bold text-white">{t('nav.sagas', 'Sagas')}</h2>
      <div className="flex gap-3 overflow-x-auto pb-2">{found.sagas.map((s) => (
        <Link key={s.id} to={`/collection/${s.id}`} className="w-32 flex-none md:w-40">
          <img src={`https://image.tmdb.org/t/p/w342${s.poster_path}`} alt="" className="aspect-[2/3] w-full rounded-[14px] object-cover" />
          <b className="mt-2 line-clamp-2 block text-sm font-semibold text-white">{s.name}</b>
        </Link>))}</div></section>}
    {found.people.length > 0 && <section className="mb-8"><h2 className="movix-row-title mb-3 text-xl font-bold text-white">Personnes</h2>
      <div className="flex gap-4 overflow-x-auto pb-2">{found.people.map((p) => (
        <Link key={p.id} to={`/person/${p.id}`} className="w-24 flex-none text-center md:w-28">
          <img src={`https://image.tmdb.org/t/p/w185${p.profile_path}`} alt="" className="aspect-square w-full rounded-full object-cover" />
          <b className="mt-2 line-clamp-2 block text-sm font-semibold text-white">{p.name}</b>
          <span className="block text-xs text-white/60">{JOB(p)}</span>
        </Link>))}</div></section>}
  </>;
}
