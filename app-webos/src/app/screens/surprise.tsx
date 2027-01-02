import { ComponentChildren } from 'preact';
import { useEffect, useRef, useState } from 'preact/hooks';
import { questions, SuggestionAnswers, SuggestionOption } from '../../../../src/utils/suggestionQuiz';
import { limit } from '../lib/age';
import { ANIME_KEYWORD, Filter } from '../lib/explore';
import { current, focus, KEY, onKeys } from '../lib/focus';
import { failure, stars, t } from '../lib/i18n';
import { canWatchlist } from '../lib/marks';
import * as nav from '../lib/nav';
import * as shelves from '../lib/shelves';
import * as store from '../lib/store';
import { popular, suggest } from '../lib/suggestions';
import { image, Item, keyOf } from '../lib/tmdb';
import { bgImage, Brackets, Button, Chip, F, Icon, Spinner } from '../ui/parts';
import { Badge, openItem } from './browse';

const ANIME = { genres: [16], minRating: 6, keyword: ANIME_KEYWORD };
const LUCKY: { [kind: string]: [string, Filter[]] } = {
  all: ['surprise_all', [{ type: 'movie', minRating: 6 }, { type: 'tv', minRating: 6 }]],
  movie: ['badge_movie', [{ type: 'movie', minRating: 6 }]],
  tv: ['badge_tv', [{ type: 'tv', minRating: 6 }]],
  anime: ['surprise_anime', [{ type: 'movie', ...ANIME }, { type: 'tv', ...ANIME }]],
};
type Failure = 'down' | 'none' | null;

/** Le titre tiré, et ses boutons. */
const Drawn = ({ pick, failed, children }: { pick: Item | null; failed: Failure; children: ComponentChildren }) => (
  <div class="surp">
    {pick && (
      <div class="bg">
        {pick.backdrop ? <div class="pic fade" key={pick.id} style={bgImage(image(pick.backdrop, 'w1280'))} /> : <div class="pst fade" key={pick.id} style={bgImage(image(pick.poster, 'w500'))} />}
      </div>
    )}
    {!pick && !failed && <Spinner />}
    <div class="sin">
      {pick && (
        <div>
          <div class="line">
            <Badge type={pick.type} />
          </div>
          <h1 class="hh cut">{pick.title}</h1>
          <div class="meta">
            {pick.rating > 0 && <span class="mts rate">{stars(pick.rating)}</span>}
            {pick.year && <span class="mt">{pick.year}</span>}
          </div>
          <p class="body clamp two">{pick.overview}</p>
        </div>
      )}
      {failed === 'down' && <h2>{t('surprise_error')}</h2>}
      {failed && <p class="body">{failed === 'down' ? failure() : t('age_grid_empty')}</p>}
    </div>
    <div class="btns" data-row>
      {children}
    </div>
  </div>
);
const Later = ({ item }: { item: Item }) => {
  if (!canWatchlist(item)) return null;
  const listed = shelves.has('watchlist', item);
  return <Button icon="mark" full={listed} lit={listed} label={t('nav_watchlist')} onOk={() => shelves.toggle('watchlist', item)} />;
};

/** Un titre tiré parmi les populaires, à ouvrir ou à relancer ; ou choisi par le questionnaire. */
export function SurpriseScreen() {
  const [kind, setKind] = useState('all');
  const [pick, setPick] = useState<Item | null>(null);
  const [failed, setFailed] = useState<Failure>(null);
  const [asking, setAsking] = useState(false);
  const [back, setBack] = useState(false);
  const pool = useRef<{ [from: string]: Item[] }>({});
  const run = useRef(0);
  // Une réserve par limite d'âge : la changer efface le titre affiché et en tire un autre.
  const from = `${kind}:${limit()}`;
  store.useStore();
  const draw = async () => {
    const mine = ++run.current;
    setFailed(null);
    let error: Failure = null;
    if (!(pool.current[from] || []).length) {
      const got = await popular(LUCKY[kind][1]);
      if (mine !== run.current) return;
      error = got.error;
      pool.current[from] = got.pool;
    }
    const next = pool.current[from].pop();
    if (next) setPick(next);
    else setFailed(error);
  };
  useEffect(() => {
    setPick(null);
    draw();
    return () => {
      run.current++;
    };
  }, [from]);
  useEffect(() => {
    if (back && !asking) focus(document.querySelector<HTMLElement>('.surp [data-quiz]'));
  }, [asking]);
  if (asking) return <Quiz key={limit()} onClose={() => (setBack(true), setAsking(false))} />;
  return (
    <Drawn pick={pick} failed={failed}>
      {failed === 'down' ? <Button auto current label={t('action_retry')} onOk={draw} /> : <Button auto icon="dice" label={t('surprise_again')} onOk={draw} />}
      <Button data-quiz icon="question" label={t('sugg_quiz')} onOk={() => setAsking(true)} />
      {pick && <Button icon="info" label={t('action_open')} onOk={() => openItem(pick)} />}
      {pick && <Later item={pick} />}
      <i class="sep" />
      {Object.keys(LUCKY).map((k) => (
        <Chip key={k} label={t(LUCKY[k][0])} on={k === kind} onOk={() => setKind(k)} />
      ))}
    </Drawn>
  );
}

