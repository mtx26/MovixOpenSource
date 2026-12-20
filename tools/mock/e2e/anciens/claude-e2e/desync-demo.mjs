// Mesure de la désynchronisation d'un invité sur un mauvais réseau (#30).
// Hôte sur un bon réseau, invité ralenti par CDP. L'hôte joue, met en pause,
// reprend. On relève chez l'invité chaque saut de la vidéo et sa raison.
//   node desync.mjs <adresse> <latence ms> <débit kbit/s> [pro]
import { chromium } from '/tmp/pw/node_modules/playwright-core/index.mjs';

const [BASE = 'http://127.0.0.1:3100', LATENCY = '0', KBPS = '0', MODE = 'classic'] = process.argv.slice(2);
const t0 = Date.now();
const t = () => ((Date.now() - t0) / 1000).toFixed(1).padStart(6);
const events = [];
const log = (who, text) => events.push(`${t()}s [${who}] ${text}`);

const browser = await chromium.launch({
  executablePath: `${process.env.HOME}/.cache/ms-playwright/chromium-1234/chrome-linux64/chrome`,
  args: ['--autoplay-policy=no-user-gesture-required'],
});

// Chez l'invité : sauts de la vidéo (seeking avec position avant/après) et attentes de chargement.
const videoSpy = () => {
  let last = 0;
  const hook = (video) => {
    if (video.__spied) return;
    video.__spied = true;
    video.addEventListener('timeupdate', () => { if (!video.seeking) last = video.currentTime; });
    video.addEventListener('seeking', () => console.debug(`VID seeking ${last.toFixed(1)} -> ${video.currentTime.toFixed(1)}`));
    video.addEventListener('seeked', () => { console.debug(`VID seeked ${video.currentTime.toFixed(1)}`); last = video.currentTime; });
    video.addEventListener('ratechange', () => console.debug(`VID rate ${video.playbackRate.toFixed(3)}`));
    video.addEventListener('waiting', () => console.debug(`VID waiting ${video.currentTime.toFixed(1)}`));
    video.addEventListener('playing', () => console.debug(`VID playing ${video.currentTime.toFixed(1)}`));
  };
  new MutationObserver(() => document.querySelectorAll('video').forEach(hook)).observe(document, { childList: true, subtree: true });
};

async function open(name, throttle) {
  const context = await browser.newContext({ locale: 'fr-FR', viewport: { width: 1280, height: 800 } });
  if (name === 'invité') { await context.addInitScript(videoSpy); await context.addInitScript({ path: '/tmp/wp-e2e/workerspy.js' }); }
  const page = await context.newPage();
  page.on('console', (m) => {
    const text = m.text();
    if (name === 'invité' && (m.type() === 'error' || m.type() === 'warning') && /WatchParty|Sync|play|HLSPlayer/i.test(text)) { log(name, `${m.type()}: ${text.slice(0, 200)}`); return; }
    if (/^WRK /.test(text)) { log(name, text); return; }
    if (/^VID |\[loadProgress\] (Seeking|setVideoTime)|Syncing player position|deferred|Reverting|tried to seek|broadcasting SEEK|Server wants|PAUSE event|PLAY event|SEEK event/.test(text)) log(name, text.replace('[WatchPartyRoom] ', ''));
  });
  page.throttle = async () => {
    if (!throttle || !(Number(LATENCY) || Number(KBPS))) return;
    const cdp = await context.newCDPSession(page);
    const bytes = Number(KBPS) ? (Number(KBPS) * 1000) / 8 : -1;
    await cdp.send('Network.enable');
    await cdp.send('Network.emulateNetworkConditions', { offline: false, latency: Number(LATENCY), downloadThroughput: bytes, uploadThroughput: bytes });
  };
  return page;
}

const host = await open('hôte', false);
const guest = await open('invité', true);
const pos = (page) => page.evaluate(() => { const v = document.querySelector('video'); return v ? { t: +v.currentTime.toFixed(2), paused: v.paused } : null; });

