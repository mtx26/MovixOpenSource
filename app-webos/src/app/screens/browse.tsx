import { useEffect, useLayoutEffect, useMemo, useRef, useState } from 'preact/hooks';
import { toDateKey } from '../../../../src/utils/calendarEntries';
import { stripSagaSuffix } from '../../../../src/utils/sagaInfo';
import { WRAPPED_HOME_BANNER_KEY, wrappedHomeBannerYear } from '../../../../src/utils/wrappedPromo';
import { account, continueRow, hideContinue } from '../lib/account';
import { limit } from '../lib/age';
import { sagaProgress } from '../lib/explore';
import { focus, focusDefault, untouched } from '../lib/focus';
import { failure, genresText, lengthText, stars, t, uiLang } from '../lib/i18n';
import { listedEpisodes, series } from '../lib/episodeLists';
import * as library from '../lib/library';
import { canWatchlist, isMarked, toggleMarked } from '../lib/marks';
import * as nav from '../lib/nav';
import { Tastes, tastes, tastesOn } from '../lib/members';
import { homeProviders, Provider, Saga, sagas } from '../lib/releases';
import { groupRow, HOME_EXTRAS, inSeason, PAGES, ROWS, unseen } from '../lib/rows';
import { trailerUrl } from '../lib/service';
import * as shelves from '../lib/shelves';
import { start } from '../lib/start';
import { hides } from '../lib/spoiler';
import * as store from '../lib/store';
import { allowed, Details, details, Episode, episodes, image, Item, keyOf, list, row as titles, Page, placeholder, RowSpec, tmdb, toItem } from '../lib/tmdb';
import { Action, bgImage, Brackets, Button, Chip, ContinueCard, F, FocusProps, Menu, Message, Poster, SeeAll, Starred, Strip, Spinner } from '../ui/parts';

export const openItem = (i: Item) => nav.open('details', { type: i.type, id: i.id, preview: i });
/** Affiche d'un titre : OK ouvre sa fiche, l'appui long son menu. */
/** [list] : la liste perso où l'affiche est montrée, son menu l'en retire. */
export const TitlePoster = ({ item, list, ...p }: FocusProps & { item: Item; rank?: number; list?: string }) => <Poster onOk={() => openItem(item)} {...p} item={item} onHold={() => nav.open('titlemenu', { item, list })} />;
/** Plateforme : OK ouvre sa page. */
export const ProviderCard = ({ p, ...rest }: FocusProps & { p: Provider }) => (
  <F {...rest} class="card prov" onOk={() => nav.open('provider', { provider: p })}>
    <div class="fw">
      <div class="im" style={bgImage(image(p.logo, 'w185'))} />
      <Brackets />
    </div>
  </F>
);
export const Watched = ({ s, watched }: { s: Saga; watched: number[] }) => <span>{t('saga_watched', watched.length, s.films.length)}</span>;
/** Affiche d'une saga, et son menu de l'appui long. */
export const SagaPoster = ({ entry, list, ...p }: FocusProps & { entry: shelves.Entry; list?: string }) => (
  <Poster {...p} item={entry} onOk={() => nav.open('saga', { id: entry.id })} onHold={() => nav.open('sagamenu', { entry, list })} />
);
export const SagaCard = ({ s, ...rest }: FocusProps & { s: Saga }) => (
  <div class="nc">
    <SagaPoster {...rest} entry={{ id: s.id, type: 'collection', title: s.name, poster: s.poster }} />
    <div class="ct clamp two">{stripSagaSuffix(s.name)}</div>
    <div class="cs">
      <Watched s={s} watched={sagaProgress(s.films).watched} />
    </div>
  </div>
);
export const titleOf = (r: RowSpec) => (uiLang() === 'fr' ? r.fr : r.en);

/** Rangées de l'accueil (port de `RowRegistry.homeRows`) : l'ordre choisi, puis les autres ; tout caché, la disposition d'office. */
export function homeRows(): string[] {
  const { rowOrder, rowHidden } = store.prefs();
  const known = PAGES.home.concat(HOME_EXTRAS);
  const picked = rowOrder.filter((id, i) => known.indexOf(id) >= 0 && rowOrder.indexOf(id) === i);
  const rows = picked.concat(PAGES.home.filter((id) => picked.indexOf(id) < 0)).filter((id) => rowHidden.indexOf(id) < 0);
  return rows.length ? rows : PAGES.home;
}
export const homeChoices = () => PAGES.home.concat(HOME_EXTRAS).map((id) => ({ id, title: titleOf(ROWS[id]) }));

