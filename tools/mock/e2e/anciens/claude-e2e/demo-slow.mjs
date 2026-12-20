// Mode démocratique, invité sur mauvais réseau : ses gestes tiennent-ils ?
//   GUEST_BASE=http://127.0.0.1:3201 node demo-slow.mjs <adresse> [classic|pro]
import { chromium } from '/tmp/pw/node_modules/playwright-core/index.mjs';

const [BASE = 'http://127.0.0.1:3200', MODE = 'classic'] = process.argv.slice(2);
const t0 = Date.now();
const t = () => ((Date.now() - t0) / 1000).toFixed(1).padStart(6);
const events = [];
const log = (who, text) => { const l = `${t()}s [${who}] ${text}`; events.push(l); if (who === 'test' || who === 'mesure' || who === 'ÉCHEC') console.log(l); };
const browser = await chromium.launch({
  executablePath: `${process.env.HOME}/.cache/ms-playwright/chromium-1234/chrome-linux64/chrome`,
  args: ['--autoplay-policy=no-user-gesture-required'],
});
async function open(name) {
  const context = await browser.newContext({ locale: 'fr-FR', viewport: { width: 1280, height: 800 } });
  const page = await context.newPage();
  page.on('console', (m) => {
    const text = m.text();
    if (/skipped|ignored: own|broadcasting|Réversion|tried to|Syncing player|Server wants|event ignored|Throttling|PLAY check|PAUSE check/.test(text)) log(name, text.replace('[WatchPartyRoom] ', '').slice(0, 160));
  });
  return page;
}
const host = await open('hôte');
const guest = await open('invité');
const pos = (page) => page.evaluate(() => { const v = document.querySelector('video'); return v ? { t: +v.currentTime.toFixed(2), paused: v.paused } : null; });
const sample = async (label) => {
  const [h, g] = await Promise.all([pos(host), pos(guest)]);
  log('mesure', `${label} — hôte ${h?.t}${h?.paused ? ' (pause)' : ''} · invité ${g?.t}${g?.paused ? ' (pause)' : ''}`);
  return { h, g };
};
const check = (ok, what) => log(ok ? 'test' : 'ÉCHEC', `${ok ? 'OK' : 'KO'} : ${what}`);

await host.goto(`${BASE}/watch/movie/1001`);
await host.waitForSelector('video', { timeout: 30000 });
for (const [x, y] of [[600, 380], [640, 420]]) await host.mouse.move(x, y);
await host.locator('button[aria-label="Watch Party"]').first().click({ timeout: 15000 });
await host.fill('input[placeholder="Comment voulez-vous être appelé ?"]', 'Hôte');
await host.click('button[type="submit"]');
await host.waitForURL('**/watchparty/room/**');
const code = (await host.locator('span.font-mono').first().textContent()).trim();
await host.evaluate(() => { const v = document.querySelector('video'); v.pause(); v.currentTime = 0; });
if (MODE === 'pro') {
  await host.click('button[title="Paramètres"]');
  await host.getByText(/Sync Pro/).first().click({ timeout: 5000 });
  await host.keyboard.press('Escape');
}
await guest.goto(`${process.env.GUEST_BASE || BASE}/watchparty/join/${code}`);
await guest.fill('input[placeholder="Entrez votre pseudo"]', 'Invité');
await guest.click('button[type="submit"]');
await guest.waitForURL('**/watchparty/room/**', { timeout: 60000 });
await guest.waitForSelector('video', { timeout: 60000 });
await host.waitForTimeout(4000);
await sample('salon prêt, en pause');

// Ferme une éventuelle fenêtre restée ouverte (explication de Sync Pro).
for (let i = 0; i < 3 && await host.locator('div.fixed.inset-0.z-50').count(); i++) {
  await host.keyboard.press('Escape');
  await host.locator('div.fixed.inset-0.z-50').first().click({ position: { x: 5, y: 5 }, timeout: 2000 }).catch(() => {});
  await host.waitForTimeout(300);
}
await host.click('button[title="Paramètres"]');
await host.getByText(/Mode démocratique/).first().click({ timeout: 5000 });
await host.keyboard.press('Escape');
log('test', '=== mode démocratique activé (vidéo en pause)');
await host.waitForTimeout(2000);
const guestSliderDisabled = await guest.evaluate(() => [...document.querySelectorAll('input[type="range"], [role="slider"]')].map((e) => e.disabled || e.getAttribute('aria-disabled') === 'true' || e.closest('[data-disabled]') !== null));
log('test', `barres de l'invité désactivées : ${JSON.stringify(guestSliderDisabled)}`);

const duration = await guest.evaluate(() => document.querySelector('video').duration);
const far = Math.min(100, Math.floor(duration - 15));
log('test', `=== en pause, l'invité saute à ${far} s (pas encore chargé) — durée ${duration.toFixed(0)} s`);
await guest.evaluate((x) => { document.querySelector('video').currentTime = x; }, far);
// Attend jusqu'à `limit` ms que les deux lecteurs vérifient `ok`, en mesurant chaque seconde.
const until = async (ok, limit, label) => {
  const start = Date.now();
  let s;
  while (Date.now() - start < limit) {
    await host.waitForTimeout(1000);
    s = await sample(`${label} +${((Date.now() - start) / 1000).toFixed(0)} s`);
    if (ok(s)) break;
  }
  return s;
};
let s = await until((v) => Math.abs(v.h.t - far) < 1 && Math.abs(v.g.t - far) < 1, 40000, 'saut lointain');
check(Math.abs(s.h.t - far) < 1 && Math.abs(s.g.t - far) < 1 && s.h.paused && s.g.paused, `tout le monde en pause à ${far} s`);

log('test', '=== « +5 s » deux fois rapidement (en pause)');
await guest.evaluate(() => { const v = document.querySelector('video'); v.currentTime += 5; setTimeout(() => { v.currentTime += 5; }, 150); });
s = await until((v) => Math.abs(v.h.t - (far + 10)) < 1 && Math.abs(v.g.t - (far + 10)) < 1, 30000, 'double saut');
check(Math.abs(s.h.t - (far + 10)) < 1 && Math.abs(s.g.t - (far + 10)) < 1, `tout le monde à ${far + 10} s`);

log('test', '=== l\'hôte relance, puis l\'invité met en pause');
await host.evaluate(() => document.querySelector('video').play());
await host.waitForTimeout(6000);
s = await sample('lecture commune');
await guest.evaluate(() => document.querySelector('video').pause());
let resumed = false;
for (let i = 0; i < 12; i++) {
  await host.waitForTimeout(250);
  const g = await pos(guest);
  if (!g.paused) resumed = true;
}
s = await sample('3 s après la pause de l\'invité');
check(!resumed && s.g.paused && s.h.paused && Math.abs(s.h.t - s.g.t) < 0.6, 'la pause de l\'invité tient, chez lui comme chez l\'hôte');

console.log(events.filter((e) => !/\[(test|mesure|ÉCHEC)\]/.test(e)).join('\n'));
await browser.close();