await host.goto(`${BASE}/watch/movie/1001`);
await host.waitForSelector('video', { timeout: 30000 });
for (const [x, y] of [[600, 380], [640, 420]]) await host.mouse.move(x, y);
await host.locator('button[aria-label="Watch Party"]').first().click({ timeout: 15000 });
await host.fill('input[placeholder="Comment voulez-vous être appelé ?"]', 'Hôte');
await host.click('button[type="submit"]');
await host.waitForURL('**/watchparty/room/**');
const code = (await host.locator('span.font-mono').first().textContent()).trim();
if (MODE === 'pro') {
  await host.click('button[title="Paramètres"]');
  await host.getByText(/Sync Pro/).first().click({ timeout: 5000 }).catch((e) => log('test', `Sync Pro introuvable : ${e.message.split('\n')[0]}`));
  await host.keyboard.press('Escape');
}
if (MODE === 'demo' || MODE === 'joinmid') {
  if (MODE === 'demo') {
    await host.click('button[title="Paramètres"]');
    await host.getByText(/Mode démocratique/).first().click({ timeout: 5000 });
    await host.keyboard.press('Escape');
  }
  await host.evaluate(() => { const v = document.querySelector('video'); v.currentTime = 0; v.play(); });
  await host.waitForTimeout(6000);
  log('test', '=== l\'hôte joue depuis 6 s, l\'invité arrive');
}
await guest.goto(`${process.env.GUEST_BASE || BASE}/watchparty/join/${code}`);
// Code du salon et du lecteur chargé à pleine vitesse ; seuls la vidéo et le salon passent par le mauvais réseau.
await guest.evaluate(() => import('/src/pages/WatchPartyRoom.tsx'));
await guest.throttle();
await guest.fill('input[placeholder="Entrez votre pseudo"]', 'Invité');
await guest.click('button[type="submit"]');
await guest.waitForURL('**/watchparty/room/**', { timeout: 120000 });
await guest.waitForSelector('video', { timeout: 120000 });
log('test', `salon ${code}, invité : latence ${LATENCY} ms, débit ${KBPS || '∞'} kbit/s, mode ${MODE}`);

// L'hôte joue depuis le début, puis pause / reprise trois fois.
const hostVideo = (action) => host.evaluate((a) => { const v = document.querySelector('video'); if (a === 'play') v.play(); else v.pause(); }, action);
const sample = async (label) => {
  const [h, g] = await Promise.all([pos(host), pos(guest)]);
  log('mesure', `${label} hôte ${h?.t} ${h?.paused ? '(pause)' : ''} · invité ${g?.t} ${g?.paused ? '(pause)' : ''} · écart ${g && h ? (g.t - h.t).toFixed(2) : '?'} s`);
};
if (MODE === 'demo' || MODE === 'joinmid') { for (let i = 0; i < 7; i++) { await host.waitForTimeout(3000); await sample('lecture'); } }
else {
await host.evaluate(() => { const v = document.querySelector('video'); v.currentTime = 0; });
await hostVideo('play');
log('test', '=== lecture');
for (let i = 0; i < 4; i++) { await host.waitForTimeout(3000); await sample('lecture'); }
for (let round = 1; round <= 3; round++) {
  await hostVideo('pause');
  log('test', `=== pause ${round}`);
  await host.waitForTimeout(1500); await sample('pause +1,5 s');
  await host.waitForTimeout(3500); await sample('pause +5 s');
  await hostVideo('play');
  log('test', `=== reprise ${round}`);
  await host.waitForTimeout(1500); await sample('reprise +1,5 s');
  await host.waitForTimeout(4500); await sample('reprise +6 s');
}
}
const jumps = events.filter((e) => e.includes('VID seeking'));
const reverts = events.filter((e) => /Reverting|tried to seek/.test(e));
const syncs = events.filter((e) => e.includes('Syncing player position'));
console.log(events.join('\n'));
console.log(`\nRÉSUMÉ : ${jumps.length} sauts chez l'invité, dont ${syncs.length} recalages sur l'hôte et ${reverts.length} « Participant tried to seek » (recalage pris pour un geste de l'invité)`);
await browser.close();
