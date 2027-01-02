import { Fragment } from 'preact';
import { useEffect, useState } from 'preact/hooks';
import type { ReleaseAlert } from '../../../../src/types/alerts';
import { isMovieAlert, isShowAlert } from '../../../../src/utils/releaseAlerts';
import { account, inProgress } from '../lib/account';
import { limit } from '../lib/age';
import { alertList, daysUntil, editAlert } from '../lib/explore';
import { t } from '../lib/i18n';
import { Continue, historyDisabled, ratio, tidyWatchlist } from '../lib/library';
import * as live from '../lib/live';
import * as nav from '../lib/nav';
import { followedCodes, followedLists } from '../lib/sharedLists';
import * as shelves from '../lib/shelves';
import { Entry, Shelf, SHELVES } from '../lib/shelves';
import { useStore } from '../lib/store';
import { allowed, image, Item, keyOf, tmdb } from '../lib/tmdb';
import { Bar, Button, Chip, F, Field, Icon, Menu, Poster, Spinner, Strip, useLoad } from '../ui/parts';
import { openItem, ResumeMenu, SagaPoster, TitlePoster } from './browse';
import { HoldHint } from './details';
import { outOnShort } from './explore';
import { ChannelCard } from './live';
import { SmallCard } from './shared';

/** Les trois états d'un titre, puis les favoris. « En cours » n'est pas une étagère : le serveur le calcule. */
type Tab = Shelf | 'in_progress' | 'alerts';
const TABS: Tab[] = [SHELVES[0], 'in_progress' as Tab].concat(SHELVES.slice(1), 'alerts');
const TITLES: { [s in Tab]: string } = { alerts: 'alerts_title', in_progress: 'library_in_progress', watchlist: 'nav_watchlist', favorites: 'library_favorites', watched: 'library_watched' };
const EMPTY: { [s in Tab]: string } = { alerts: 'alerts_empty', in_progress: 'library_empty_in_progress', watchlist: 'empty_watchlist', favorites: 'library_empty_favorites', watched: 'library_empty_watched' };
export const isSaga = (i: Entry) => i.type === 'collection';
export const toCard = (e: Entry) => ({ id: e.id, type: e.type, title: e.title, poster: e.poster, overview: '', backdrop: null, year: '', rating: 0 }) as Item;

export const EntryPoster = ({ entry, auto, list }: { entry: Entry; auto?: boolean; list?: string }) =>
  isSaga(entry) ? <SagaPoster entry={entry} auto={auto} list={list} /> : <TitlePoster item={toCard(entry)} auto={auto} list={list} />;

/** Titres et affiches qui manquent (marques posées par le serveur), lus sur TMDB quelques fiches à la fois. */
function useFilled(list: Entry[]): { [key: string]: Entry & { backdrop?: string | null } } {
  const [filled, setFilled] = useState<{ [key: string]: Entry & { backdrop?: string | null } }>({});
  const missing = list.filter((i) => (!i.title || !i.poster) && !filled[keyOf(i)]);
  useEffect(() => {
    let alive = true;
    (async () => {
      for (let i = 0; i < missing.length && alive; i += 6) {
        const found: { [key: string]: Entry & { backdrop?: string | null } } = {};
        await Promise.all(
          missing.slice(i, i + 6).map((e) =>
            tmdb(`/${e.type}/${e.id}`).then(
              (d) => (found[keyOf(e)] = { ...e, title: d.title || d.name || e.title, poster: d.poster_path || null, backdrop: d.backdrop_path || null }),
              () => {},
            ),
          ),
        );
        if (alive) setFilled((old) => ({ ...old, ...found }));
      }
    })();
    return () => {
      alive = false;
    };
  }, [list.map(keyOf).join()]);
  return filled;
}

/** Titre commencé : sa progression sur l'affiche ; « Retirer » est dans le menu de l'appui long. */
const StartedPoster = ({ entry, item, onHold }: { entry: Continue; item: Item; onHold: () => void }) => (
  <Poster item={item} onOk={() => openItem(item)} onHold={onHold}>
    {entry.newSeason && <span class="n">{t('library_new_season')}</span>}
    {ratio(entry.progress) > 0 && <Bar ratio={ratio(entry.progress)} />}
  </Poster>
);

