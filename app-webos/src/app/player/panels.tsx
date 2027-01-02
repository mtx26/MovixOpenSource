import { useEffect, useRef, useState } from 'preact/hooks';
import { Source } from '../../shared/types';
import { current, focus, focusDefault, KEY, onKeys } from '../lib/focus';
import { comma, genresText, LANGUAGE_CODES, langName, lengthText, scheduled, stars, t, uiLang } from '../lib/i18n';
import * as library from '../lib/library';
import { codecName, declaredHeight, groups, quality } from '../lib/select';
import { hides } from '../lib/spoiler';
import * as store from '../lib/store';
import { langOf } from '../lib/subs';
import { details, Details, Episode, image, Item } from '../lib/tmdb';
import { Bar, bgImage, Brackets, Chip, F, Icon, Masked, Poster } from '../ui/parts';
import { certification } from '../screens/details';
import { setSub, SUB_CHOICES } from '../screens/settings';
import { Player } from './controller';

const PROVIDER: { [p: string]: string } = {
  VODIX: 'Vodix', PURSTREAM: 'Bravo', COFLIX: 'Multi', FSTREAM: 'FStream', WIFLIX: 'Lynx', KISSKH: 'KissKH', LINKS: 'Movix', J1F: '1J1F', VIPER: 'Viper',
  OMEGA: 'Omega', ANIME: 'Anime', VOX: 'Vox', SWIFTFLOW: 'SwiftFlow', SWIFTFLUX: 'SwiftFlux', VOLTAFLUX: 'MiamMiam',
};
/** Fournisseurs que le site nomme « Lecteurs … » : des lecteurs de plusieurs hébergeurs. */
const PLAYERS = ['FSTREAM', 'WIFLIX', 'J1F', 'SWIFTFLOW', 'OMEGA', 'COFLIX', 'VIPER', 'VOX'];

/** Épisode suivant : image, numéro et titre. */
export function NextInfo({ player: p }: { player: Player }) {
  const next = p.next!;
  const [ep, setEp] = useState<Episode | null>(null);
  useEffect(() => {
    let alive = true;
    p.episodes(next.season).then((l) => alive && setEp(l.filter((e) => e.number === next.episode)[0] || null));
    return () => {
      alive = false;
    };
  }, [next.season, next.episode]);
  // Mode anime : le nom est déjà un numéro.
  const hide = (what: 'episodeNames' | 'episodeImages') =>
    !p.target.animeMode && (hides('nextEpisodeInfo', p.target.id, next.season, next.episode) || hides(what, p.target.id, next.season, next.episode));
  const masked = hide('episodeImages');
  return (
    <div class="inf">
      <div class="im" style={masked ? {} : bgImage(image((ep && ep.still) || p.target.backdrop, 'w300'))}>
        {masked && <Masked />}
      </div>
      <div>
        <div class="kick">{p.target.animeMode ? [t('player_next_episode'), p.arc(next.season)].filter(Boolean).join(' · ') : t('player_next_kicker', next.season, next.episode)}</div>
        <div class="nmb clamp">{hide('episodeNames') ? t('episode_n', next.episode) : (ep && ep.title) || t('player_episode_short', next.season, next.episode)}</div>
      </div>
    </div>
  );
}
/** La suite de la saga : image, année et titre. */
function FilmInfo({ film }: { film: Item }) {
  return (
    <div class="inf">
      <div class="im" style={bgImage(image(film.backdrop || film.poster, 'w300'))} />
      <div>
        <div class="kick">{[t('player_saga_next'), film.year].filter(Boolean).join(' · ')}</div>
        <div class="nmb clamp">{film.title}</div>
      </div>
    </div>
  );
}
/** Carte de fin : l'épisode suivant, dont le bouton se remplit pendant le compte à rebours, ou la suite de la saga, sans compte à rebours. */
export function NextCard({ player: p, count, total, onOk }: { player: Player; count: number | null; total: number; onOk: () => void }) {
  const label = (
    <span>
      <Icon name="next" />
      {p.film ? t('player_saga_play') : count === null ? t('player_next_episode') : t('player_next_in', Math.max(0, count))}
    </span>
  );
  return (
    <F class="corner nx" auto onOk={onOk}>
      {p.film ? <FilmInfo film={p.film} /> : <NextInfo player={p} />}
      <div class="go2">
        {label}
        <b style={{ width: count === null ? '100%' : `${((total - count) / total) * 100}%` }}>{label}</b>
      </div>
      <div class="keysh mt">{t(p.ended ? 'player_next_keys_end' : 'player_next_keys')}</div>
    </F>
  );
}

