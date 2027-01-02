import { useEffect, useRef, useState } from 'preact/hooks';
import { soonState } from '../../../../src/components/uhd/uhdProgress';
import { showsBest, UHD_BEST_LABEL, UhdBest, UhdQuality } from '../../../../src/utils/uhdBoard';
import { limit } from '../lib/age';
import { duration, failure, t } from '../lib/i18n';
import { Item, keyOf } from '../lib/tmdb';
import { moreTitles, Progress, progressOf, uhdBoard, uhdPage, UhdRow } from '../lib/uhd';
import { Chip, Message, Spinner, Strip, useFirstCard, useLoad } from '../ui/parts';
import { TitlePoster } from './browse';

/** Le serveur relit sa liste au plus une fois par minute. */
const REFRESH = 60000;

const name = (q: UhdQuality) => (q === 'all' ? t('calendar_all') : q === 'other' ? t('uhd_other') : q === '4k' ? '4K' : q);
/** « Films en 4K » ; « Tout » et « Autres » ne se disent pas « en … ». */
const say = (key: string, plain: string, q: UhdQuality) => (showsBest(q) ? t(plain) : t(key, name(q)));

const soonText = (progress: Progress, item: Item): string => {
  const p = progress[keyOf(item)];
  // Sorti de la liste depuis l'ouverture de la page : il se regarde.
  if (!p) return t('uhd_ready');
  const { unit, count } = soonState(p.steps, p.rates);
  return unit === 'minute' || unit === 'time' ? t('uhd_ready_in', duration(count)) : unit === 'days' ? t('uhd_ready_days', count) : t(`uhd_${unit}`);
};

/** Les affiches suivantes arrivent quand on approche du bout. */
function Row({ row, title, note, mixed, auto, progress }: { row: UhdRow; title: string; note?: string; mixed: boolean; auto?: boolean; progress?: Progress }) {
  const [now, set] = useState(row);
  const busy = useRef(false);
  const alive = useRef(true);
  useEffect(() => () => void (alive.current = false), []);
  const more = (n: number) => {
    if (busy.current || n < now.items.length - 10 || now.next >= now.titles.length) return;
    busy.current = true;
    moreTitles(now).then((got) => alive.current && set(got), () => {}).then(() => (busy.current = false));
  };
  const bests: { [key: string]: UhdBest | undefined } = {};
  if (mixed) now.titles.forEach((x) => (bests[`${x.kind}:${x.tmdb}`] = x.best));
  if (!now.items.length) return null;
  return (
    <Strip title={title} note={note}>
      {now.items.map((i, n) => {
        const best = bests[keyOf(i)];
        const card = (
          <TitlePoster key={keyOf(i)} item={i} auto={auto && n === 0} onFocus={() => more(n)}>
            {best && <span class={best === '4k' ? 'n soon' : 'n'}>{UHD_BEST_LABEL[best]}</span>}
          </TitlePoster>
        );
        return progress ? (
          <div class="nc" key={keyOf(i)}>
            {card}
            <div class="ct cut">{i.title}</div>
            <div class="cs cut">{soonText(progress, i)}</div>
          </div>
        ) : (
          card
        );
      })}
    </Strip>
  );
}

/** Page 4K du site, sans sa grande image : ce qui se regarde avec notre source, puis ce qui arrive. */
export function UhdScreen() {
  const [quality, setQuality] = useState<UhdQuality>('4k');
  const [qualities, setQualities] = useState<UhdQuality[]>([]);
  const [progress, setProgress] = useState<Progress>({});
  const l = useLoad(() => uhdPage(quality), [quality, limit()]);
  const page = l.value;
  useFirstCard(!!page || l.error);
  useEffect(() => {
    if (!page) return;
    setQualities(page.board.qualities);
    let last = progressOf(page.board.upcoming, {});
    setProgress(last);
    if (!page.soon.items.length) return;
    let alive = true;
    const timer = setInterval(() => uhdBoard(quality).then((b) => alive && setProgress((last = progressOf(b.upcoming, last))), () => {}), REFRESH);
    return () => {
      alive = false;
      clearInterval(timer);
    };
  }, [page]);
  // Un serveur pas encore à jour rend la 4K quoi qu'on demande.
  const shown = page ? page.board.quality : quality;
  const mixed = showsBest(shown);
  const filled = page ? [page.movies, page.series, page.soon].map((r) => r.items.length > 0) : [];
  const first = filled.indexOf(true);
  return (
    <div class="scroll sub" data-sy="row" data-off="260">
      <h1 class="tt">{shown === 'all' || shown === 'other' ? t(`uhd_in_${shown}`) : t('uhd_in', name(shown))}</h1>
      {qualities.length > 1 && (
        <div class="chips" data-row data-sx="24" data-block>
          {qualities.map((q) => (
            <Chip key={q} label={name(q)} on={q === quality} auto={!!page && first < 0 && q === quality} onOk={() => setQuality(q)} />
          ))}
        </div>
      )}
      {!page && !l.error && <Spinner />}
      {l.error && <Message title={t('sagas_error')} body={failure(true)} action={t('action_retry')} onOk={l.retry} />}
      {page && first < 0 && <p class="body none">{limit() ? t('age_grid_empty') : say('uhd_empty', 'uhd_empty_plain', shown)}</p>}
      {page && first >= 0 && (
        <div class="uhd" key={`${shown}|${limit()}`}>
          <Row row={page.movies} title={say('uhd_movies', 'nav_movies', shown)} mixed={mixed} auto={first === 0} />
          <Row row={page.series} title={say('uhd_series', 'nav_series', shown)} mixed={mixed} auto={first === 1} />
          <Row row={page.soon} title={say('uhd_soon', 'uhd_soon_plain', shown)} note={say('uhd_hint', 'uhd_hint_plain', shown)} mixed={mixed} auto={first === 2} progress={progress} />
          <p class="mt src">{t(shown === '4k' ? 'uhd_note_4k' : shown === 'other' ? 'uhd_note_other' : 'uhd_note')}</p>
        </div>
      )}
    </div>
  );
}