const GENRES: { [page: string]: number[] } = {
  movies: [28, 12, 35, 18, 27, 53, 878, 10749, 16, 80, 14, 10751, 9648, 99, 10752, 36, 10402, 37, 10770],
  series: [10759, 35, 18, 80, 10765, 9648, 16, 10751, 10762, 99, 10764, 10766, 10768, 37, 10763, 10767],
  anime: [10759, 10765, 35, 18, 9648, 80, 10751, 10762],
};
function genreSpec(page: string, genre: number): RowSpec {
  const tv = page !== 'movies';
  const name = t(`genre_${genre}`);
  const params: any = { with_genres: page === 'anime' ? `16,${genre}` : String(genre), sort_by: 'popularity.desc', 'vote_count.gte': '10' };
  if (page === 'anime') params.with_original_language = 'ja';
  return { id: `genre-${page}-${genre}`, fr: name, en: name, path: tv ? '/discover/tv' : '/discover/movie', type: tv ? 'tv' : 'movie', params };
}

export const Badge = ({ type }: { type: string }) => <span class="badge">{t(type === 'tv' ? 'badge_tv' : 'badge_movie')}</span>;

interface HeroInfo {
  item: Item;
  kicker?: string;
  /** Repos sur un genre ou « Voir tout » : pas de bande-annonce. */
  still?: boolean;
  /** Clé d'une carte « Reprendre » : le bandeau suit la rangée, relue au retour du lecteur. */
  resume?: string;
}
/** Télé réglée avec moins d'animations. */
const still = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
/** Bande-annonce muette derrière le titre, après deux secondes sur une carte et pendant trente au plus. */
function useBanner(hero: HeroInfo | null, on: boolean): { src: string | null; shown: boolean } {
  const [src, setSrc] = useState<string | null>(null);
  const [shown, setShown] = useState(false);
  const key = hero && on && !still && !hero.still ? keyOf(hero.item) : '';
  useEffect(() => {
    setShown(false);
    setSrc(null);
    if (!key) return;
    let alive = true;
    let end: any = null;
    const stop = () => {
      setShown(false);
      end = setTimeout(() => setSrc(null), 600);
    };
    const said = (e: MessageEvent) => {
      if (e.data === 'movix:playing') {
        // YouTube montre ses boutons au départ : l'image les cache encore un peu.
        clearTimeout(end);
        end = setTimeout(() => {
          setShown(true);
          end = setTimeout(stop, 30000);
        }, 3000);
      } else if (e.data === 'movix:ended') stop();
    };
    window.addEventListener('message', said);
    const timer = setTimeout(async () => {
      try {
        const d = await details(hero!.item.type, hero!.item.id);
        const url = d.trailer && (await trailerUrl(d.trailer.key));
        if (alive && url) setSrc(`${url}?banner`);
      } catch (e) {
        // L'image reste.
      }
    }, 1840);
    return () => {
      alive = false;
      clearTimeout(timer);
      clearTimeout(end);
      window.removeEventListener('message', said);
    };
  }, [key]);
  return { src, shown };
}

/** Titre choisi, en grand au-dessus des rangées. */
const Hero = ({ info, video }: { info: HeroInfo; video: boolean }) => {
  const { kicker } = info;
  const [full, setFull] = useState<Details | null>(null);
  const key = keyOf(info.item);
  // Le catalogue anime n'a ni image de fond ni résumé : la fiche les donne.
  const bare = !info.item.backdrop && !kicker;
  useEffect(() => {
    setFull(null);
    let alive = true;
    const timer = setTimeout(() => details(info.item.type, info.item.id, false).then((d) => alive && setFull(d), () => {}), bare ? 90 : 250);
    return () => {
      alive = false;
      clearTimeout(timer);
    };
  }, [key]);
  const facts = full && keyOf(full) === key ? full : null;
  const item = bare && facts ? facts : info.item;
  const length = facts && lengthText(facts.type, facts.seasons.filter((s) => !s.upcoming).length, facts.runtime);
  const banner = useBanner(info, video);
  return (
    <div>
      <div class="bg">
        {banner.src && <iframe src={banner.src} allow="autoplay" tabIndex={-1} />}
        <div class="pic fade" key={item.backdrop || ''} style={{ ...bgImage(image(item.backdrop, 'w1280')), opacity: banner.shown ? 0 : 1 }} />
      </div>
      <div class="hero" key={key + (kicker || '')}>
        <div class="line">
          <Badge type={item.type} />
          {kicker && <span class="kick">{kicker}</span>}
        </div>
        <h1 class="hh cut">{item.title}</h1>
        <div class="meta">
          {item.year && <span class="mt">{item.year}</span>}
          {item.rating > 0 && <span class="mts rate">{stars(item.rating)}</span>}
          {length && <span class="mt">{length}</span>}
          {facts && facts.genres.length > 0 && <span class="mt cut">{genresText(facts.type, facts.genres)}</span>}
        </div>
        <p class="body clamp two">{item.overview}</p>
      </div>
    </div>
  );
};