/** « Tu pourrais aimer » : trois films à la fin d'un film. Le film choisi montre ses infos ; OK ouvre sa fiche. */
export function Ideas({ films, onOpen }: { films: Item[]; onOpen: (film: Item) => void }) {
  const [at, setAt] = useState(0);
  // Durée, âge et genres ne sont que dans la fiche ; le reste s'affiche sans l'attendre.
  const [full, setFull] = useState<{ [id: number]: Details }>({});
  useEffect(() => {
    let alive = true;
    films.forEach((f) => details('movie', f.id, false).then((d) => alive && setFull((all) => ({ ...all, [f.id]: d })), () => {}));
    return () => {
      alive = false;
    };
  }, [films]);
  const film = films[at];
  const d = full[film.id];
  return (
    <div class="ideas" data-layer>
      <h1 class="tt">{t('player_ideas_title')}</h1>
      <div class="line">
        <div class="line" data-row>
          {films.map((f, i) => (
            <Poster key={f.id} item={f} auto={i === 0} onFocus={() => setAt(i)} onOk={() => onOpen(f)} />
          ))}
        </div>
        <div class="about">
          <div class="nm cut">{film.title}</div>
          <div class="meta">
            {film.year && <span class="mt">{film.year}</span>}
            {d && d.rated && <span class="mt">{certification(d.rated)}</span>}
            {film.rating > 0 && <span class="mts rate">{stars(film.rating)}</span>}
            {d && d.runtime > 0 && <span class="mt">{lengthText('movie', 0, d.runtime)}</span>}
            {d && d.genres.length > 0 && <span class="mt cut">{genresText('movie', d.genres)}</span>}
          </div>
          <p class="body clamp three">{film.overview}</p>
          <div class="mt">{t('player_ideas_keys')}</div>
        </div>
      </div>
    </div>
  );
}

/** Épisodes de la série, en bas de l'écran. */
export function Episodes({ player: p, onClose }: { player: Player; onClose: () => void }) {
  const { type, id } = p.target;
  const [season, setSeason] = useState(p.target.season!);
  const [list, setList] = useState<Episode[]>([]);
  const strip = useRef<HTMLDivElement>(null);
  const first = useRef(true);
  useEffect(() => {
    let alive = true;
    setList([]);
    p.episodes(season).then((l) => {
      if (!alive) return;
      setList(l);
      // La liste s'ouvre sur l'épisode en cours ; ensuite le focus reste sur les saisons.
      if (first.current) setTimeout(() => alive && strip.current && focusDefault(strip.current), 30);
      first.current = false;
    });
    return () => {
      alive = false;
    };
  }, [season]);
  return (
    <div data-layer>
      <div class="pv" />
      <div class="eps">
        <div class="in">
          <div class="hd">
            <div class="kick">{p.target.title}</div>
            <div class="pt">{t('player_eps_title')}</div>
          </div>
          <div class="chips" data-row data-sx="96">
            {p.seasons().map((s) => (
              <Chip key={s.number} label={s.name} on={s.number === season} onFocus={() => setSeason(s.number)} onOk={() => setSeason(s.number)} />
            ))}
          </div>
          <div class="strip" data-row data-pin data-sx="96" key={season} ref={strip}>
            {list.map((e) => {
              const now = season === p.target.season && e.number === p.target.episode;
              const seen = library.progress(library.progressKey(type, id, season, e.number));
              const done = library.watched(id, season, e.number);
              const hide = (what: 'episodeNames' | 'episodeImages') => !p.target.animeMode && hides(what, id, season, e.number);
              return (
                <F
                  class="epc"
                  key={e.number}
                  auto={now}
                  current={now}
                  onOk={() => {
                    onClose();
                    if (!now) p.go(season, e.number);
                  }}
                >
                  <div class="fw">
                    <div class="im" style={hide('episodeImages') ? {} : bgImage(image(e.still || p.target.backdrop, 'w500'))}>
                      {hide('episodeImages') && <Masked />}
                      {!p.target.animeMode && <span class="num">{t('episode_short', e.number)}</span>}
                      {now && <span class="now">{t('player_eps_now')}</span>}
                      {done && !now && (
                        <span class="seen">
                          <Icon name="check" />
                        </span>
                      )}
                      {!done && !library.finished(seen) && !!library.ratio(seen) && <Bar ratio={library.ratio(seen)} />}
                    </div>
                    <Brackets />
                  </div>
                  <div class="nmb cut">{hide('episodeNames') || !e.title ? t('episode_n', e.number) : p.target.animeMode ? e.title : t('player_eps_number', e.number, e.title)}</div>
                  <div class="mt">{[scheduled(e.airDate), e.runtime > 0 ? t('duration_min', e.runtime) : ''].filter(Boolean).join(' · ')}</div>
                </F>
              );
            })}
          </div>
        </div>
      </div>
    </div>
  );
}