const titleOf = (a: ReleaseAlert): Entry => (isMovieAlert(a) ? { id: a.movieId, type: 'movie', title: a.title, poster: null } : { id: Number(a.showId), type: 'tv', title: a.showName, poster: null });
/** « S3 É1 », « Tous les nouveaux épisodes » ou « Sortie au cinéma ». */
const awaited = (a: ReleaseAlert) => (isMovieAlert(a) ? t(a.release === 'cinema' ? 'alert_cinema' : 'alert_home') : isShowAlert(a) ? t('alert_show_all') : t('player_episode_short', a.season, a.episode));
const reminder = (days: number) => (days === 0 ? t('alert_same_day') : days === 1 ? t('alert_day_before') : t('alert_days_before', days));
const capital = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);
const AlertCard = ({ alert, item, onOk }: { alert: ReleaseAlert; item: Entry; onOk: () => void }) => {
  const days = alert.airDate ? daysUntil(alert.airDate) : null;
  return (
    <div class="nc">
      <Poster item={item} onOk={onOk}>
        {days !== null && (
          <span class={days === 0 ? 'n now' : days === 1 ? 'n soon' : 'n'}>{days < 0 ? t('alert_released') : days === 0 ? t('calendar_today') : days === 1 ? t('alert_tomorrow_mark') : t('alert_in_days', days)}</span>
        )}
      </Poster>
      <div class="ct cut">{item.title}</div>
      <div class="cs cut">{awaited(alert)}</div>
      <div class="cs cut">{alert.airDate ? capital(outOnShort(alert.airDate)) : t('alert_date_unknown')}</div>
      <div class="cs bl">
        <Icon name="bell" />
        <span class="cut">{reminder(alert.notifyBeforeDays)}</span>
      </div>
    </div>
  );
};

const otherFavorites = () => !limit() && (live.hasFavorites() || followedCodes().length > 0);
/** Chaînes et listes partagées favorites, sous les titres ; fermées sous une limite d'âge, comme leurs pages. */
function OtherFavorites() {
  useStore();
  const channels = live.favorites([]);
  const ids = channels.map((c) => c.id).join();
  // Avec leurs autres serveurs, quand la télé en direct répond.
  const known = useLoad(async () => (ids ? live.loadChannels(live.FAVORITES) : []), [ids]).value;
  const shown = known && known.length ? known.filter(live.isFavorite) : channels;
  const lists = useLoad(followedLists, [followedCodes().join()]).value || [];
  return (
    <Fragment>
      {channels.length > 0 && (
        <Strip title={t('library_channels')} kind="also">
          {shown.map((c) => (
            <ChannelCard key={c.id} channel={c} onOk={() => nav.open('channel', { channels: shown.filter((x) => x.playable), channel: c })} />
          ))}
        </Strip>
      )}
      {lists.length > 0 && (
        <Strip title={t('shared_title')} kind="also">
          {lists.map((l) => (
            <SmallCard key={l.code} l={l} />
          ))}
        </Strip>
      )}
    </Fragment>
  );
}