type Resume = Array<{ entry: library.Continue; item: Item | null; ep: Pick<Episode, 'title' | 'overview'> | null }>;

/** Épisode suivant deviné ici (le serveur, lui, connaît la série) : celui qui existe et qui est sorti, ou rien. */
async function existing(e: library.Continue): Promise<library.Continue | null> {
  if (e.item || e.type !== 'tv' || e.progress.duration > 0) return e;
  const list = await listedEpisodes(e.id, e.season!).catch(() => []);
  const ep = list.filter((x) => x.number === e.episode)[0];
  if (!list.length || (ep && !(ep.airDate && ep.airDate > toDateKey(new Date())))) return e;
  const show = await details('tv', e.id, false).then(series).catch(() => null);
  const next = show && library.nextEpisode(show, e.season!, e.episode! - 1);
  if (!next) return show ? null : e;
  const key = library.progressKey('tv', e.id, next.season, next.episode);
  return { ...e, ...next, key, progress: library.progress(key) || e.progress, meta: null };
}

/** Affiches d'une liste, page après page. */
export function usePages(spec: RowSpec | null) {
  const [items, setItems] = useState<Item[]>([]);
  const [state, setState] = useState<'loading' | 'ready' | 'end' | 'error'>('loading');
  const page = useRef(0);
  const busy = useRef(false);
  const run = useRef(0);
  const more = async () => {
    if (!spec || busy.current || page.current < 0) return;
    const mine = run.current;
    busy.current = true;
    setState('loading');
    try {
      // Sous une limite d'âge, une page peut ne rien laisser : cinq de suite au plus, comme sur Android TV.
      let fresh: Item[] = [];
      let left = true;
      for (let i = 0; i < 5 && left && fresh.length < 12; i++) {
        const p = await list(spec, page.current + 1);
        if (mine !== run.current) return;
        page.current++;
        fresh = fresh.concat(p.items);
        left = p.more;
      }
      if (!fresh.length) left = false;
      if (!left) page.current = -1;
      setItems((old) => {
        const seen = new Set(old.map(keyOf));
        return old.concat(fresh.filter((i) => !seen.has(keyOf(i)) && seen.add(keyOf(i))));
      });
      setState(left ? 'ready' : 'end');
    } catch (e) {
      if (mine === run.current) setState('error');
    } finally {
      if (mine === run.current) busy.current = false;
    }
  };
  useEffect(() => {
    run.current++;
    busy.current = false;
    page.current = 0;
    setItems([]);
    more();
    return () => {
      run.current++;
    };
  }, [spec && spec.id, limit()]);
  return { items, state, more };
}

/** Grille d'affiches qui se remplit en descendant. */
export const PosterGrid = ({ pages, auto, empty = 'grid_empty', onFocus }: { pages: ReturnType<typeof usePages>; auto: boolean; empty?: string; onFocus: (i: Item) => void }) => {
  const { items, state, more } = pages;
  return (
    <div>
      <div class="grid">
        {items.map((i, n) => (
          <TitlePoster
            key={keyOf(i)}
            item={i}
            auto={auto && n === 0}
            onFocus={() => {
              onFocus(i);
              if (n > items.length - 22 && state === 'ready') more();
            }}
          />
        ))}
      </div>
      <div class="note">
        {state === 'loading' && (items.length ? <div class="mt">{t('grid_loading')}</div> : <Spinner />)}
        {state === 'error' && <div class="body">{items.length ? t('grid_more_failed') : failure()}</div>}
        {state === 'error' && <Button label={t('action_retry')} onOk={more} />}
        {state === 'end' && !items.length && <div class="body">{t(limit() ? 'age_grid_empty' : empty)}</div>}
      </div>
    </div>
  );
};

