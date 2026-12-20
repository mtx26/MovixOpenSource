// Trace d'un changement d'épisode : hôte (format mobile) + invité, chaque
// message Socket.IO et chaque navigation horodatés depuis le début.
import { chromium } from '/tmp/pw/node_modules/playwright-core/index.mjs';

const BASE = process.argv[2] || 'http://127.0.0.1:3100';
const t0 = Date.now();
const out = [];
const log = (who, ...a) => out.push(`${String(Date.now() - t0).padStart(6)}ms [${who}] ${a.join(' ')}`);

const browser = await chromium.launch({
  executablePath: `${process.env.HOME}/.cache/ms-playwright/chromium-1234/chrome-linux64/chrome`,
  args: ['--autoplay-policy=no-user-gesture-required'],
});

// Journalise les trames Socket.IO (envoyées et reçues) sans les messages de ping.
const wsSpy = () => {
  const Native = window.WebSocket;
  window.WebSocket = class extends Native {
    constructor(...args) {
      super(...args);
      const id = Math.random().toString(36).slice(2, 6);
      const short = (d) => String(d).replace(/"(src|url|poster|backdrop|overview)[^,}]*/g, '"$1…').slice(0, 180);
      console.log(`WS ${id} open`);
      this.addEventListener('close', () => console.log(`WS ${id} close`));
      this.addEventListener('message', (e) => { if (String(e.data).startsWith('42')) console.log(`WS ${id} ← ${short(e.data)}`); });
      const send = this.send.bind(this);
      this.send = (d) => { if (String(d).startsWith('42')) console.log(`WS ${id} → ${short(d)}`); return send(d); };
    }
  };
};

async function open(name, options) {
  const context = await browser.newContext({ locale: 'fr-FR', ...options });
  await context.addInitScript(wsSpy);
  const page = await context.newPage();
  page.on('console', (m) => {
    const text = m.text();
    if (text.startsWith('WS ') || m.type() === 'error' && !/Error fetching|Error checking|Failed to load resource/.test(text)) log(name, text);
  });
  page.on('pageerror', (e) => log(name, 'PAGEERROR', e.message));
  page.on('framenavigated', (f) => { if (f === page.mainFrame()) { const u = new URL(f.url()); log(name, 'NAV', u.pathname + u.search); } });
  return page;
}

const host = await open('hôte', { viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true });
if (process.env.LATENCY) {
  const cdp = await host.context().newCDPSession(host);
  await cdp.send('Network.emulateNetworkConditions', { offline: false, latency: Number(process.env.LATENCY), downloadThroughput: -1, uploadThroughput: -1 });
}
const guest = await open('invité', { viewport: { width: 1280, height: 800 } });
try {
  await host.goto(`${BASE}/watch/tv/2001/s/1/e/1`);
  // Sur mobile, « Watch Party » est dans le menu « Plus d'options » du lecteur.
  await host.locator('video').first().waitFor({ timeout: 30000 });
  await host.waitForTimeout(2000);
  await host.locator('video').first().tap({ force: true });
  await host.locator('button[aria-label="Plus d\'options"]').first().tap({ timeout: 20000 });
  await host.getByText('Watch Party', { exact: true }).first().tap({ timeout: 10000 });
  await host.fill('input[placeholder="Comment voulez-vous être appelé ?"]', 'Hôte');
  await host.click('button[type="submit"]');
  await host.waitForURL(/watchparty\/room/);
  const code = (await host.locator('span.font-mono').first().textContent()).trim();
  await guest.goto(`${BASE}/watchparty/join/${code}`);
  await guest.fill('input[placeholder="Entrez votre pseudo"]', 'Invité');
  await guest.click('button[type="submit"]');
  await guest.waitForURL(/watchparty\/room/);
  await host.waitForTimeout(3000);
  const episodeOf = (p) => p.evaluate(() => document.querySelector('[data-premid-party-context]')?.dataset.premidPartyEpisode);
  for (const next of ['2', '3']) {
    log('test', `===== épisode suivant -> ${next} =====`);
    const before = Date.now();
    // Comme au doigt : un toucher sur la vidéo affiche les contrôles, puis « S1:0x ».
    await host.locator('video').first().tap({ force: true });
    await host.getByText(`S1:0${next}`, { exact: true }).tap({ timeout: 5000 });
    await guest.waitForFunction((n) => document.querySelector('[data-premid-party-context]')?.dataset.premidPartyEpisode === n, next, { timeout: 30000 });
    log('test', `invité sur l'épisode ${next} après ${Date.now() - before} ms`);
    await host.waitForTimeout(3000);
  }
  const roomUrl = host.url();
  log('test', '===== hôte coupé (Safari en arrière-plan) =====');
  await host.goto('about:blank');
  await guest.waitForTimeout(4000);
  log('test', 'épisode invité', await episodeOf(guest));
  log('test', '===== hôte revient =====');
  const reload = Date.now();
  await host.goto(roomUrl, { timeout: 90000 });
  await host.waitForFunction(() => document.querySelector('[data-premid-party-context]')?.dataset.premidPartyParticipants === '2', null, { timeout: 90000 })
    .then(() => log('test', `hôte de retour dans le salon après ${Date.now() - reload} ms`))
    .catch(() => log('test', 'hôte PAS revenu après 90 s'));
  log('test', 'épisode invité', await episodeOf(guest), 'hôte', await episodeOf(host));
  const roster = await guest.evaluate(() => document.querySelector('[data-premid-party-context]')?.dataset.premidPartyParticipants);
  log('test', 'participants vus par l\'invité', roster);
  const chat = await guest.locator('text=/a rejoint|a quitté|maintenant l\'hôte|choisit le prochain/').allTextContents();
  log('test', 'chat invité', JSON.stringify(chat.slice(-6)));
} catch (e) {
  log('test', 'ÉCHEC', e.message.split('\n')[0]);
} finally {
  console.log(out.join('\n'));
  await browser.close();
}
