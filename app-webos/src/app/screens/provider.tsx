import { MediaType } from '../../shared/types';
import { limit } from '../lib/age';
import { failure, t } from '../lib/i18n';
import * as nav from '../lib/nav';
import { providerPage, ProviderRow } from '../lib/providerPage';
import { ROWS } from '../lib/rows';
import { Provider } from '../lib/releases';
import { keyOf } from '../lib/tmdb';
import { Button, Message, SeeAll, Spinner, Strip, useFirstCard, useLoad } from '../ui/parts';
import { titleOf, TitlePoster } from './browse';

/** Mêmes noms que les rangées de l'accueil. */
const NAMES: { [id: string]: string } = { trending: 'tendances', tv: 'series-recentes', movie: 'films-recents', best: 'animes-mieux-notes' };

/** Page d'une plateforme : tout le catalogue de films ou de séries, puis les rangées du site. */
export function ProviderScreen({ provider }: { provider: Provider }) {
  const l = useLoad(() => providerPage(provider.id), [provider.id, limit()]);
  const open = (type: MediaType, genre?: number) => nav.open('discover', { filter: { type, provider: provider.id, genres: genre ? [genre] : undefined } });
  const more = ({ id, items }: ProviderRow) => open(items[0].type, Number(id) || undefined);
  useFirstCard(!!l.value);
  if (l.error) return <Message title={t('error_title')} body={failure()} action={t('action_retry')} onOk={l.retry} />;
  return (
    <div class="scroll sub" data-sy="row" data-off="324">
      <h1 class="tt cut">{provider.name}</h1>
      {/* Des boutons, pas des onglets : leur fond part de la marge du titre. */}
      <div class="chips" data-row data-sx="48" data-block style={{ paddingLeft: '48px' }}>
        <Button icon="film" label={t('nav_movies')} onOk={() => open('movie')} />
        <Button icon="tv" label={t('nav_series')} onOk={() => open('tv')} />
      </div>
      {!l.value && <Spinner />}
      {l.value && !l.value.length && <p class="body nope">{t(limit() ? 'age_grid_empty' : 'grid_empty')}</p>}
      {(l.value || []).map((r, n) => (
        <Strip key={r.id} title={NAMES[r.id] ? titleOf(ROWS[NAMES[r.id]]) : t(`genre_${r.id}`)} kind="day" pad={168}>
          {r.items.map((i, k) => (
            <TitlePoster key={keyOf(i)} item={i} auto={!n && !k} />
          ))}
          {r.id !== 'trending' && <SeeAll onOk={() => more(r)} />}
        </Strip>
      ))}
      <div style={{ height: '96px' }} />
    </div>
  );
}