/** À la fin du menu, depuis une liste perso. */
const leaveList = (entry: shelves.Entry, list?: string): Action[] => (list ? [{ icon: 'minus', label: t('list_remove_title'), onOk: () => shelves.toggleInList(list, entry) }] : []);
const shelfAction = (shelf: 'watchlist' | 'favorites', item: shelves.Entry): Action => {
  const on = shelves.has(shelf, item);
  const [icon, add, remove] = shelf === 'watchlist' ? ['mark', 'menu_watchlist_add', 'action_watchlist_remove'] : ['heart', 'menu_favorite_add', 'action_favorite_remove'];
  return { icon, full: on, lit: on, label: t(on ? remove : add), onOk: () => shelves.toggle(shelf, item) };
};
/** Ma liste, favoris, « Vu » et listes perso : communs aux deux menus de l'appui long. */
function shelfActions(item: Item, started = false): Action[] {
  const listed = shelves.has('watchlist', item);
  const seen = isMarked(item);
  return [
    ...(listed || (!started && canWatchlist(item)) ? [shelfAction('watchlist', item)] : []),
    shelfAction('favorites', item),
    {
      icon: 'check',
      lit: seen,
      label: t(seen ? 'action_watched_remove' : 'action_watched_add'),
      onOk: () => toggleMarked(item, !seen),
    },
    { icon: 'listplus', label: t('list_add_title'), onOk: () => nav.open('lists', { item }) },
  ];
}
/** Appui long sur une affiche. */
export function TitleMenu({ item, list }: { item: Item; list?: string }) {
  const tv = item.type === 'tv';
  const at = tv ? library.resume(item.id) : null;
  const film = tv ? null : library.progress(library.progressKey('movie', item.id));
  const saved = tv ? at : film && !library.finished(film);
  const { season, episode } = at || { season: 1, episode: 1 };
  return (
    <Menu
      title={item.title}
      sub={[t(tv ? 'badge_tv' : 'badge_movie'), item.year].filter(Boolean).join(' · ')}
      picture={image(item.backdrop, 'w500') || image(item.poster, 'w342')}
      onClose={() => nav.close()}
      actions={[
        {
          icon: 'play',
          label: t(saved ? 'action_resume' : 'menu_play'),
          onOk: () => start({ type: item.type, id: item.id, title: item.title, backdrop: item.backdrop, season: tv ? season : undefined, episode: tv ? episode : undefined }),
        },
        ...shelfActions(item),
        ...leaveList(item, list),
      ]}
    />
  );
}
/** Appui long sur une saga : elle ne se marque pas « Vu », ses films si. */
export function SagaMenu({ entry, list }: { entry: shelves.Entry; list?: string }) {
  return (
    <Menu
      title={stripSagaSuffix(entry.title)}
      sub={t('saga_badge')}
      picture={image(entry.poster, 'w342')}
      onClose={() => nav.close()}
      actions={[
        { icon: 'info', label: t('saga_open'), onOk: () => nav.open('saga', { id: entry.id }) },
        shelfAction('watchlist', entry),
        shelfAction('favorites', entry),
        { icon: 'listplus', label: t('list_add_title'), onOk: () => nav.open('lists', { item: entry }) },
        ...leaveList(entry, list),
      ]}
    />
  );
}
/** Appui long sur une carte « Reprendre », ou sur un titre « En cours » ([remove] : mot du bouton). */
export const ResumeMenu = ({ held: { entry }, item, remove = 'action_continue_remove', onHide, onClose }: { held: Pick<Resume[0], 'entry'>; item: Item; remove?: string; onHide: () => void; onClose: () => void }) => (
  <Menu
    title={item.title}
    sub={[entry.type === 'tv' ? t('player_episode_short', entry.season!, entry.episode!) : t('badge_movie'), entry.newSeason ? t('library_new_season') : ''].filter(Boolean).join(' · ')}
    picture={image(item.backdrop, 'w500')}
    onClose={onClose}
    actions={[
      { icon: 'info', label: t('action_open'), onOk: () => openItem(item) },
      ...shelfActions(item, true),
      {
        icon: 'minus',
        label: t(remove),
        onOk: () => {
          hideContinue(entry.type, entry.id);
          onHide();
        },
      },
    ]}
  />
);