/** « Ma liste » : étagères et listes perso, un onglet chacune. */
export function LibraryScreen() {
  useStore();
  const [chosen, setTab] = useState<string>('watchlist');
  const lists = shelves.lists();
  const own = lists.filter((l) => l.id === chosen)[0];
  // Liste supprimée sur le site pendant qu'elle est ouverte.
  const shelf: Tab | null = own ? null : TABS.filter((s) => s === chosen)[0] || 'watchlist';
  const now = shelf === 'in_progress';
  useEffect(tidyWatchlist, []);
  // Relu en revenant d'une fiche ou du lecteur.
  const front = nav.top()!.name === 'watchlist';
  // Et après le menu : « Vu » ou « Retirer » en font sortir un titre.
  const [turn, setTurn] = useState(0);
  const started = useLoad(async () => (now && front ? inProgress() : null), [now, front, turn, (account() || { profileId: '' }).profileId]);
  const [cards, setCards] = useState<Continue[] | null>(null);
  useEffect(() => {
    if (started.value) setCards(started.value);
  }, [started.value]);
  const [held, setHeld] = useState<Continue | null>(null);
  const [asked, setAsked] = useState<ReleaseAlert | null>(null);
  const pending = shelf === 'alerts' ? alertList() : [];
  const seen = new Set<string>();
  const all = (own ? own.items : shelf === 'alerts' ? pending.map(titleOf) : now ? (cards || []).map((c): Entry => ({ id: c.id, type: c.type, title: (c.item && c.item.title) || (c.meta && c.meta.title) || '', poster: (c.item && c.item.poster) || null })) : shelves.entries(shelf as Shelf)).filter((i) => !seen.has(keyOf(i)) && !!seen.add(keyOf(i)));
  const filled = useFilled(all);
  const age = limit();
  const ok = useLoad(async () => new Set((age ? await allowed(all.filter((i) => !isSaga(i)).map(toCard)) : []).map(keyOf)), [all.map(keyOf).join(), age]);
  const cardOf = (e: Entry) => (cards || []).filter((c) => keyOf(c) === keyOf(e))[0];
  const itemOf = (e: Entry) => ({ ...toCard(e), backdrop: (cardOf(e).meta || { backdrop: null }).backdrop });
  const heldEntry = held && all.filter((e) => keyOf(e) === keyOf(held))[0];
  const shown = now && !cards ? null : age ? (ok.value ? all.filter((i) => ok.value!.has(keyOf(i))) : null) : all;
  const askedItem = asked && (filled[keyOf(titleOf(asked))] || titleOf(asked));
  return (
    <div class={own ? 'page lib own' : 'page lib'}>
      <h1 class="tt cut">{own ? own.name : t(TITLES[shelf!])}</h1>
      <div class="chips" data-row data-sx="24">
        {TABS.map((s) => (
          <Chip key={s} label={t(TITLES[s])} on={s === shelf} onOk={() => setTab(s)} />
        ))}
        {lists.map((l) => (
          <Chip key={l.id} label={l.name} on={l === own} onOk={() => setTab(l.id)} />
        ))}
        <F class="chip" onOk={() => nav.open('listname', { onSave: (name: string) => setTab(shelves.createList(name) || chosen) })}>
          <Icon name="plus" />
          {t('list_new')}
        </F>
      </div>
      {own && (
        <div class="btns" data-row>
          <Button icon="pencil" label={t('list_rename')} onOk={() => nav.open('listname', { name: own.name, onSave: (name: string) => shelves.renameList(own.id, name) })} />
          <Button
            icon="trash"
            label={t('list_delete')}
            onOk={() =>
              nav.open('ask', {
                title: t('list_delete_title'),
                body: t('list_delete_body', own.name),
                actions: [
                  { label: t('list_cancel'), onOk: () => nav.close() },
                  {
                    label: t('list_delete'),
                    onOk: () => {
                      setTab('watchlist');
                      shelves.deleteList(own.id);
                      nav.close();
                    },
                  },
                ],
              })
            }
          />
        </div>
      )}
      {shelf !== 'alerts' && !!shown && shown.length > 0 && <HoldHint />}
      <div class="wish" data-sy key={own ? own.id : shelf!}>
        <div class={shelf === 'alerts' ? 'grid named' : 'grid'}>
          {shown &&
            pending
              .filter((a) => shown.some((e) => keyOf(e) === keyOf(titleOf(a))))
              .map((a) => <AlertCard key={a.id} alert={a} item={filled[keyOf(titleOf(a))] || titleOf(a)} onOk={() => setAsked(a)} />)}
          {(shelf === 'alerts' ? [] : shown || []).map((e) => {
            const i = filled[keyOf(e)] || e;
            return now ? <StartedPoster key={keyOf(i)} entry={cardOf(i)} item={itemOf(i)} onHold={() => setHeld(cardOf(i))} /> : <EntryPoster key={keyOf(i)} entry={i} list={own ? own.id : undefined} />;
          })}
        </div>
        {!shown && <Spinner />}
        {shelf === 'favorites' && shown && otherFavorites() && <OtherFavorites />}
        {shown && !shown.length && all.length > 0 && <h2>{t('age_page_empty_title')}</h2>}
        {shown && !shown.length && !(shelf === 'favorites' && !all.length && otherFavorites()) && <p class="body">{t(all.length ? 'age_watchlist_hidden' : own ? 'library_empty_list' : now && historyDisabled() ? 'library_history_off' : EMPTY[shelf!])}</p>}
      </div>
      {asked && askedItem && (
        <Menu
          title={askedItem.title}
          sub={[awaited(asked), asked.airDate ? outOnShort(asked.airDate) : t('alert_date_unknown')].join(' · ')}
          picture={image(askedItem.backdrop || askedItem.poster, 'w500')}
          onClose={() => setAsked(null)}
          actions={[
            { icon: 'info', label: t('action_open'), onOk: () => openItem(toCard(askedItem)) },
            ...([0, 1, 7] as const).map((days) => ({ icon: days === asked.notifyBeforeDays ? 'check' : 'bell', label: reminder(days), onOk: () => editAlert(asked, days) })),
            { icon: 'trash', label: t('alert_remove'), onOk: () => editAlert(asked) },
          ]}
        />
      )}
      {held && heldEntry && (
        <ResumeMenu
          held={{ entry: held }}
          item={itemOf(filled[keyOf(heldEntry)] || heldEntry)}
          remove="action_retire"
          onClose={() => {
            setHeld(null);
            setTurn(turn + 1);
          }}
          onHide={() => setCards((cards || []).filter((c) => c !== held))}
        />
      )}
    </div>
  );
}

