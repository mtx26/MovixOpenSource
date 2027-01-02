import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { ChevronDown, ChevronUp } from 'lucide-react';
import { Switch } from '@/components/ui/switch';
import { useHomeRows } from '@/hooks/useHomeRows';
import { getResolvedAppLanguage } from '@/i18n';
import { rowTitle } from '@/utils/catalogRows';
import { customHomeRows, homeOrder, RESUME_ROW, saveHomeRows, TEAM_ROW, visibleHomeRows, type HomeRows } from '@/utils/homeRows';

const ARROW = 'flex h-11 w-11 shrink-0 items-center justify-center rounded-xl bg-white/5 text-white transition-colors hover:bg-white/10 focus-visible:outline focus-visible:outline-2 focus-visible:outline-white disabled:opacity-30';

/** Choisir les rangées de l'accueil et leur ordre. */
export function HomeRowsSettings() {
  const { t } = useTranslation();
  const rows = useHomeRows();
  const [saveFailed, setSaveFailed] = useState(false);
  const order = homeOrder(rows);
  const visible = visibleHomeRows(rows);
  const save = (next: HomeRows | null) => setSaveFailed(!saveHomeRows(next));

  const titleOf = (id: string) => {
    if (id === RESUME_ROW) return t('home.yourHistory');
    if (id === TEAM_ROW) return t('home.teamSelection');
    return rowTitle(id, getResolvedAppLanguage());
  };
  const toggle = (id: string) => save(customHomeRows(order, visible.includes(id) ? visible.filter((value) => value !== id) : [...visible, id]));
  const move = (index: number, step: 1 | -1) => {
    const next = [...order];
    [next[index], next[index + step]] = [next[index + step], next[index]];
    save(customHomeRows(next, visible));
  };

  return (
    <div
      data-settings-search-title
      data-settings-search-keywords="accueil,home,rangées,rows,ordre,order,plateformes,streaming,netflix,masquer,cacher,hide"
      className="rounded-xl border border-white/10 bg-white/5 p-4"
    >
      <h4 className="text-sm font-medium text-white">{t('settings.homeRows')}</h4>
      <p className="mt-1 text-xs leading-relaxed text-gray-400">{t('settings.homeRowsDesc')}</p>
      <ul className="mt-3 divide-y divide-white/10 border-y border-white/10">
        {order.map((id, index) => {
          const shown = visible.includes(id);
          const title = titleOf(id);
          return (
            <li key={id} className="flex items-center gap-2 py-1.5">
              <Switch
                checked={shown}
                // La dernière rangée affichée reste : un accueil vide n'existe pas.
                disabled={shown && visible.length === 1}
                onCheckedChange={() => toggle(id)}
                aria-label={title}
              />
              <span className={`min-w-0 flex-1 text-sm ${shown ? 'text-white' : 'text-white/50'}`}>{title}</span>
              <button type="button" className={ARROW} disabled={index === 0} onClick={() => move(index, -1)} aria-label={t('settings.homeRowsUp', { title })}>
                <ChevronUp className="h-5 w-5" aria-hidden="true" />
              </button>
              <button type="button" className={ARROW} disabled={index === order.length - 1} onClick={() => move(index, 1)} aria-label={t('settings.homeRowsDown', { title })}>
                <ChevronDown className="h-5 w-5" aria-hidden="true" />
              </button>
            </li>
          );
        })}
      </ul>
      <button type="button" onClick={() => save(null)} className="mt-2 min-h-11 text-sm text-white/80 transition-colors hover:text-white">
        {t('settings.homeRowsReset')}
      </button>
      {saveFailed && <p role="alert" className="mt-1 text-sm text-red-400">{t('settings.homeRowsSaveFailed')}</p>}
    </div>
  );
}