/** « Mon année » annoncée en décembre, au-dessus de « Reprendre », jusqu'à « Ne plus afficher ». Même règle que le site. */
const yearAnnounced = () => {
  const a = account();
  return limit() ? null : wrappedHomeBannerYear({ now: new Date(), collection: store.get('privacy_data_collection'), tv: false, token: a && a.token, closedYear: store.get(WRAPPED_HOME_BANNER_KEY) });
};
const YearCard = ({ year, posters, onFocus }: { year: number; posters: string[]; onFocus: () => void }) => (
  <div class="row yrc" data-block>
    <div class="in">
      <div class="say">
        <div class="kick">{t('year_card_kicker', year)}</div>
        <div class="pt">{t('year_card_title')}</div>
        <div class="mt">{t('year_card_body')}</div>
        <div class="btns" data-row>
          <Button auto icon="play" label={t('year_card_open')} onFocus={onFocus} onOk={() => nav.open('year')} />
          <Button
            icon="x"
            label={t('year_card_close')}
            onFocus={onFocus}
            onOk={() => {
              store.set(WRAPPED_HOME_BANNER_KEY, String(year));
              setTimeout(() => focusDefault(), 0);
            }}
          />
        </div>
      </div>
      {posters.map((p) => (
        <div key={p} class="po" style={bgImage(image(p, 'w342'))} />
      ))}
    </div>
  </div>
);

/** Contenu d'une rangée : des titres, ou des cartes qui mènent à une page. */
interface Row extends Page {
  sagas?: Saga[];
  providers?: Provider[];
}
const HOME_SAGAS = 20;
/** Cartes d'Explorer : plateformes et sagas. */
const Links = ({ row, auto, onFocus }: { row: Row; auto: boolean; onFocus: () => void }) => (
  <>
    {(row.providers || []).map((p, k) => (
      <ProviderCard key={p.id} p={p} auto={auto && k === 0} onFocus={onFocus} />
    ))}
    {(row.sagas || []).map((s, k) => (
      <SagaCard key={s.id} s={s} auto={auto && k === 0} onFocus={onFocus} />
    ))}
    {row.sagas && <SeeAll onFocus={onFocus} onOk={() => nav.open('sagas')} />}
  </>
);
/** Un groupe recommandé peut être court : le serveur en donne trois titres au moins. */
const enough = (r: RowSpec) => (r.rank || r.kind ? 3 : 6);
const linksOf = (cards: Row | null) => cards && (cards.providers || cards.sagas);
async function load(s: RowSpec): Promise<Row> {
  const none = { items: [], more: false };
  if (s.kind === 'sagas') return { ...none, sagas: await sagas(HOME_SAGAS) };
  if (s.kind === 'providers') return { ...none, providers: await homeProviders() };
  return titles(s);
}

