// Mode démocratique, bon réseau : l'invité contrôle-t-il vraiment la lecture ?
//   node demo-flow.mjs <adresse> [classic|pro]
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
    if (/broadcasting|Réversion|tried to|Syncing player|Server wants|event ignored|Throttling|PLAY check|PAUSE check/.test(text)) log(name, text.replace('[WatchPartyRoom] ', '').slice(0, 160));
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
await guest.goto(`${BASE}/watchparty/join/${code}`);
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

log('test', '=== l\'invité lance la lecture');
await guest.evaluate(() => document.querySelector('video').play());
await host.waitForTimeout(3000);
let s = await sample('après play invité');
check(!s.h.paused && !s.g.paused, 'l\'hôte et l\'invité jouent');

log('test', '=== l\'invité met en pause');
await guest.evaluate(() => document.querySelector('video').pause());
await host.waitForTimeout(2500);
s = await sample('après pause invité');
check(s.h.paused && s.g.paused && Math.abs(s.h.t - s.g.t) < 0.6, 'tout le monde en pause au même endroit');

log('test', '=== l\'invité saute à 60 s');
await guest.evaluate(() => { document.querySelector('video').currentTime = 60; });
await host.waitForTimeout(3000);
s = await sample('après saut invité');
check(Math.abs(s.h.t - 60) < 1 && Math.abs(s.g.t - 60) < 1, 'tout le monde à 60 s');

log('test', '=== l\'hôte relance');
await host.evaluate(() => document.querySelector('video').play());
await host.waitForTimeout(3000);
s = await sample('après play hôte');
check(!s.h.paused && !s.g.paused && Math.abs(s.h.t - s.g.t) < 1, 'lecture commune');

log('test', '=== l\'invité saute à 30 s en lecture');
await guest.evaluate(() => { document.querySelector('video').currentTime = 30; });
await host.waitForTimeout(3000);
s = await sample('après saut invité en lecture');
check(Math.abs(s.h.t - s.g.t) < 1 && s.h.t < 40, 'tout le monde vers 33 s');

console.log(events.filter((e) => !/\[(test|mesure|ÉCHEC)\]/.test(e)).join('\n'));
await browser.close();