/** « Ajouter à une liste » : les listes perso avec une coche, et « Nouvelle liste ». */
export function ListPicker({ item }: { item: Entry }) {
  useStore();
  const bare: Entry = { id: item.id, type: item.type, title: item.title, poster: item.poster };
  // Le site montre l'affiche gardée dans la liste : elle est cherchée avant d'ajouter le titre.
  const entry = useFilled([bare])[keyOf(bare)] || bare;
  const lists = shelves.lists();
  return (
    <div class="picker">
      <h1 class="tt">{t('list_add_title')}</h1>
      <p class="body cut">{item.title}</p>
      <div class="ls" data-sy>
        {lists.map((l, n) => {
          const on = shelves.inList(l, entry);
          return (
            <F key={l.id} class="tog" auto={n === 0} onOk={() => shelves.toggleInList(l.id, entry)}>
              <span class={on ? 'tick on' : 'tick'}>{on && <Icon name="check" />}</span>
              <div class="nmb cut">{l.name}</div>
              <span class="mt">{l.items.length}</span>
            </F>
          );
        })}
        <F class="tog" onOk={() => nav.open('listname', { onSave: (name: string) => shelves.createList(name, entry) })}>
          <Icon name="plus" />
          <div class="nmb">{t('list_new')}</div>
        </F>
      </div>
      <Button label={t('list_done')} onOk={() => nav.close()} />
    </div>
  );
}

/** Nom d'une liste, nouvelle ou à renommer. */
export function ListName({ name = '', onSave }: { name?: string; onSave: (name: string) => void }) {
  const [value, setValue] = useState(name);
  return (
    <div class="veil menu">
      <div class="ask">
        <h1 class="tt">{t(name ? 'list_rename_title' : 'list_new')}</h1>
        <Field auto value={value} max={100} hint={t('list_name')} onInput={setValue} />
        <div class="btns" data-row>
          <Button label={t('list_cancel')} onOk={() => nav.close()} />
          {/* Bas depuis le champ : « Enregistrer ». */}
          <Button
            current
            class={value.trim() ? '' : 'no'}
            label={t('list_save')}
            onOk={() => {
              if (!value.trim()) return;
              onSave(value);
              nav.close();
            }}
          />
        </div>
      </div>
    </div>
  );
}