interface Line {
  key?: string;
  label: string;
  note?: string;
  badge?: string;
  on?: boolean;
  /** Titre de groupe au-dessus de la ligne. */
  group?: string;
  lost?: boolean;
  onOk?: () => void;
}
const FORMATS: Array<[Player['format'], string]> = [['contain', 'player_format_fit'], ['cover', 'player_format_fill'], ['fill', 'player_format_stretch']];
/** Mêmes vitesses que le lecteur du site. */
const SPEEDS = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2];
const TITLES: { [page: string]: string } = {
  source: 'player_source', quality: 'player_quality', audio: 'player_audio', subs: 'player_subtitles', style: 'player_st_title', offset: 'player_offset', speed: 'player_speed', format: 'player_format', loop: 'player_loop', reset: 'player_reset', 'reset/show': 'player_reset_ask',
  'subs/lang': 'player_subtitle_lang', 'subs/to': 'player_translate', 'style/size': 'player_st_size', 'style/color': 'player_st_color', 'style/font': 'subs_font', 'style/background': 'player_st_background',
  'style/position': 'player_st_position', 'style/outline': 'player_st_outline',
};
const ROOTS = ['source', 'quality', 'audio', 'subs', 'style', 'offset', 'speed', 'format', 'loop', 'reset'];
const speedName = (n: number) => (n === 1 ? t('player_normal') : `×${comma(n)}`);
const offsetName = (n: number) => `${n > 0 ? '+' : ''}${comma(n.toFixed(1))} s`;
const styleName = (key: string, v: any): string => {
  if (key === 'font') return t(`subs_font_${v}`);
  if (key === 'color' && !store.SUB_COLORS[v]) return t('subs_color_other');
  if (key === 'color' || key === 'position') return t(`player_st_${v}`);
  if (key === 'outline') return t(v ? 'player_st_outline_on' : 'player_st_outline_off');
  return key === 'background' && !v ? t('player_st_no_background') : t('player_st_percent', v);
};
export const parentOf = (page: string): string | null => (page.indexOf('/') > 0 ? page.slice(0, page.lastIndexOf('/')) : page && page !== 'party' ? '' : null);
/** Panneau en deux colonnes : la liste à droite, le détail ouvert à sa gauche ; Gauche et Droite passent de l'une à l'autre. */
export function useSides(page: string, open: (page: string | null) => void, opened: () => Element | null | undefined) {
  const main = useRef<HTMLDivElement>(null);
  const side = useRef<HTMLDivElement>(null);
  const latest = useRef<(code: number) => boolean>(() => false);
  latest.current = (code) => {
    const el = current();
    if (el instanceof HTMLInputElement && !el.readOnly) return false;
    const inSide = !!el && !!side.current && side.current.contains(el);
    if (code === KEY.left) {
      open(inSide || !page ? parentOf(page) : null);
      return true;
    }
    if (code !== KEY.right) return false;
    if (inSide) focus(opened() as HTMLElement);
    // Une action sans page à ouvrir se fait avec OK seulement.
    else if (el && el.classList.contains('orow') && !el.classList.contains('act')) el.click();
    return true;
  };
  useEffect(() => onKeys((code) => latest.current(code)), []);
  return { main, side };
}

