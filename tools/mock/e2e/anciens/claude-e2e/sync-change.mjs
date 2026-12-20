// Après un changement de contenu (épisode suivant en fin de saison, puis film),
// vérifie que les deux vidéos repartent du début, ensemble et synchronisées.
//   node sync-change.mjs <adresse> [pro]
import { chromium } from '/tmp/pw/node_modules/playwright-core/index.mjs';

const [BASE = 'http://localhost:3200', MODE = 'classic'] = process.argv.slice(2);
const t0 = Date.now();
const t = () => ((Date.now() - t0) / 1000).toFixed(1).padStart(6);
const log = (...a) => console.log(t() + 's', ...a);
const browser = await chromium.launch({
  executablePath: `${process.env.HOME}/.cache/ms-playwright/chromium-1234/chrome-linux64/chrome`,
  args: ['--autoplay-policy=no-user-gesture-required'],
});
const errors = [];
async function open(name) {
  const page = await (await browser.newContext({ locale: 'fr-FR', viewport: { width: 1280, height: 800 } })).newPage();
  page.on('pageerror', (e) => errors.push(`[${name}] ${e.message}`));
  page.on('console', (m) => { if (m.type() === 'error' && !/Failed to load resource|404/.test(m.text())) errors.push(`[${name} console] ${m.text().slice(0, 200)}`); });
  return page;
}
const vid = (page) => page.evaluate(() => {
  const v = document.querySelector('video');
  const d = document.querySelector('[data-premid-party-context]')?.dataset;
  return v ? { t: +v.currentTime.toFixed(2), paused: v.paused, rs: v.readyState, ep: d && `${d.premidPartyTitle} S${d.premidPartySeason ?? '-'}E${d.premidPartyEpisode ?? '-'}` } : null;
});
const sample = async (label) => {
  const [h, g] = await Promise.all([vid(host), vid(guest)]);
  log(`${label.padEnd(22)} hôte ${h?.t}${h?.paused ? ' (pause)' : ''} [${h?.ep}] · invité ${g?.t}${g?.paused ? ' (pause)' : ''} [${g?.ep}] · écart ${h && g ? (g.t - h.t).toFixed(2) : '?'}`);
  return { h, g };
};
const showControls = async () => { for (const [x, y] of [[600, 380], [640, 420]]) await host.mouse.move(x, y); };
const host = await open('hôte');
const guest = await open('invité');
const fails = [];
const expect = (cond, msg) => { if (!cond) { fails.push(msg); log('✖', msg); } else log('✔', msg); };

await host.goto(`${BASE}/watch/tv/2002/s/1/e/9`);
await host.waitForSelector('video', { timeout: 30000 });
await host.waitForTimeout(1500);
await showControls();
await host.locator('button[aria-label="Watch Party"]').first().click({ timeout: 15000 });
await host.fill('input[placeholder="Comment voulez-vous être appelé ?"]', 'Hôte');
await host.click('button[type="submit"]');
await host.waitForURL('**/watchparty/room/**');
const roomUrl = host.url();
const code = (await host.locator('span.font-mono').first().textContent()).trim();
if (MODE === 'pro') {
  await host.click('button[title="Paramètres"]');
  await host.getByText(/Sync Pro/).first().click({ timeout: 5000 });
  await host.keyboard.press('Escape');
}
await guest.goto(`${BASE}/watchparty/join/${code}`);
await guest.fill('input[placeholder="Entrez votre pseudo"]', 'Invité');
await guest.click('button[type="submit"]');
await guest.waitForURL('**/watchparty/room/**');
await guest.waitForSelector('video', { timeout: 30000 });
log(`salon ${code}, mode ${MODE}`);

// Lecture jusqu'à ~30 s, pour voir ensuite si le nouveau contenu repart bien de 0.
await host.evaluate(() => { const v = document.querySelector('video'); v.currentTime = 25; v.play(); });
await host.waitForTimeout(6000);
let s = await sample('avant changement');
expect(Math.abs(s.g.t - s.h.t) < 1.5, 'synchro avant changement');

// Épisode suivant depuis le dernier épisode de la saison 1 : S2E1 attendu.
await showControls();
const next = host.getByText('S2:01', { exact: true });
await next.click({ timeout: 15000 });
await host.waitForURL('**/watch/tv/2002/s/2/e/1', { timeout: 30000 });
log('hôte sur la page de lecture S2E1');
await host.waitForURL(roomUrl, { timeout: 60000 });
log('hôte revenu au salon');
await guest.waitForFunction(() => document.querySelector('[data-premid-party-context]')?.dataset.premidPartySeason === '2', null, { timeout: 30000 });
for (const wait of [1500, 3000, 5000]) { await host.waitForTimeout(wait); s = await sample(`S2E1 +${wait}`); }
expect(s.h.ep?.includes('S2E1') && s.g.ep?.includes('S2E1'), 'les deux sur S2E1');
expect(s.h.t < 20 && s.g.t < 20, 'S2E1 repart du début (< 20 s après ~10 s)');
expect(!s.h.paused && !s.g.paused, 'S2E1 en lecture chez les deux');
expect(Math.abs(s.g.t - s.h.t) < 1.5, 'S2E1 synchronisé (< 1,5 s)');

// Pause / reprise sur le nouveau contenu.
await host.evaluate(() => document.querySelector('video').pause());
await host.waitForTimeout(2500); s = await sample('pause');
expect(s.g.paused && Math.abs(s.g.t - s.h.t) < 0.6, 'pause suivie, même image');
await host.evaluate(() => document.querySelector('video').play());
await host.waitForTimeout(3000); s = await sample('reprise');
expect(!s.g.paused && Math.abs(s.g.t - s.h.t) < 1.5, 'reprise suivie');

// Changement de film depuis les paramètres.
await host.click('button[title="Paramètres"]');
await host.getByText('Changer le contenu', { exact: true }).click({ timeout: 10000 });
await host.fill('input[placeholder="Rechercher un film ou une série..."]', 'Racines');
await host.getByText('Les Racines du silence').first().click({ timeout: 15000 });
await host.waitForURL('**/watch/movie/1001');
await host.waitForURL(roomUrl, { timeout: 60000 });
await guest.waitForFunction(() => document.querySelector('[data-premid-party-context]')?.dataset.premidPartyTitle === 'Les Racines du silence', null, { timeout: 30000 });
for (const wait of [1500, 3000, 5000]) { await host.waitForTimeout(wait); s = await sample(`film +${wait}`); }
expect(s.h.t < 20 && s.g.t < 20, 'film repart du début');
expect(!s.h.paused && !s.g.paused, 'film en lecture chez les deux');
expect(Math.abs(s.g.t - s.h.t) < 1.5, 'film synchronisé');

const hostIsHost = await host.locator('button[title="Paramètres"]').count();
expect(hostIsHost > 0, "l'hôte est toujours hôte");
if (errors.length) log('Erreurs JS :', errors);
console.log(fails.length ? `ÉCHECS : ${fails.length}` : 'TOUT OK');
await browser.close();
process.exitCode = fails.length ? 1 : 0;
