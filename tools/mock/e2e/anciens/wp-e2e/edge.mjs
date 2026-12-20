// Cas voisins de #30, invité derrière le proxy « mauvais réseau » (GUEST_BASE).
//   node edge.mjs <adresse> <seek|joinpaused> [classic|pro]
import { chromium } from '/tmp/pw/node_modules/playwright-core/index.mjs';

const [BASE = 'http://127.0.0.1:3100', SCENARIO = 'seek', MODE = 'classic'] = process.argv.slice(2);
const GUEST_BASE = process.env.GUEST_BASE || BASE;
const t0 = Date.now();
const t = () => ((Date.now() - t0) / 1000).toFixed(1).padStart(6);
const events = [];
const log = (who, text) => events.push(`${t()}s [${who}] ${text}`);

const browser = await chromium.launch({
  executablePath: `${process.env.HOME}/.cache/ms-playwright/chromium-1234/chrome-linux64/chrome`,
  args: ['--autoplay-policy=no-user-gesture-required'],
});
const open = async (name) => {
  const context = await browser.newContext({ locale: 'fr-FR', viewport: { width: 1280, height: 800 } });
  const page = await context.newPage();
  page.on('console', (m) => {
    const text = m.text();
    if (name === 'invité' && /Syncing player position|deferred|tried to seek|Error playing|Sync Pro play command failed/.test(text)) log(name, text.replace('[WatchPartyRoom] ', ''));
    if (name === 'hôte' && /User broadcasting SEEK/.test(text)) log(name, text.replace('[WatchPartyRoom] ', ''));
  });
  return page;
};
const pos = (page) => page.evaluate(() => { const v = document.querySelector('video'); return v ? { t: +v.currentTime.toFixed(2), paused: v.paused } : null; });
const sample = async (host, guest, label) => {
  const [h, g] = await Promise.all([pos(host), pos(guest)]);
  log('mesure', `${label} hôte ${h?.t}${h?.paused ? ' (pause)' : ''} · invité ${g?.t}${g?.paused ? ' (pause)' : ''} · écart ${g && h ? (g.t - h.t).toFixed(2) : '?'} s`);
};

const host = await open('hôte');
const guest = await open('invité');
await host.goto(`${BASE}/watch/movie/1001`);
await host.waitForSelector('video', { timeout: 30000 });
for (const [x, y] of [[600, 380], [640, 420]]) await host.mouse.move(x, y);
await host.locator('button[aria-label="Watch Party"]').first().click({ timeout: 15000 });
await host.fill('input[placeholder="Comment voulez-vous être appelé ?"]', 'Hôte');
await host.click('button[type="submit"]');
await host.waitForURL('**/watchparty/room/**');
const code = (await host.locator('span.font-mono').first().textContent()).trim();
if (MODE !== 'classic') {
  await host.click('button[title="Paramètres"]');
  await host.getByText(MODE === 'pro' ? /Sync Pro/ : 'Mode démocratique').first().click({ timeout: 5000 });
  await host.keyboard.press('Escape');
}
const hostVideo = (fn, arg) => host.evaluate(fn, arg);

if (SCENARIO === 'joinpaused') {
  // L'hôte avance à 37 s puis met en pause, avant l'arrivée de l'invité.
  await host.waitForTimeout(3000);
  await hostVideo(() => { const v = document.querySelector('video'); v.currentTime = 37; v.pause(); });
  await host.waitForTimeout(2000);
}

await guest.goto(`${GUEST_BASE}/watchparty/join/${code}`);
await guest.fill('input[placeholder="Entrez votre pseudo"]', 'Invité');
await guest.click('button[type="submit"]');
await guest.waitForURL('**/watchparty/room/**', { timeout: 120000 });
await guest.waitForSelector('video', { timeout: 120000 });
log('test', `salon ${code}, scénario ${SCENARIO}, mode ${MODE}, invité via ${GUEST_BASE}`);

if (SCENARIO === 'joinpaused') {
  for (const s of [3, 6, 10, 15]) { await host.waitForTimeout(s === 3 ? 3000 : (s === 6 ? 3000 : (s === 10 ? 4000 : 5000))); await sample(host, guest, `arrivée +${s} s`); }
} else {
  await hostVideo(() => { const v = document.querySelector('video'); v.currentTime = 0; v.play(); });
  await host.waitForTimeout(8000); await sample(host, guest, 'lecture +8 s');
  // L'hôte saute en avant pendant la lecture, puis en arrière.
  for (const target of [60, 25]) {
    await hostVideo((x) => { document.querySelector('video').currentTime = x; }, target);
    log('test', `=== l'hôte saute à ${target} s`);
    let caughtUp = null;
    for (let i = 1; i <= 24; i++) {
      await host.waitForTimeout(500);
      const [h, g] = await Promise.all([pos(host), pos(guest)]);
      if (caughtUp === null && g && h && Math.abs(g.t - h.t) < 1.5) caughtUp = i * 0.5;
      if ([2, 4, 6, 12].includes(i)) await sample(host, guest, `+${i / 2} s`);
    }
    log('test', `invité revenu à moins de 1,5 s de l'hôte après ${caughtUp ?? '> 12'} s`);
  }
}
console.log(events.join('\n'));
await browser.close();
