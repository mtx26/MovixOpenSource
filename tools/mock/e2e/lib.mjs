// Outils des scénarios de bout en bout (run.mjs) : navigateur, participants,
// salon, mesures et traceur posé dans chaque page. Rien de lourd au chargement :
// --list et le test unitaire tournent sans Playwright.
import { spawn } from 'node:child_process';
import { existsSync, readdirSync } from 'node:fs';
import { createRequire } from 'node:module';
import { createServer } from 'node:net';
import path from 'node:path';
import { createInterface } from 'node:readline';
import { fileURLToPath, pathToFileURL } from 'node:url';

const require = createRequire(import.meta.url);
const here = path.dirname(fileURLToPath(import.meta.url));
export const REPO = path.resolve(here, '../../..');

export const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, Math.max(0, ms)));
// Nombre à la française, pour les descriptions et les contrôles : 0,5.
export const fr = (n) => String(n).replace('.', ',');

// ——— Navigateur ———

// Playwright n'est pas une dépendance du dépôt : `playwright-core` suffit avec un
// Chrome ou Edge installé, `playwright` avec le sien. NODE_PATH est pris en compte.
export function loadPlaywright() {
  for (const name of ['playwright', 'playwright-core']) {
    try {
      return require(name);
    } catch {
      // Paquet suivant.
    }
  }
  return null;
}

const BROWSERS = [
  'C:/Program Files/Google/Chrome/Application/chrome.exe',
  'C:/Program Files (x86)/Google/Chrome/Application/chrome.exe',
  'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',
  'C:/Program Files/Microsoft/Edge/Application/msedge.exe',
  '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
  '/usr/bin/google-chrome',
  '/usr/bin/chromium',
  '/usr/bin/microsoft-edge',
];
// undefined : Playwright prend son propre navigateur (paquet `playwright`).
export const findBrowser = () => [process.env.BROWSER, ...BROWSERS].find((candidate) => candidate && existsSync(candidate));

export function launchBrowser() {
  return loadPlaywright().chromium.launch({
    executablePath: findBrowser(),
    // La vidéo de test démarre seule, comme sur un iPhone (vidéo muette).
    args: ['--autoplay-policy=no-user-gesture-required'],
    // Le lanceur gère Ctrl-C : il ferme le navigateur, puis arrête Vite proprement.
    handleSIGINT: false,
    handleSIGTERM: false,
    handleSIGHUP: false,
  });
}

export const DEVICES = {
  desktop: { viewport: { width: 1280, height: 800 } },
  iphone: { viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true },
};
// Film 1001 en MP4, film 1002 en HLS (mainApi.mjs).
export const MOVIES = { mp4: 1001, hls: 1002 };
export const bothFormats = (make) => Object.entries(MOVIES).map(([format, movie]) => make(format, movie));

// ——— Participant (ctx.participant dans les scénarios) ———