export function Browse({ page }: { page: string }) {
  const home = page === 'home';
  const chosen = home ? inSeason(homeRows()) : PAGES[page];
  /** Recommandations du profil ; `null` : pas encore là. */
  const [taste, setTaste] = useState<Tastes | null>(null);
  const specs = useMemo(
    () =>
      chosen.reduce((all: RowSpec[], id) => {
        const s = ROWS[id];
        const groups = s.kind && s.kind !== 'providers' && s.kind !== 'sagas' ? (taste && taste[s.kind]) || [] : null;
        return all.concat(groups ? groups.map((g) => (s.each ? groupRow(s, g.key, g.name) : s)) : s);
      }, []),
    [chosen.join(), taste],
  );
  /** Groupe recommandé d'une rangée, déjà rempli. */
  const personalOf = (s: RowSpec) => (taste && s.kind && taste[s.kind] ? taste[s.kind].filter((g) => s.id === (s.each ? `${s.id.split(':')[0]}:${g.key}` : s.id))[0] : null);
  const [genre, setGenre] = useState(0);
  const [hero, setHero] = useState<HeroInfo | null>(null);
  const [rows, setRows] = useState<{ [id: string]: Row | 'error' }>({});
  /** Rangée qui a le focus : par son nom, car les recommandations arrivent au-dessus. */
  const [atId, setAt] = useState('');
  const at = Math.max(0, specs.map((s) => s.id).indexOf(atId));
  /** Carte « Reprendre » qui a le focus. */
  const [card0, setCard0] = useState(0);
  const [resume, setResume] = useState<Resume>([]);
  /** Carte « Reprendre » dont le menu est ouvert. */
  const [held, setHeld] = useState<Resume[0] | null>(null);
  const [again, setAgain] = useState(0);
  const asked = useRef<{ [id: string]: boolean }>({});
  const timer = useRef<any>(null);
  const linked = account();
  const scope = [chosen.join(), limit(), uiLang(), linked ? linked.profileId : '', again].join('|');

  const opened = useRef(0);
  useEffect(() => {
    opened.current = Date.now();
    asked.current = {};
    setRows({});
    setHero(null);
    setAt('');
  }, [scope]);

  const personal = chosen.some((id) => ['because', 'genres', 'also'].indexOf(ROWS[id].kind || '') >= 0);
  useEffect(() => {
    setTaste(null);
    if (!personal) return;
    let alive = true;
    tastes().then((found) => alive && setTaste(found));
    return () => {
      alive = false;
    };
  }, [scope, tastesOn()]);
  // Rangées arrivées au-dessus du focus : la page se recale sur lui.
  useLayoutEffect(() => {
    const now = document.activeElement as HTMLElement | null;
    if (taste && now && list0.current && list0.current.contains(now)) focus(now);
  }, [taste]);

  // Reprise : relue à chaque retour sur l'accueil.
  const front = nav.top()!.name === page;
  // Relue aussi toutes les trois minutes à l'écran, et au réveil (le délai laisse au réseau le temps de revenir).
  const [turn, setTurn] = useState(0);
  useEffect(() => {
    if (!home || !front) return;
    const next = () => setTurn((n) => n + 1);
    let wake: any;
    const woken = () => {
      clearTimeout(wake);
      if (!document.hidden) wake = setTimeout(next, 3000);
    };
    const every = setInterval(() => document.hidden || next(), 3 * 60000);
    document.addEventListener('visibilitychange', woken);
    return () => {
      clearInterval(every);
      clearTimeout(wake);
      document.removeEventListener('visibilitychange', woken);
    };
  }, [home, front]);
  useEffect(() => {
    if (!home || !front) return;
    let alive = true;
    continueRow().then(async (all) => {
      const found: Resume = [];
      // Par paquets : la rangée n'a pas de limite, et TMDB n'est demandé que pour ce que le serveur n'a pas donné.
      for (let n = 0; n < all.length && alive; n += 20) {
        const first = (await Promise.all(all.slice(n, n + 20).map(existing))).filter((e): e is library.Continue => !!e);
        const [items, eps] = await Promise.all([
          Promise.all(first.map((e) => e.item || tmdb(`/${e.type}/${e.id}`).then((d) => toItem(d, e.type), () => null))),
          // Nom et résumé de l'épisode en cours, pour le bandeau.
          Promise.all(first.map((e) => (e.item ? { title: (e.meta && e.meta.episodeName) || '', overview: e.episodeOverview || '' } : e.type === 'tv' ? episodes(e.id, e.season!).then((all) => all.filter((x) => x.number === e.episode)[0] || null, () => null) : null))),
        ]);
        const ok = limit() ? new Set((await allowed(items.filter(Boolean) as Item[])).map(keyOf)) : null;
        found.push(...first.map((entry, i) => ({ entry, item: items[i], ep: eps[i] })).filter((r) => (r.item || r.entry.meta) && (!ok || ok.has(keyOf(r.entry)))));
        // Pas raccourcie pendant la relecture : le focus peut être loin dans la rangée.
        if (alive) setResume((now) => (n + 20 >= all.length || found.length > now.length ? found.slice() : now));
      }
      if (alive && !all.length) setResume([]);
    });
    return () => {
      alive = false;
    };
  }, [scope, front, turn]);

  // Rangées chargées à l'approche du focus.
  useEffect(() => {
    let alive = true;
    let ahead = 0;
    specs.forEach((s, n) => {
      // Trois rangées d'avance ; une rangée en panne ne compte pas, la suivante est essayée.
      if (n > at && rows[s.id] !== 'error') ahead++;
      if (ahead > 3 || asked.current[s.id] || personalOf(s)) return;
      asked.current[s.id] = true;
      const marks = asked.current;
      const put = (p: Row | 'error') => marks === asked.current && setRows((r) => ({ ...r, [s.id]: p }));
      load(s).then(put, () => put('error'));
    });
    return () => {
      alive = false;
      void alive;
    };
  }, [at, scope, rows, specs]);

  const show = (info: HeroInfo) => {
    clearTimeout(timer.current);
    timer.current = setTimeout(() => setHero(info), 160);
  };
  /** Le bandeau garde son titre, sans bande-annonce. */
  const rest = () => {
    clearTimeout(timer.current);
    setHero((h) => h && { ...h, still: true });
  };
  useEffect(() => () => clearTimeout(timer.current), []);

  const pages = usePages(genre ? genreSpec(page, genre) : null);
  const list0 = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (list0.current) list0.current.scrollTop = 0;
  }, [genre]);
  const lead0 = genre ? pages.items[0] : null;
  useEffect(() => {
    // Genre choisi : le bandeau prend son premier titre.
    if (lead0) setHero({ item: lead0, still: true });
  }, [genre, lead0 && keyOf(lead0)]);
  // Retour sur « Tout » : il revient au premier titre de la page.
  const all = useRef(true);
  useEffect(() => {
    if (!genre && !all.current) setHero(null);
    all.current = !genre;
  }, [genre]);

  const shown = useMemo(() => {
    const seen = new Set<string>();
    return specs.map((spec) => {
      const group = personalOf(spec);
      const p = group ? { items: group.items, more: false } : rows[spec.id];
      if (!p || p === 'error') return { spec, items: null, error: p === 'error', cards: null };
      return { spec, items: unseen(p.items, seen, !!spec.rank), error: false, cards: p as Row };
    });
  }, [rows, scope, specs]);

  // Les rangées arrivent dans le désordre : tant que rien n'est touché, la page s'ouvre sur la plus haute.
  const highest = shown.filter(({ spec, items, cards }) => {
    const links = linksOf(cards);
    return links ? links.length : items && items.length >= enough(spec);
  })[0];
  const year = home && !genre ? yearAnnounced() : null;
  const top = year ? 'year' : resume.length ? 'resume' : highest && highest.spec.id;
  useEffect(() => {
    if (top && front && untouched(opened.current)) focusDefault();
  }, [top]);

  if (shown.every((r) => r.error)) return <Message title={t('error_title')} body={failure()} action={t('action_retry')} onOk={() => setAgain(again + 1)} />;
  if (shown.every((r) => r.items && !r.items.length && !r.cards.sagas && !r.cards.providers))
    return <Message title={t('age_page_empty_title')} body={t('age_page_empty_body', limit())} action={t('action_retry')} onOk={() => setAgain(again + 1)} />;

  const resumeHero = ({ entry, item, ep }: Resume[0]): HeroInfo => {
    const hidden = (what: 'episodeNames' | 'episodeOverviews') => entry.type === 'tv' && hides(what, entry.id, entry.season!, entry.episode!);
    const name = hidden('episodeNames') ? '' : (ep && ep.title) || (entry.meta && entry.meta.episodeName);
    const base = item || { id: entry.id, type: entry.type, title: entry.meta!.title, overview: '', poster: null, backdrop: entry.meta!.backdrop, year: '', rating: 0 };
    // Résumé de l'épisode s'il existe, sinon celui de la série ou du film.
    const about = (ep && ep.overview) || base.overview;
    return {
      item: { ...base, overview: [placeholder(name) ? '' : name, about && hidden('episodeOverviews') ? t('spoiler_overview') : about].filter(Boolean).join(' · ') },
      kicker: entry.type === 'tv' ? t('resume_kicker', entry.season!, entry.episode!) : undefined,
      resume: keyOf(entry),
    };
  };
  const first = shown.filter((r) => r.items && r.items.length)[0];
  const card = hero && hero.resume && resume.filter((r) => keyOf(r.entry) === hero.resume)[0];
  const lead = card ? { ...resumeHero(card), still: hero!.still } : hero || (resume[0] ? resumeHero(resume[0]) : first ? { item: first.items![0] } : null);
  /** Affiches de la carte « Mon année » : ce que la personne regarde, sinon la première rangée. */
  const posters = resume.map((r) => r.item).concat(first ? first.items! : []).map((i) => i && i.poster).filter((p, n, l): p is string => !!p && l.indexOf(p) === n).slice(0, 3);
  return (
    <div>
      {held && <ResumeMenu held={held} item={{ ...resumeHero(held).item, ...held.item }} onHide={() => setResume(resume.filter((r) => r !== held))} onClose={() => setHeld(null)} />}
      {lead && <Hero info={lead} video={!!hero && front && store.prefs().banner} />}
      <div class="rows" data-sy={genre ? '72' : 'row'} ref={list0}>
        {genre > 0 && <PosterGrid pages={pages} auto={false} onFocus={(item) => show({ item })} />}
        {year && <YearCard year={year} posters={posters} onFocus={() => (setAt(''), rest())} />}
        {!genre && home && resume.length > 0 && (
          <Strip title={t('row_continue')} kind="resume" pad={54}>
            {resume.map((r, k) => (
              <ContinueCard
                key={keyOf(r.entry)}
                entry={r.entry}
                item={r.item}
                far={Math.abs(k - card0) > 8}
                onHold={() => setHeld(r)}
                onFocus={() => {
                  setAt('');
                  setCard0(k);
                  show(resumeHero(r));
                }}
                onOk={() =>
                  start({
                    type: r.entry.type, id: r.entry.id, season: r.entry.season, episode: r.entry.episode, animeMode: r.entry.animeMode, title: (r.item && r.item.title) || r.entry.meta!.title, backdrop: r.item && r.item.backdrop,
                  })
                }
              />
            ))}
          </Strip>
        )}
        {!genre &&
          shown.map(({ spec, items, error, cards }, n) => {
            const links = linksOf(cards);
            if (error || (links ? !links.length : items && items.length < enough(spec))) return null;
            // Rangées loin du focus : cases vides, pour ménager la mémoire de la télé.
            const near = Math.abs(n - at) <= 3;
            return (
              <Strip title={titleOf(spec)} key={spec.id}>
                {links && <Links row={cards!} auto={n === 0 && !resume.length && !year} onFocus={() => (setAt(spec.id), rest())} />}
                {!links && (!items || !near) &&
                  [0, 1, 2, 3, 4, 5, 6, 7].map((i) => (
                    <div class="card post" key={`vide${i}`}>
                      <div class="im" />
                    </div>
                  ))}
                {near &&
                  (items || []).map((i, k) => (
                    <TitlePoster
                      key={keyOf(i)}
                      item={i}
                      rank={spec.rank ? k + 1 : undefined}
                      auto={n === 0 && k === 0 && !resume.length && !year}
                      onFocus={() => {
                        setAt(spec.id);
                        show({ item: i });
                      }}
                    />
                  ))}
                {items && near && !spec.rank && !spec.kind && (
                  <SeeAll
                    onFocus={() => {
                      setAt(spec.id);
                      rest();
                    }}
                    onOk={() => nav.open('collection', { spec })}
                  />
                )}
              </Strip>
            );
          })}
        {!genre && <div style={{ height: '560px' }} />}
      </div>
      {!home && (
        <div class="genres" data-late>
          <div class="chips" data-row data-sx="24">
            {[0].concat(GENRES[page]).map((g) => (
              <Chip key={g} label={t(g ? `genre_${g}` : 'genre_all')} on={g === genre} onFocus={rest} onOk={() => setGenre(g)} />
            ))}
          </div>
        </div>
      )}
    </div>
  );
}

/** « Voir tout » : la liste entière d'une rangée ; le titre choisi est nommé sous le sien. */
export function Collection({ spec }: { spec: RowSpec }) {
  const pages = usePages(spec);
  const [at, setAt] = useState<Item | null>(null);
  const item = at || pages.items[0];
  return (
    <div>
      <div class="coll">
        <h1 class="cut">{titleOf(spec)}</h1>
        <div class="line">
          {item && <Badge type={item.type} />}
          {item && <span class="mts">{item.title}</span>}
          {item && <span class="mt" style={{ marginLeft: '8px' }}><Starred text={[item.year, item.rating > 0 ? stars(item.rating) : ''].filter(Boolean).map((x) => ` · ${x}`).join('')} /></span>}
        </div>
      </div>
      <div class="collg" data-sy="24">
        <PosterGrid pages={pages} auto onFocus={setAt} />
      </div>
    </div>
  );
}
