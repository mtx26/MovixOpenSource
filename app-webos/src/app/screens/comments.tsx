import { useEffect, useState } from 'preact/hooks';
import { timeAgo } from '../../../../src/utils/timeAgo';
import { MediaType } from '../../shared/types';
import { Comment, comments, commentsOn, replies } from '../lib/comments';
import { KEY, onKeys } from '../lib/focus';
import { t, tmdbLang } from '../lib/i18n';
import { useStore } from '../lib/store';
import { Brackets, F, Icon, Spinner, Strip, useLoad } from '../ui/parts';
import { Face } from '../ui/avatar';

const when = (at: number) => {
  const { unit, count } = timeAgo(at);
  return unit === 'date' ? new Date(at).toLocaleDateString(tmdbLang(), { day: 'numeric', month: 'short', year: 'numeric' }) : t(`ago_${unit}`, count);
};
const repliesText = (n: number) => (n === 1 ? t('comments_reply_one') : t('comments_replies', n));

const Author = ({ c }: { c: Comment }) => (
  <div class="by1">
    <Face id={c.author} name={c.author} avatar={c.avatar} />
    <b class="cut">{c.author}</b>
    {(c.admin || c.vip) && <span class="badge">{t(c.admin ? 'comments_admin' : 'comments_vip')}</span>}
    <span>{when(c.at)}</span>
  </div>
);
const Counts = ({ c }: { c: Comment }) => (
  <div class="by1">
    {c.likes > 0 && (
      <span class="line">
        <Icon name="heart" />
        {c.likes}
      </span>
    )}
    {c.replies > 0 && <span>{repliesText(c.replies)}</span>}
  </div>
);
const Hidden = () => (
  <div class="spo">
    <Icon name="eyeoff" />
    <span>
      {t('comments_spoiler')}
      <br />
      {t('comments_reveal')}
    </span>
  </div>
);
/** Un long texte passe en petit : il tient en entier dans la boîte. */
const Words = ({ text }: { text: string }) => <p class={text.length > 600 ? 'body long' : 'body'}>{text}</p>;

/** Le commentaire en entier et ses réponses ; Retour ferme. */
function Thread({ c, onClose }: { c: Comment; onClose: () => void }) {
  const [shown, setShown] = useState<number[]>([]);
  const l = useLoad(async () => (c.replies ? replies(c.id) : []), [c.id]);
  useEffect(() => onKeys((code) => code === KEY.back && (onClose(), true)), []);
  return (
    <div class="veil menu" data-layer>
      <div class="ask cmt" data-sy>
        <F class="opt">
          <Author c={c} />
          <Words text={c.text} />
          <Counts c={c} />
        </F>
        {c.replies > 0 && !l.value && !l.error && <Spinner />}
        {l.error && <p class="body">{t('comments_error')}</p>}
        {l.value && l.value.length > 0 && <div class="kick">{repliesText(c.replies)}</div>}
        {(l.value || []).map((r) => (
          <F key={r.id} class="opt" onOk={() => setShown(shown.concat(r.id))}>
            <Author c={r} />
            {r.spoiler && shown.indexOf(r.id) < 0 ? <Hidden /> : <Words text={r.text} />}
            <Counts c={r} />
          </F>
        ))}
      </div>
    </div>
  );
}

/** Dernière rangée de la fiche ; rien si personne n'a écrit. Ouvrir un spoiler le montre. */
export function Comments({ type, id }: { type: MediaType; id: number }) {
  useStore();
  const on = commentsOn();
  const l = useLoad(async () => (on ? comments(type, id) : null), [type, id, on]);
  const [open, setOpen] = useState<Comment | null>(null);
  if (!l.value || !l.value.all.length) return null;
  return (
    <>
      <Strip title={t('comments_title')} note={String(l.value.total)} kind="extra" pad={168}>
        {l.value.all.map((c) => (
          <F key={c.id} class="card com" onOk={() => setOpen(c)}>
            <div class="fw">
              <div class="im">
                <Author c={c} />
                {c.spoiler ? <Hidden /> : <p class="body clamp three">{c.text}</p>}
                <Counts c={c} />
              </div>
              <Brackets />
            </div>
          </F>
        ))}
      </Strip>
      {open && <Thread c={open} onClose={() => setOpen(null)} />}
    </>
  );
}