export async function openParticipant(ctx, browser, name, { net = 'fast', device = 'desktop', init } = {}) {
  const context = await browser.newContext({ locale: 'fr-FR', ...DEVICES[device] });
  // Le traceur d'abord : `init` peut envelopper à son tour ce qu'il enveloppe (Worker).
  await context.addInitScript(TRACKER, { trace: Boolean(ctx.options.trace) });
  if (init) await context.addInitScript(init);
  const page = await context.newPage();
  page.on('pageerror', (error) => ctx.check(false, `${name} : exception JS : ${error.message.split('\n')[0]}`));
  page.on('console', (message) => {
    const text = message.text();
    if ((/error/i.test(text) && /WatchPartyRoom|worker/i.test(text)) || ctx.options.console?.test(text)) ctx.log(name, text.slice(0, 220));
  });
  const mobile = device === 'iphone';
  const press = (locator) => (mobile ? locator.tap({ timeout: 15_000 }) : locator.click({ timeout: 15_000 }));
  // Au doigt, un toucher sur la vidéo affiche les contrôles ; à la souris, un survol.
  async function showControls() {
    const video = page.locator('video').first();
    await video.waitFor({ timeout: 60_000 });
    if (mobile) await video.tap({ force: true });
    else for (const [x, y] of [[600, 380], [640, 420]]) await page.mouse.move(x, y);
  }
  return {
    name,
    base: ctx.urls[net],
    page,
    mobile,
    log: (text) => ctx.log(name, text),
    play: () => page.evaluate(() => document.querySelector('video').play().catch(() => {})),
    pause: () => page.evaluate(() => document.querySelector('video').pause()),
    seek: (seconds) => page.evaluate((to) => { document.querySelector('video').currentTime = to; }, seconds),
    position: () => page.evaluate(() => {
      const video = document.querySelector('video');
      return video && { t: +video.currentTime.toFixed(2), paused: video.paused };
    }),
    // Vidéo prête à afficher une image (HAVE_CURRENT_DATA).
    ready: (timeout = 60_000) => page.waitForFunction(() => (document.querySelector('video')?.readyState ?? 0) >= 2, null, { timeout }),
    text: () => page.evaluate(() => document.body.innerText),
    press,
    showControls,
    // Contrôle du lecteur : à la souris, les contrôles se cachent vite sur une
    // machine chargée ; on les remontre jusqu'à voir le bouton.
    async pressControl(locator) {
      if (mobile) await showControls();
      else await until(async () => { await showControls(); return locator.isVisible(); }, { timeout: 30_000, every: 500 }).catch(() => {});
      await press(locator);
    },
  };
}

// ——— Salon ———

export async function createRoom(host, { path: start, movie = MOVIES.mp4, mode = 'fluide', control = 'host', paused = true, toStart = false } = {}) {
  const { page } = host;
  await page.goto(`${host.base}${start ?? `/watch/movie/${movie}`}`, { timeout: 60_000 });
  const direct = page.locator('button[aria-label="WatchParty"], button[aria-label="Watch Party"]').first();
  if (!host.mobile) await host.pressControl(direct);
  else {
    // Au toucher, le lecteur doit être en place pour répondre.
    await host.ready();
    await host.showControls();
    if (await direct.isVisible()) await host.press(direct);
    else {
      // Au format téléphone, le bouton est dans le menu « … » du lecteur.
      await host.press(page.locator('button[aria-label="Plus d\'options"]').first());
      await host.press(page.getByText(/^Watch ?Party$/).first());
    }
  }
  await page.fill('input[placeholder="Le nom que verront les autres"], input[placeholder="Comment voulez-vous être appelé ?"]', host.name);
  await page.click('button[type="submit"]');
  await page.waitForURL('**/watchparty/room/**', { timeout: 60_000 });
  const url = page.url();
  const code = (await page.locator('span.font-mono').first().textContent()).trim();
  if (paused) {
    // Le lecteur a pu démarrer seul : on le laisse se mettre en place, puis on l'arrête.
    await host.ready();
    await sleep(2000);
    await host.pause();
    await sleep(1500);
    if (toStart) {
      await host.seek(0);
      await sleep(1000);
    }
  }
  if (mode !== 'fluide') await setMode(host, mode);
  if (control !== 'host') await setControl(host, control);
  host.log(`salon ${code} (${mode}, ${control === 'host' ? 'hôte seul' : 'démocratie'}${paused ? ', en pause' : ''})`);
  return { code, url };
}

export async function joinRoom(guest, code) {
  const { page } = guest;
  await page.goto(`${guest.base}/watchparty/join/${code}`, { timeout: 60_000 });
  await page.fill('input[placeholder="Ton nom"], input[placeholder="Entrez votre pseudo"]', guest.name);
  await page.click('button[type="submit"]');
  await page.waitForURL('**/watchparty/room/**', { timeout: 60_000 });
  await page.waitForSelector('video', { timeout: 60_000 });
}

// Le temps qu'un arrivant cale son horloge sur celle du serveur.
export const CLOCK_SETTLE_MS = 4000;

