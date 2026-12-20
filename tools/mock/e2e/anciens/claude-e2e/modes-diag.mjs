// Mode Sans perte de bout en bout, sur le serveur fictif : hôte sur réseau rapide,
// invités derrière des proxys lents. Personne ne doit sauter en avant (hors
// placement à l'arrivée et saut voulu), chaque attente et reprise doit être annoncée.
//   node lossless.mjs <adresse hôte> <adresse invité 1> [<adresse invité 2>]
import { chromium } from '/tmp/pw/node_modules/playwright-core/index.mjs';

const [BASE, ...GUEST_BASES] = process.argv.slice(2);
const t0 = Date.now();
const t = (at = Date.now()) => ((at - t0) / 1000).toFixed(1).padStart(6);
const log = (who, text) => console.log(`${t()}s [${who}] ${text}`);
let failures = 0;
const check = (ok, what) => { if (!ok) failures++; log(ok ? 'OK' : 'ÉCHEC', what); };

const browser = await chromium.launch({
  executablePath: `${process.env.HOME}/.cache/ms-playwright/chromium-1234/chrome-linux64/chrome`,
  args: ['--autoplay-policy=no-user-gesture-required'],
});

async function open(name) {
  const context = await browser.newContext({ locale: 'fr-FR', viewport: { width: 1280, height: 800 } });
  await context.addInitScript(() => {
    window.__wp = { jumps: [], banners: [], worker: [], stalls: [], sets: [] };
    // Qui écrit currentTime (saut de plus de 2 s) : pile d'appels courte.
    const desc = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'currentTime');
    const shortStack = () => (new Error().stack || '').split('\n').slice(3, 9)
      .map((l) => l.trim().replace(/^at /, '').replace(/https?:\/\/[^/]+\//, '').replace(/\?[^:)]*/, '')).join(' < ');
    for (const name of ['load', 'fastSeek']) {
      const orig = HTMLMediaElement.prototype[name];
      if (orig) HTMLMediaElement.prototype[name] = function (...a) { window.__wp.sets.push({ at: Date.now(), from: +desc.get.call(this).toFixed(2), to: name + '(' + a.join(',') + ')', stack: shortStack() }); return orig.apply(this, a); };
    }
    const srcDesc = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'src');
    Object.defineProperty(HTMLMediaElement.prototype, 'src', { configurable: true, get() { return srcDesc.get.call(this); }, set(v) { window.__wp.sets.push({ at: Date.now(), from: +desc.get.call(this).toFixed(2), to: 'src=' + String(v).slice(0, 40), stack: shortStack() }); srcDesc.set.call(this, v); } });
    const msDur = Object.getOwnPropertyDescriptor(MediaSource.prototype, 'duration');
    Object.defineProperty(MediaSource.prototype, 'duration', { configurable: true, get() { return msDur.get.call(this); }, set(v) { window.__wp.sets.push({ at: Date.now(), from: -1, to: 'ms.duration=' + v, stack: shortStack() }); msDur.set.call(this, v); } });
    document.addEventListener('emptied', (e) => window.__wp.sets.push({ at: Date.now(), from: -1, to: 'emptied', stack: '' }), true);
    Object.defineProperty(HTMLMediaElement.prototype, 'currentTime', {
      configurable: true,
      get() { return desc.get.call(this); },
      set(value) {
        const from = desc.get.call(this);
        if (Math.abs(value - from) > 2) {
          const stack = (new Error().stack || '').split('\n').slice(2, 9)
            .map((l) => l.trim().replace(/^at /, '').replace(/https?:\/\/[^/]+\//, '').replace(/\?[^:)]*/, '')).join(' < ');
          window.__wp.sets.push({ at: Date.now(), from: +from.toFixed(2), to: +Number(value).toFixed(2), stack });
        }
        desc.set.call(this, value);
      },
    });
    // Échanges avec le worker de synchro : ordres reçus, comptes à rebours, commandes.
    const NativeWorker = window.Worker;
    window.Worker = class extends NativeWorker {
      constructor(...args) {
        super(...args);
        this.addEventListener('message', (event) => {
          const m = event.data;
          if (m && ['hold', 'command', 'lossless-report', 'gap', 'drift-report'].includes(m.type)) window.__wp.worker.push({ at: Date.now(), out: m });
        });
      }
      postMessage(message, ...rest) {
        if (message && (message.type === 'schedule' || message.type === 'detach' || message.type === 'rejoin' || (message.type === 'master-state' && !message.local))) {
          window.__wp.worker.push({ at: Date.now(), in: message });
        }
        if (message && message.type === 'probe-result' && typeof message.result.clientReceivedAt === 'number') {
          // Même machine que le serveur : le vrai décalage d'horloge est nul, l'estimation en est l'erreur.
          const r = message.result;
          const rtt = r.clientReceivedAt - r.clientSentAt;
          window.__wp.worker.push({ at: Date.now(), probe: { rtt, offset: r.serverSentAt - (r.clientSentAt + rtt / 2) } });
        }
        return super.postMessage(message, ...rest);
      }
    };
    const attach = (video) => {
      if (video.__wpAttached) return;
      video.__wpAttached = true;
      let last = video.currentTime;
      video.addEventListener('timeupdate', () => { if (!video.seeking) last = video.currentTime; });
      video.addEventListener('seeking', () => {
        window.__wp.jumps.push({ from: +last.toFixed(2), to: +video.currentTime.toFixed(2), at: Date.now() });
      });
      video.addEventListener('seeked', () => { last = video.currentTime; });
      // Blocages de chargement en pleine lecture : ce que le spectateur voit comme un « bug ».
      let stallAt = null;
      video.addEventListener('waiting', () => { if (!video.seeking && stallAt === null) stallAt = Date.now(); });
      const endStall = () => { if (stallAt !== null) { window.__wp.stalls.push({ at: stallAt, ms: Date.now() - stallAt }); stallAt = null; } };
      video.addEventListener('playing', endStall);
      video.addEventListener('pause', endStall);
    };
    setInterval(() => {
      document.querySelectorAll('video').forEach(attach);
      const text = document.body?.innerText || '';
      const found = [/Reprise dans \d+ s/, /En attente de [^\n]+/, /Le salon attend que votre vidéo charge/, /Vous êtes à [^\n]+/]
        .map((re) => text.match(re)?.[0]).filter(Boolean).join(' | ');
      const banners = window.__wp.banners;
      if ((banners[banners.length - 1]?.text || '') !== found) banners.push({ text: found, at: Date.now() });
    }, 100);
  });
  const page = await context.newPage();
  page.on('console', (message) => {
    const text = message.text();
    if (/Error|error/.test(text) && /WatchPartyRoom|worker/i.test(text)) log(name, text.slice(0, 160));
    else if (process.env.CONSOLE_RE && new RegExp(process.env.CONSOLE_RE).test(text)) log(name, text.slice(0, 220));
  });
  return { name, page };
}

const host = await open('Hôte');
const guests = await Promise.all(GUEST_BASES.map((_, i) => open(['Paul', 'Marie'][i])));
const everyone = [host, ...guests];
const pos = ({ page }) => page.evaluate(() => {
  const v = document.querySelector('video');
  if (!v) return null;
  let ahead = 0;
  for (let i = 0; i < v.buffered.length; i++) if (v.buffered.start(i) <= v.currentTime + 0.1 && v.buffered.end(i) > v.currentTime) ahead = v.buffered.end(i) - v.currentTime;
  return { t: +v.currentTime.toFixed(2), paused: v.paused, rs: v.readyState, ahead: +ahead.toFixed(1) };
});
const samples = [];
const sample = async (label) => {
  const all = await Promise.all(everyone.map(pos));
  samples.push({ at: Date.now(), all });
  log('mesure', `${label} — ${everyone.map((p, i) => `${p.name} ${all[i]?.t}${all[i]?.paused ? ' (pause)' : ''}${process.env.DIAG ? ` [rs${all[i]?.rs} +${all[i]?.ahead}s]` : ''}`).join(' · ')}`);
  return all;
};

await host.page.goto(`${BASE}/watch/movie/${process.env.MOVIE || 1001}`);
await host.page.waitForSelector('video', { timeout: 30000 });
for (const [x, y] of [[600, 380], [640, 420]]) await host.page.mouse.move(x, y);
await host.page.locator('button[aria-label="Watch Party"]').first().click({ timeout: 15000 });
await host.page.fill('input[placeholder="Comment voulez-vous être appelé ?"]', 'Hôte');
await host.page.click('button[type="submit"]');
await host.page.waitForURL('**/watchparty/room/**');
const code = (await host.page.locator('span.font-mono').first().textContent()).trim();
// Le lecteur de l'hôte a pu démarrer seul : on attend que le salon soit en place, puis pause et retour à 0.
await host.page.waitForTimeout(3000);
if (!process.env.START_PLAYING) {
  await host.page.evaluate(() => { const v = document.querySelector('video'); v.pause(); });
  await host.page.waitForTimeout(1500);
  await host.page.evaluate(() => { document.querySelector('video').currentTime = 0; });
} else {
  await host.page.evaluate(() => document.querySelector('video').play().catch(() => {}));
}

const MODE = process.env.MODE || 'lossless';
if (MODE === 'lossless') {
  await host.page.click('button[title="Paramètres"]');
  await host.page.getByText('Synchro', { exact: true }).first().click({ timeout: 5000 });
  await host.page.keyboard.press('Escape');
}
log('test', `=== mode ${MODE === 'lossless' ? '« Synchro »' : '« Fluide » (par défaut)'}`);

for (const [i, guest] of guests.entries()) {
  await guest.page.goto(`${GUEST_BASES[i]}/watchparty/join/${code}`);
  await guest.page.fill('input[placeholder="Entrez votre pseudo"]', guest.name);
  await guest.page.click('button[type="submit"]');
  await guest.page.waitForURL('**/watchparty/room/**', { timeout: 60000 });
  await guest.page.waitForSelector('video', { timeout: 60000 });
}
await host.page.waitForTimeout(5000);
await sample('salon prêt, en pause');
const placedAt = Date.now();

const watch = async (seconds, label) => {
  for (let i = 1; i <= seconds; i++) {
    await host.page.waitForTimeout(1000);
    if (i % 3 === 0 || i === seconds) await sample(`${label} +${i} s`);
  }
};

log('test', '=== l\'hôte lance la lecture');
await host.page.evaluate(() => document.querySelector('video').play().catch(() => {}));
await watch(25, 'lecture');

const SEEK = 50;
log('test', `=== l'hôte saute à ${SEEK} s en pleine lecture (saut voulu)`);
const seekAt = Date.now();
await host.page.evaluate((x) => { document.querySelector('video').currentTime = x; }, SEEK);
await watch(25, 'après le saut');

log('test', '=== l\'hôte met en pause, puis relance');
await host.page.evaluate(() => document.querySelector('video').pause());
await host.page.waitForTimeout(3000);
const stops = await sample('en pause');
await host.page.evaluate(() => document.querySelector('video').play().catch(() => {}));
await watch(10, 'reprise');
// Le salon peut encore attendre quelqu'un (réseau trop lent) : on laisse la
// reprise annoncée se faire, puis on mesure l'écart, tout le monde en lecture.
const roomBanner = () => host.page.evaluate(() => window.__wp.banners.at(-1)?.text || '');
let final = await sample('fin');
for (let i = 0; i < 30 && (final.some((p) => !p || p.paused) || await roomBanner()); i++) {
  if (i === 0) log('test', `=== le salon attend encore (${await roomBanner() || 'lecteurs arrêtés'}) : on laisse la reprise se faire`);
  await host.page.waitForTimeout(1000);
  final = await sample('fin, attente');
}
await host.page.waitForTimeout(2000);
final = await sample('fin');

// ——— Vérifications ———
const data = await Promise.all(everyone.map(({ page }) => page.evaluate(() => window.__wp)));
const chat = await host.page.evaluate(() => (document.body.innerText.match(/^.*(Synchro|Fluide|Pause automatique|Reprise|attend|n'attend plus|relance|a mis en pause|a sauté|vient de).*$/gm) || []));
console.log('\n--- annonces du chat (vues par l\'hôte) ---\n' + chat.join('\n'));
everyone.forEach((p, i) => {
  const banners = data[i].banners.filter((b) => b.text).map((b) => `${t(b.at)}s ${b.text}`);
  console.log(`\n--- bandeaux chez ${p.name} ---\n${banners.join('\n') || '(aucun)'}`);
  const forward = data[i].jumps.filter((j) => j.at > placedAt && j.to - j.from > 1 && Math.abs(j.to - SEEK) > 0.6);
  console.log(`--- sauts chez ${p.name} (après placement) ---\n${data[i].jumps.filter((j) => j.at > placedAt).map((j) => `${t(j.at)}s ${j.from} → ${j.to}`).join('\n') || '(aucun)'}`);
  check(forward.length === 0, `${p.name} : aucun saut en avant hors saut voulu (${forward.length})`);
  if (process.env.TRACE_SETS) console.log(`--- écritures de currentTime chez ${p.name} ---\n${data[i].sets.filter((x) => x.at > placedAt).map((x) => `${t(x.at)}s ${x.from} → ${x.to} : ${x.stack}`).join('\n') || '(aucune)'}`);
});
if (MODE === 'lossless') check(chat.some((line) => line.includes('« Synchro »')), 'activation annoncée dans le chat');
if (MODE === 'pro') check(!chat.some((line) => line.includes('Pause automatique')), 'Fluide : le salon n\'attend jamais personne');
const autoPauses = chat.filter((line) => line.includes('Pause automatique')).length;
const resumes = chat.filter((line) => line.includes('Reprise')).length;
log('mesure', `${autoPauses} pause(s) automatique(s), ${resumes} reprise(s) annoncée(s)`);
check(autoPauses === 0 || resumes >= 1, 'chaque attente est suivie d\'une reprise annoncée');
const playing = final.filter((p) => p && !p.paused);
const spread = Math.max(...final.map((p) => p.t)) - Math.min(...final.map((p) => p.t));
// Réseau sous le débit de la vidéo : un retard de moins d'1 s (seuil d'attente) est normal.
const SPREAD_MAX = Number(process.env.SPREAD_MAX || 0.5);
if (MODE === 'lossless') check(playing.length === everyone.length && spread < SPREAD_MAX, `tout le monde joue ensemble à la fin (écart ${spread.toFixed(2)} s, max ${SPREAD_MAX} s)`);
else log('mesure', `fin : ${playing.length}/${everyone.length} en lecture, écart ${spread.toFixed(2)} s`);
log('mesure', `positions d'arrêt avant la dernière reprise : ${stops.map((p) => p.t).join(' / ')}`);

// ——— Bilan comparable entre les modes ———
const measured = samples.filter((x) => x.at > placedAt + 3000 && x.all.every((p) => p && !p.paused));
const spreads = measured.map((x) => Math.max(...x.all.map((p) => p.t)) - Math.min(...x.all.map((p) => p.t)));
const allSamples = samples.filter((x) => x.at > placedAt + 3000);
console.log(`\n=== BILAN (${MODE}) ===`);
console.log(`mesures où tout le monde joue : ${measured.length}/${allSamples.length} ; écart moyen ${(spreads.reduce((a, b) => a + b, 0) / Math.max(1, spreads.length)).toFixed(2)} s, max ${Math.max(0, ...spreads).toFixed(2)} s`);
everyone.forEach((p, i) => {
  const d = data[i];
  const jumps = d.jumps.filter((j) => j.at > placedAt && Math.abs(j.to - j.from) > 0.3 && Math.abs(j.to - SEEK) > 0.6);
  const fwd = jumps.filter((j) => j.to > j.from);
  const back = jumps.filter((j) => j.to < j.from);
  const cmds = d.worker.filter((e) => e.out?.type === 'command' && e.at > placedAt);
  const rates = cmds.filter((e) => e.out.action === 'setPlaybackRate').map((e) => e.out.value);
  const stalls = d.stalls.filter((x) => x.at > placedAt && x.ms > 150);
  console.log(`${p.name.padEnd(6)} sauts en avant ${fwd.length} (${fwd.reduce((a, j) => a + j.to - j.from, 0).toFixed(1)} s sautées) · en arrière ${back.length} · changements de vitesse ${rates.length}${rates.length ? ` (${Math.min(...rates).toFixed(3)}–${Math.max(...rates).toFixed(3)})` : ''} · pauses imposées ${cmds.filter((e) => e.out.action === 'pause').length} · bandeaux « Rejoindre » ${d.worker.filter((e) => e.out?.type === 'gap' && e.out.seconds !== null && e.at > placedAt).length} · blocages de chargement ${stalls.length} (${(stalls.reduce((a, x) => a + x.ms, 0) / 1000).toFixed(1)} s)`);
});

const fmt = (e) => {
  if (e.probe) return `PROBE rtt=${e.probe.rtt} ms, erreur d'horloge estimée ${e.probe.offset.toFixed(0)} ms`;
  const m = e.in || e.out;
  if (m.type === 'hold') return `HOLD until=${m.until === null ? 'null' : ((m.until - e.at) / 1000).toFixed(2) + ' s'}`;
  if (m.type === 'command') return `CMD ${m.action}${m.value !== undefined ? ' ' + m.value : ''}`;
  if (m.type === 'detach' || m.type === 'rejoin') return m.type.toUpperCase();
  if (m.type === 'gap') return `GAP ${m.seconds} detached=${m.detached}`;
  if (m.type === 'drift-report') return `DRIFT ${m.seconds}`;
  if (m.type === 'lossless-report') return `REPORT waiting=${m.waiting} pos=${m.position?.toFixed?.(2)} ready=${m.ready}`;
  if (m.type === 'schedule') return `SCHED ${m.event.action} pos=${m.event.position.toFixed(2)} at+${m.event.scheduledAt - m.event.serverNow} (reçu ${e.at - m.event.serverNow} ms après serverNow, horloges locales)`;
  if (m.type === 'master-state') return `STATE playing=${m.state.isPlaying} pos=${m.state.position.toFixed(2)}`;
  return JSON.stringify(m);
};
if (process.env.TRACE) everyone.forEach((p, i) => {
  console.log(`\n--- worker chez ${p.name} ---`);
  data[i].worker.filter((e) => e.probe || e.at > placedAt).forEach((e) => console.log(`${t(e.at)}s ${e.in ? '→' : '←'} ${fmt(e)}`));
});
await browser.close();
console.log(failures ? `\n${failures} ÉCHEC(S)` : '\nTOUT EST OK');
process.exit(failures ? 1 : 0);