/** Réglages de lecture : la liste à droite, le réglage ouvert à sa gauche. [open] : `null` ferme tout. */
export function Panel({ player: p, page, open }: { player: Player; page: string; open: (page: string | null) => void }) {
  const sub = p.sub;
  const cur = p.current;
  const style = store.prefs().sub;
  const root = page.split('/')[0];
  const from = useRef(root || 'source');
  if (root) from.current = root;
  const rowOf = (name: string) => main.current && main.current.children[ROOTS.indexOf(name) + 1];
  const { main, side } = useSides(page, open, () => rowOf(root));
  useEffect(() => {
    if (page) focusDefault(side.current!);
    else focus(rowOf(from.current) as HTMLElement);
  }, [page]);

  const audios = p.audios();
  // Piste seule et sans langue : celle de la source.
  const only = audios.length !== 1 || !cur ? '' : cur.language === 'VF' ? langName('fr') : cur.language === 'UNKNOWN' ? '' : t('player_audio_original');
  const audioName = (a: { id: number; name: string; lang: string }) => a.name || (a.lang ? langName(a.lang) : only ? only : t('player_track_n', a.id + 1));
  const inside = p.streamSubs();
  // Une ligne par définition : la plus riche.
  const levels = p.levels().filter((l, i, all) => !all.some((o) => quality(o.height) === quality(l.height) && (o.index > l.index)));
  const level = p.levels().filter((l) => l.index === p.level)[0];

  const values: { [root: string]: string } = {
    source: cur ? cur.label : '—',
    quality: level ? quality(level.height) : p.height ? quality(p.height) : t('player_auto'),
    audio: audios[p.audio] ? audioName(audios[p.audio]) : t('player_auto'),
    subs: sub.kind === 'off' ? t('player_off') : sub.kind === 'file' ? sub.track.label : (inside[sub.id] || { name: '' }).name,
    style: `${styleName('size', style.size)}, ${styleName('color', style.color)}`,
    offset: offsetName(p.subOffset),
    speed: speedName(p.speed),
    format: t(FORMATS.filter((f) => f[0] === p.format)[0][1]),
    loop: t(p.loops ? 'player_loop_on' : 'player_loop_off'),
    reset: '',
  };
  const tv = p.target.type === 'tv';
  const reset = (show?: boolean) => () => {
    p.reset(show);
    open(null);
  };
  /** Lignes qui agissent tout de suite. */
  const acts: { [root: string]: () => void } = { loop: () => p.setLoop(!p.loops), ...(tv ? {} : { reset: reset() }) };

  const sourceLine = (s: Source, device: boolean, group?: string): Line => {
    const on = !!cur && cur.id === s.id;
    const rating = p.ratings[s.id];
    const waiting = p.checking.has(s.id);
    // La qualité mesurée d'abord : celle à l'écran varie avec le réseau, et contredirait « Meilleure qualité ».
    const h = (rating && rating.height) || (on && p.height) || declaredHeight(s);
    const lost = p.failed.has(s.id);
    const ready = !device || !!s.extracted;
    const down = lost || (!on && !!rating && !!rating.dead);
    const state =
      p.extracting === s.id ? t('player_extracting_short')
        : lost && p.gone.has(s.id) ? t('source_gone')
          : down ? t('player_quality_down')
            : rating && rating.missing.length ? t('player_quality_unreadable', rating.missing.map(codecName).join(' + '))
              : t(device ? 'player_device' : 'player_server');
    const version = s.shownLang || s.langTag || (s.language === 'UNKNOWN' ? '' : s.language);
    const best = p.bestQuality();
    return {
      key: s.id, label: s.label, on, group, lost, badge: best && best.ids.indexOf(s.id) >= 0 ? t('player_quality_best') : undefined,
      note: [version, waiting && !(on && p.height) ? '…' : down ? '' : h ? quality(h) : s.quality, state].filter((x, i, a) => x && a.indexOf(x) === i).join(' · '),
      onOk: () => {
        p.choose(s);
        if (ready) open(null);
      },
    };
  };
  const own = (cur && cur.subtitles) || [];
  const lines = (): Line[] => {
    if (page === 'source') {
      const device = p.deviceRows();
      return groups(p.sources.filter((s) => !s.extracted).concat(device), store.prefs().maxQuality).reduce(
        (all, g) => all.concat(g.sources.map((s, i) =>
          sourceLine(s, device.indexOf(s) >= 0, i ? undefined : t(PLAYERS.indexOf(g.provider) < 0 ? 'player_group_provider' : 'player_group_players', PROVIDER[g.provider], g.sources.length)))),
        [] as Line[],
      );
    }
    if (page === 'quality')
      return [{ label: t('player_auto'), on: p.level < 0, onOk: () => p.setLevel(-1) } as Line].concat(levels.map((l) => ({ key: `q${l.index}`, label: quality(l.height), on: !!level && quality(level.height) === quality(l.height), onOk: () => p.setLevel(l.index) })));
    if (page === 'audio') return audios.length ? audios.map((a) => ({ key: `a${a.id}`, label: audioName(a), on: a.id === p.audio, onOk: () => p.setAudio(a.id) })) : [{ label: t('player_auto'), on: true }];
    if (page === 'subs') {
      const keep = (l: string) => !p.subLang || langOf(l) === p.subLang;
      const isFile = (url: string) => sub.kind === 'file' && sub.track.url === url;
      return ([
        { label: t('player_off'), on: sub.kind === 'off', onOk: () => p.setSub({ kind: 'off' }) },
        { label: t('player_subtitle_lang'), note: p.subLang ? langName(p.subLang) : t('player_lang_all'), onOk: () => open('subs/lang') },
        { label: t('player_translate'), note: p.translateTo ? langName(p.translateTo) : t('player_translate_none'), onOk: () => open('subs/to') },
      ] as Line[]).concat(
        own.filter((s) => keep(s.lang)).map((s) => ({ key: s.url, label: s.label, note: (s.format || '').toUpperCase(), on: isFile(s.url), onOk: () => p.setSub({ kind: 'file', track: s }) })),
        inside.filter((s) => keep(s.lang)).map((s) => ({ key: `s${s.id}`, label: s.name, on: sub.kind === 'stream' && sub.id === s.id, onOk: () => p.setSub({ kind: 'stream', id: s.id }) })),
        p.searched.filter((s) => keep(s.lang)).slice(0, 80).map((s, i) => ({
          key: s.url, label: langName(s.lang), note: [s.source, s.label].filter(Boolean).join(' · '), on: isFile(s.url), group: i ? undefined : t('player_group_searched_subs'), onOk: () => p.setSub({ kind: 'file', track: s }),
        })),
      );
    }
    if (page === 'subs/lang') {
      const counts: { [l: string]: number } = {};
      own.map((s) => langOf(s.lang)).concat(inside.map((s) => s.lang), p.searched.map((s) => s.lang)).filter(Boolean).forEach((l) => (counts[l] = (counts[l] || 0) + 1));
      const first = (l: string) => (l === 'fr' ? 0 : l === 'en' ? 1 : 2);
      const all = Object.keys(counts).sort((a, b) => first(a) - first(b) || langName(a).localeCompare(langName(b)));
      const pick = (l: string | null) => () => {
        p.subLang = l;
        open('subs');
      };
      return [{ label: t('player_lang_all'), note: String(Object.keys(counts).reduce((n, l) => n + counts[l], 0)), on: !p.subLang, onOk: pick(null) } as Line].concat(
        all.map((l) => ({ key: l, label: langName(l), note: String(counts[l]), on: p.subLang === l, onOk: pick(l) })),
      );
    }
    if (page === 'subs/to') {
      const pick = (l: string | null) => () => {
        p.setTranslation(l);
        open('subs');
      };
      return [{ label: t('player_translate_none'), on: !p.translateTo, onOk: pick(null) } as Line].concat(LANGUAGE_CODES.map((l) => ({ key: l, label: langName(l), on: p.translateTo === l, onOk: pick(l) })));
    }
    if (page === 'style') return (['size', 'color', 'font', 'background', 'position', 'outline'] as const).map((k) => ({ label: t(TITLES[`style/${k}`]), note: styleName(k, style[k]), onOk: () => open(`style/${k}`) }));
    if (page.indexOf('style/') === 0) {
      const key = page.slice(6) as keyof typeof SUB_CHOICES;
      return (SUB_CHOICES[key]() as Array<[any, string]>).map(([v]) => ({ label: styleName(key, v), on: style[key] === v, onOk: () => setSub({ [key]: v }) }));
    }
    if (page === 'offset') return ([-3, -0.5, 0.5, 3].map((n) => ({ label: offsetName(n), onOk: () => p.setOffset(p.subOffset + n) })) as Line[]).concat({ label: t('player_offset_reset'), onOk: () => p.setOffset(0) });
    if (page === 'speed') return SPEEDS.map((n) => ({ label: speedName(n), on: p.speed === n, onOk: () => p.setSpeed(n) }));
    if (page === 'format') return FORMATS.map(([f, name]) => ({ label: t(name), on: p.format === f, onOk: () => p.setFormat(f) }));
    if (page === 'reset')
      return [
        { label: t('player_reset_episode'), note: t('player_reset_episode_note'), onOk: reset() },
        { label: t('player_reset_show'), note: t('player_reset_show_note'), onOk: () => open('reset/show') },
      ];
    if (page === 'reset/show')
      return [
        { label: t('list_cancel'), onOk: () => open('reset') },
        { label: t('player_reset_do'), note: t('player_reset_do_note'), onOk: reset(true) },
      ];
    return [];
  };
  const shown = lines();
  return (
    <div data-layer>
      <div class="pv" />
      {page && (
        <div class="side s" data-col ref={side} key={page}>
          <div class="pt">{t(TITLES[page])}</div>
          <div class="list" data-sy>
            {shown.map((o, i) => (
              <div key={o.key || `${i}${o.label}`}>
                {o.group && <div class="grp">{o.group}</div>}
                <F class={`opt ${o.on ? 'on' : ''} ${o.lost ? 'lost' : ''}`} auto={o.on} onOk={o.onOk}>
                  <div class="l1">
                    <span class="nmb cut">{o.label}</span>
                    {o.on && <Icon name="check" />}
                  </div>
                  {(o.note || o.badge) && (
                    <div class="l2">
                      {o.badge && <span class="tag">{o.badge}</span>}
                      <small class="cut">{o.note}</small>
                    </div>
                  )}
                </F>
              </div>
            ))}
          </div>
        </div>
      )}
      <div class="side m" data-col ref={main}>
        <div class="pt">{t('player_settings')}</div>
        {/* Dans un salon, la lecture est commune : ni boucle ni remise à zéro. */}
        {ROOTS.filter((name) => !p.together || (name !== 'loop' && name !== 'reset')).map((name) => (
          <F class={`orow ${name === root ? 'on' : ''} ${acts[name] ? 'act' : ''}`} key={name} onOk={acts[name] || (() => open(name))}>
            <span class="nmb">{t(TITLES[name])}</span>
            <span class="v cut">{values[name]}</span>
            {name !== 'loop' && name !== 'reset' && <Icon name="chevron" />}
          </F>
        ))}
      </div>
    </div>
  );
}