// Salon ouvert par `host` (options de createRoom), `guest` arrivé, vidéo prête et
// horloge calée. Les participants viennent du scénario, avec leurs options.
export async function hostAndGuest(host, guest, options) {
  const room = await createRoom(host, options);
  await joinRoom(guest, room.code);
  await guest.ready();
  await sleep(CLOCK_SETTLE_MS);
  return room;
}

const settingsPanel = (page) => page.locator('div.fixed.inset-0')
  .filter({ has: page.getByRole('heading', { name: 'Paramètres' }) }).first();

export async function openSettings(host) {
  const panel = settingsPanel(host.page);
  if (!(await panel.isVisible())) await host.press(host.page.locator('button[title="Paramètres"]').first());
  await panel.waitFor({ timeout: 10_000 });
  return panel;
}

export async function closeSettings(host) {
  const panel = settingsPanel(host.page);
  // Le panneau ne se ferme pas à Échap : clic sur le fond, hors de la fenêtre.
  if (await panel.isVisible()) await panel.click({ position: { x: 5, y: 5 } });
  await panel.waitFor({ state: 'hidden', timeout: 10_000 });
}

// Ces boutons sont sans effet quand le choix est déjà fait.
async function choose(host, label) {
  const panel = await openSettings(host);
  await host.press(panel.getByText(label, { exact: true }).first());
  await closeSettings(host);
}
export const MODE_LABELS = { fluide: 'Fluide', synchro: 'Synchro' };
const CONTROL_LABELS = { host: 'Mode Hôte uniquement', democratic: '🎮 Mode démocratique' };
export const setMode = (host, mode) => choose(host, MODE_LABELS[mode]);
export const setControl = (host, control) => choose(host, CONTROL_LABELS[control]);

// Lignes de la page qui correspondent (chat, annonces) ; `re` sans drapeau g.
export const chat = async (p, re) => (await p.text()).split('\n').filter((line) => re.test(line));

// ——— Mesures ———

// Positions ramenées à un même instant : chaque page date sa mesure, et une vidéo
// qui avance est projetée à la plus tardive. L'écart ne dépend donc plus de la
// lenteur de chaque evaluate sur une machine chargée.
export async function positions(people) {
  const raw = await Promise.all(people.map((p) => p.page.evaluate(() => {
    const video = document.querySelector('video');
    if (!video) return null;
    let ahead = 0;
    for (let i = 0; i < video.buffered.length; i++) {
      if (video.buffered.start(i) <= video.currentTime + 0.1 && video.buffered.end(i) > video.currentTime) ahead = video.buffered.end(i) - video.currentTime;
    }
    return { t: video.currentTime, paused: video.paused, rate: video.playbackRate, rs: video.readyState, ahead: +ahead.toFixed(1), at: Date.now() };
  }).catch(() => null)));
  const latest = Math.max(...raw.filter(Boolean).map((x) => x.at));
  // Sans données d'avance (readyState < 3), la vidéo est figée : rien à projeter.
  return raw.map((x) => x && {
    t: +(x.t + (!x.paused && x.rs >= 3 ? ((latest - x.at) / 1000) * x.rate : 0)).toFixed(2),
    paused: x.paused,
    rs: x.rs,
    ahead: x.ahead,
  });
}

export const spread = (all) => {
  const times = all.filter(Boolean).map((x) => x.t);
  return Math.max(...times) - Math.min(...times);
};

// Positions dès que `ok` les accepte, sinon les dernières : le contrôle qui suit les affiche.
export async function settled(people, ok, timeout = 15_000) {
  let all = [];
  await until(async () => ok(all = await positions(people)), { timeout }).catch(() => {});
  return all;
}