const EMOJIS: { [question: string]: string[] } = { mood: ['😄', '😢', '😌', '🤩'], company: ['🧘', '💑', '👥', '👨‍👩‍👧'], intention: ['📚', '🌍', '😂', '🛋️'] };
const iconOf = (o: SuggestionOption, question: string) => (o.length === 'series' ? 'tv' : question === 'era' ? 'cal' : 'clock');

/** Les questions du site, puis un titre qui y répond. Retour : question précédente ; depuis le titre ou la première, « Au hasard ». */
function Quiz({ onClose }: { onClose: () => void }) {
  const [step, setStep] = useState(0);
  const [answers, setAnswers] = useState<SuggestionAnswers>({});
  const [pick, setPick] = useState<Item | null>(null);
  const [failed, setFailed] = useState<Failure>(null);
  const seen = useRef<string[]>([]);
  const run = useRef(0);
  const me = useRef(nav.top()!.key);
  const done = step === questions.length;
  const draw = async (given: SuggestionAnswers) => {
    const mine = ++run.current;
    setPick(null);
    setFailed(null);
    const got = await suggest(given, seen.current);
    if (mine !== run.current) return;
    if (got.item) seen.current.push(keyOf(got.item));
    setPick(got.item || null);
    setFailed(got.item ? null : got.error);
  };
  const restart = () => {
    run.current++;
    seen.current = [];
    setAnswers({});
    setStep(0);
  };
  const go = (given: SuggestionAnswers) => {
    setAnswers(given);
    setStep(step + 1);
    if (step + 1 === questions.length) draw(given);
  };
  useEffect(() => () => void run.current++, []);
  useEffect(
    () =>
      onKeys((code) => {
        // Une fiche ouverte par-dessus garde son propre Retour.
        if (code !== KEY.back || nav.top()!.key !== me.current) return false;
        if (done || !step) onClose();
        else setStep(step - 1);
        return true;
      }),
    [step],
  );
  // La réponse donnée d'abord, sinon la première.
  useEffect(() => {
    focus(document.querySelector<HTMLElement>('.sq [data-current]') || document.querySelector<HTMLElement>('.sq [data-f], .surp [data-auto]'));
  }, [step]);
  // Le premier titre arrive : « Voir la fiche », sauf si on a déjà bougé.
  useEffect(() => {
    const open = document.querySelector<HTMLElement>('.surp [data-open]');
    if (pick && seen.current.length === 1 && current()?.hasAttribute('data-auto')) focus(open);
  }, [pick]);
  if (done)
    return (
      <Drawn pick={pick} failed={failed}>
        {pick && <Button data-open icon="info" label={t('action_open')} onOk={() => openItem(pick)} />}
        <Button auto icon="dice" label={t('sugg_another')} onOk={() => draw(answers)} />
        {pick && <Later item={pick} />}
        <Button icon="back" label={t('sugg_restart')} onOk={restart} />
      </Drawn>
    );
  const q = questions[step];
  const given = ([] as SuggestionOption[]).concat(answers[q.id] || []);
  const has = (o: SuggestionOption) => given.some((g) => g.value === o.value);
  const label = (o: SuggestionOption) => t(q.multiSelect ? `genre_${o.genres![0]}` : `sugg_${q.id}_${o.value}`);
  return (
    <div class="scroll sub sq" key={step}>
      <h1 class="tt">{t(`sugg_${q.id}`)}</h1>
      <div class="sqs">
        <div class="mt">{t('sugg_step', step + 1, questions.length) + (q.multiSelect ? ` · ${t('sugg_many')}` : '')}</div>
        <div class="sbar">
          <i style={{ width: `${((step + 1) / questions.length) * 100}%` }} />
        </div>
      </div>
      {q.multiSelect ? (
        <div class="chips">
          {q.options.map((o) => (
            <Chip key={o.value} label={label(o)} on={has(o)} onOk={() => setAnswers({ ...answers, [q.id]: has(o) ? given.filter((g) => g.value !== o.value) : given.concat(o) })} />
          ))}
        </div>
      ) : (
        <div class="grid">
          {q.options.map((o, n) => (
            <F key={o.value} class="card xt" current={has(o)} onOk={() => go({ ...answers, [q.id]: o })}>
              <div class="fw">
                <div class="im">
                  {EMOJIS[q.id] ? <span class="emo">{EMOJIS[q.id][n]}</span> : <Icon name={iconOf(o, q.id)} />}
                  <span>{label(o)}</span>
                </div>
                <Brackets />
              </div>
            </F>
          ))}
        </div>
      )}
      {q.multiSelect && given.length > 0 && (
        <div class="btns" data-row>
          <Button label={t('party_next')} onOk={() => go(answers)} />
        </div>
      )}
    </div>
  );
}