export function sampler(ctx, people) {
  const samples = [];
  const describe = (p, x) => (x
    ? `${p.name} ${x.t}${x.paused ? ' (pause)' : ''}${ctx.options.diag ? ` [rs${x.rs} +${x.ahead}s]` : ''}`
    : `${p.name} —`);
  async function sample(label) {
    const all = await positions(people);
    samples.push({ at: Date.now(), all });
    ctx.log('mesure', `${label} — ${people.map((p, i) => describe(p, all[i])).join(' · ')}`);
    return all;
  }
  // Une mesure toutes les `every` secondes, calées sur l'horloge : la fenêtre dure
  // `seconds` même si chaque mesure est lente.
  async function watch(seconds, label, every = 3) {
    const start = Date.now();
    for (let i = 1; i <= seconds; i++) {
      await sleep(start + i * 1000 - Date.now());
      if (i % every === 0 || i === seconds) await sample(`${label} +${i} s`);
    }
  }
  return { sample, watch, samples };
}

export async function until(fn, { timeout = 15_000, every = 250, what = 'condition' } = {}) {
  const end = Date.now() + timeout;
  for (;;) {
    const value = await fn();
    if (value) return value;
    if (Date.now() >= end) throw new Error(`${what} : délai dépassé`);
    await sleep(every);
  }
}

// ——— Traceur posé dans chaque page ———

// Fonction sérialisée par Playwright : tout doit y être défini.
export function TRACKER({ trace }) {
  const wp = { jumps: [], banners: [], worker: [], stalls: [], sets: [] };
  window.__wp = wp;

  if (trace) {
    // Qui déplace la lecture : écritures de currentTime de plus de 2 s, src, load,
    // fastSeek et durée du MediaSource, chacune avec une pile d'appels courte.
    const stack = () => (new Error().stack || '').split('\n').slice(3, 9)
      .map((line) => line.trim().replace(/^at /, '').replace(/https?:\/\/[^/]+\//, '').replace(/\?[^:)]*/, '')).join(' < ');
    const time = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'currentTime');
    const from = (video) => +time.get.call(video).toFixed(2);
    const wrapSetter = (proto, prop, describe) => {
      const desc = Object.getOwnPropertyDescriptor(proto, prop);
      Object.defineProperty(proto, prop, {
        configurable: true,
        get() { return desc.get.call(this); },
        set(value) {
          const note = describe(this, value);
          if (note) wp.sets.push({ at: Date.now(), ...note, stack: stack() });
          desc.set.call(this, value);
        },
      });
    };
    wrapSetter(HTMLMediaElement.prototype, 'currentTime', (video, value) => Math.abs(value - time.get.call(video)) > 2
      && { from: from(video), to: +Number(value).toFixed(2) });
    wrapSetter(HTMLMediaElement.prototype, 'src', (video, value) => ({ from: from(video), to: `src=${String(value).slice(0, 40)}` }));
    if (window.MediaSource) wrapSetter(MediaSource.prototype, 'duration', (_, value) => ({ from: -1, to: `ms.duration=${value}` }));
    for (const name of ['load', 'fastSeek']) {
      const original = HTMLMediaElement.prototype[name];
      if (original) {
        HTMLMediaElement.prototype[name] = function (...args) {
          wp.sets.push({ at: Date.now(), from: from(this), to: `${name}(${args.join(',')})`, stack: stack() });
          return original.apply(this, args);
        };
      }
    }
    document.addEventListener('emptied', () => wp.sets.push({ at: Date.now(), from: -1, to: 'emptied', stack: '' }), true);
  }

  // Échanges avec le worker de synchro : ordres reçus, comptes à rebours, commandes.
  const IN = ['schedule', 'detach', 'rejoin'];
  const OUT = ['hold', 'command', 'gap', 'drift-report', 'lossless-report'];
  const NativeWorker = window.Worker;
  window.Worker = class extends NativeWorker {
    constructor(...args) {
      super(...args);
      this.addEventListener('message', ({ data }) => {
        if (OUT.includes(data?.type)) wp.worker.push({ at: Date.now(), out: data });
      });
    }

    postMessage(message, ...rest) {
      if (IN.includes(message?.type) || (message?.type === 'master-state' && !message.local)) wp.worker.push({ at: Date.now(), in: message });
      const probe = message?.type === 'probe-result' && message.result;
      if (probe && typeof probe.clientReceivedAt === 'number') {
        // Même machine que le serveur : le vrai décalage d'horloge est nul, l'estimation en est l'erreur.
        const rtt = probe.clientReceivedAt - probe.clientSentAt;
        wp.worker.push({ at: Date.now(), probe: { rtt, offset: probe.serverSentAt - (probe.clientSentAt + rtt / 2) } });
      }
      return super.postMessage(message, ...rest);
    }
  };

  const attach = (video) => {
    if (video.__wpAttached) return;
    video.__wpAttached = true;
    let last = video.currentTime;
    video.addEventListener('timeupdate', () => { if (!video.seeking) last = video.currentTime; });
    video.addEventListener('seeking', () => wp.jumps.push({ from: +last.toFixed(2), to: +video.currentTime.toFixed(2), at: Date.now() }));
    video.addEventListener('seeked', () => { last = video.currentTime; });
    // Blocages de chargement en pleine lecture : ce que le spectateur voit comme un « bug ».
    let stallAt = null;
    video.addEventListener('waiting', () => { if (!video.seeking && stallAt === null) stallAt = Date.now(); });
    const endStall = () => {
      if (stallAt === null) return;
      wp.stalls.push({ at: stallAt, ms: Date.now() - stallAt });
      stallAt = null;
    };
    video.addEventListener('playing', endStall);
    video.addEventListener('pause', endStall);
  };
  const BANNERS = [/Reprise dans \d+ s/, /En attente de [^\n]+/, /Le salon attend que votre vidéo charge/, /Vous êtes à [^\n]+/];
  setInterval(() => {
    document.querySelectorAll('video').forEach(attach);
    const text = document.body?.innerText || '';
    const found = BANNERS.map((re) => text.match(re)?.[0]).filter(Boolean).join(' | ');
    if ((wp.banners.at(-1)?.text || '') !== found) wp.banners.push({ text: found, at: Date.now() });
  }, 100);
}

export const tracker = (p) => p.page.evaluate(() => window.__wp);

// Sauts, vitesses et pauses imposées depuis `since`. Un saut à moins de
// `tolerance` d'un saut voulu (`seeks`) n'est pas compté.
export function analyse(data, { since = 0, seeks = [], tolerance = 0.6 } = {}) {
  const wanted = (jump) => seeks.some((seek) => Math.abs(jump.to - seek) <= tolerance);
  const jumps = data.jumps.filter((jump) => jump.at > since && !wanted(jump));
  const commands = data.worker.filter((entry) => entry.at > since && entry.out?.type === 'command');
  return {
    forward: jumps.filter((jump) => jump.to - jump.from > 1),
    back: jumps.filter((jump) => jump.from - jump.to > 0.3),
    rates: commands.filter((entry) => entry.out.action === 'setPlaybackRate').map((entry) => entry.out.value),
    imposedPauses: commands.filter((entry) => entry.out.action === 'pause').length,
    gaps: data.worker.filter((entry) => entry.at > since && entry.out?.type === 'gap' && entry.out.seconds !== null).length,
    stalls: data.stalls.filter((stall) => stall.at > since && stall.ms > 150),
  };
}

export function formatWorker(entry) {
  if (entry.probe) return `PROBE rtt=${entry.probe.rtt} ms, erreur d'horloge estimée ${entry.probe.offset.toFixed(0)} ms`;
  const m = entry.in || entry.out;
  if (m.type === 'hold') return `HOLD until=${m.until === null ? 'null' : `${((m.until - entry.at) / 1000).toFixed(2)} s`}`;
  if (m.type === 'command') return `CMD ${m.action}${m.value !== undefined ? ` ${m.value}` : ''}`;
  if (m.type === 'detach' || m.type === 'rejoin') return m.type.toUpperCase();
  if (m.type === 'gap') return `GAP ${m.seconds} detached=${m.detached}`;
  if (m.type === 'drift-report') return `DRIFT ${m.seconds}`;
  if (m.type === 'lossless-report') return `REPORT waiting=${m.waiting} pos=${m.position?.toFixed?.(2)} ready=${m.ready}`;
  if (m.type === 'schedule') return `SCHED ${m.event.action} pos=${m.event.position.toFixed(2)} at+${m.event.scheduledAt - m.event.serverNow} (reçu ${entry.at - m.event.serverNow} ms après serverNow, horloges locales)`;
  if (m.type === 'master-state') return `STATE playing=${m.state.isPlaying} pos=${m.state.position.toFixed(2)}`;
  return JSON.stringify(m);
}

// Trames Socket.IO reçues par la page, au fil de l'eau. À appeler avant l'ouverture du salon.
export function socketFrames(p, re) {
  const frames = [];
  p.page.on('websocket', (ws) => ws.on('framereceived', ({ payload }) => {
    const text = String(payload);
    if (re.test(text)) frames.push({ at: Date.now(), text: text.slice(0, 200) });
  }));
  return frames;
}

// ——— Divers ———

// Script Node du dépôt, sortie dans le journal du scénario ; arrêté avec le scénario.
export function runNode(ctx, file, args = [], env = {}) {
  const name = path.basename(file);
  // Groupe de processus à part, arrêté en entier : le navigateur que le script a
  // lancé part avec lui, même si le script ne gère pas SIGTERM.
  const group = process.platform !== 'win32';
  return new Promise((resolve) => {
    const child = spawn(process.execPath, [path.resolve(REPO, file), ...args], {
      cwd: REPO,
      env: { ...process.env, BROWSER: findBrowser() ?? loadPlaywright()?.chromium.executablePath() ?? '', ...env },
      stdio: ['ignore', 'pipe', 'pipe'],
      detached: group,
    });
    const stop = () => {
      try {
        if (group) process.kill(-child.pid, 'SIGTERM');
        else child.kill();
      } catch {
        // Déjà arrêté.
      }
    };
    ctx.signal.addEventListener('abort', stop, { once: true });
    for (const stream of [child.stdout, child.stderr]) createInterface({ input: stream }).on('line', (line) => ctx.log(name, line));
    child.on('error', () => {});
    child.on('close', (code) => {
      ctx.signal.removeEventListener('abort', stop);
      ctx.check(code === 0, `${name} (code ${code})`);
      resolve(code);
    });
  });
}

const NAME = /^[a-z0-9-]+$/;
export async function loadScenarios(dir = path.join(here, 'scenarios')) {
  const all = [];
  for (const file of readdirSync(dir).filter((entry) => entry.endsWith('.mjs')).sort()) {
    const { default: exported } = await import(pathToFileURL(path.join(dir, file)).href);
    for (const scenario of [exported].flat()) all.push({ ...scenario, file });
  }
  const seen = new Set();
  for (const scenario of all) {
    const where = `${scenario.file} : ${scenario.name ?? '(sans nom)'}`;
    if (typeof scenario.name !== 'string' || !NAME.test(scenario.name)) throw new Error(`${where} : nom invalide (minuscules, chiffres et tirets)`);
    if (seen.has(scenario.name)) throw new Error(`${where} : nom déjà pris`);
    seen.add(scenario.name);
    if (typeof scenario.description !== 'string' || !scenario.description.trim()) throw new Error(`${where} : description manquante`);
    if (typeof scenario.run !== 'function') throw new Error(`${where} : run(ctx) manquant`);
    if (scenario.timeout !== undefined && !(scenario.timeout > 0)) throw new Error(`${where} : timeout invalide`);
  }
  return all;
}

export const freePort = () => new Promise((resolve, reject) => {
  const probe = createServer().once('error', reject).listen(0, () => {
    const { port } = probe.address();
    probe.close(() => resolve(port));
  });
});
