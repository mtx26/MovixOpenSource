// Fluide, film HLS : on force chez l'hôte une perte d'images massive (compteurs de
// getVideoPlaybackQuality truqués), ce qui déclenche un nouveau décodeur. On regarde si
// l'hôte recule et si le salon (Paul) reçoit un ordre de saut.
//   node decoder-recovery.mjs <adresse>
import { chromium } from '/tmp/pw/node_modules/playwright-core/index.mjs';

const [BASE] = process.argv.slice(2);
const t0 = Date.now();
const log = (who, text) => console.log(`${((Date.now() - t0) / 1000).toFixed(1).padStart(6)}s [${who}] ${text}`);
const browser = await chromium.launch({
  executablePath: `${process.env.HOME}/.cache/ms-playwright/chromium-1234/chrome-linux64/chrome`,
  args: ['--autoplay-policy=no-user-gesture-required'],
});
const open = async (name) => {
  const context = await browser.newContext({ locale: 'fr-FR', viewport: { width: 1280, height: 800 } });
  const page = await context.newPage();
  page.on('console', (m) => { if (/Images perdues|décodeur|Reprise après/.test(m.text())) log(name, m.text().slice(0, 160)); });
  return { name, page };
};
const host = await open('Hôte');
const paul = await open('Paul');
const schedules = [];
paul.page.on('websocket', (ws) => ws.on('framereceived', (f) => {
  const s = String(f.payload);
  if (s.includes('playback:schedule') || s.includes('"playback:state"')) schedules.push({ at: Date.now(), s: s.slice(0, 200) });
}));
const wait = (ms) => host.page.waitForTimeout(ms);
const pos = ({ page }) => page.evaluate(() => { const v = document.querySelector('video'); return { t: v.currentTime, paused: v.paused }; });

await host.page.goto(`${BASE}/watch/movie/1002`);
await host.page.waitForSelector('video', { timeout: 60000 });
for (const [x, y] of [[600, 380], [640, 420]]) await host.page.mouse.move(x, y);
await host.page.locator('button[aria-label="Watch Party"]').first().click({ timeout: 15000 });
await host.page.fill('input[placeholder="Comment voulez-vous être appelé ?"]', 'Hôte');
await host.page.click('button[type="submit"]');
await host.page.waitForURL('**/watchparty/room/**');
const code = (await host.page.locator('span.font-mono').first().textContent()).trim();
if (process.env.MODE === 'lossless') {
  await host.page.click('button[title="Paramètres"]');
  await host.page.getByText('Synchro', { exact: true }).first().click({ timeout: 5000 });
  await host.page.keyboard.press('Escape');
}
await wait(3000);
await host.page.evaluate(() => document.querySelector('video').pause());
await wait(1500);
await paul.page.goto(`${BASE}/watchparty/join/${code}`);
await paul.page.fill('input[placeholder="Entrez votre pseudo"]', 'Paul');
await paul.page.click('button[type="submit"]');
await paul.page.waitForURL('**/watchparty/room/**', { timeout: 60000 });
await paul.page.waitForSelector('video', { timeout: 60000 });
await wait(4000);

await host.page.evaluate(() => document.querySelector('video').play().catch(() => {}));
await wait(8000);
log('test', 'perte d\'images forcée chez l\'hôte');
await host.page.evaluate(() => {
  let total = 0;
  HTMLVideoElement.prototype.getVideoPlaybackQuality = function () {
    total += 200;
    return { totalVideoFrames: total, droppedVideoFrames: Math.floor(total * 0.9), creationTime: performance.now() };
  };
});
const startSchedules = schedules.length;
const track = { Hôte: [], Paul: [] };
const end = Date.now() + 30000;
let last = { Hôte: null, Paul: null };
while (Date.now() < end) {
  for (const p of [host, paul]) {
    const now = await pos(p);
    const prev = last[p.name];
    if (prev && !now.paused && !prev.paused && (now.t < prev.t - 0.3 || now.t > prev.t + 1.5)) track[p.name].push(`${((Date.now() - t0) / 1000).toFixed(1)}s ${prev.t.toFixed(2)} → ${now.t.toFixed(2)}`);
    last[p.name] = now;
  }
  await wait(250);
}
const [h, p] = [await pos(host), await pos(paul)];
log('mesure', `fin : hôte ${h.t.toFixed(2)}${h.paused ? ' (pause)' : ''} · Paul ${p.t.toFixed(2)}${p.paused ? ' (pause)' : ''}`);
log('résultat', `sauts hôte : ${track['Hôte'].join(' ; ') || 'aucun'}`);
log('résultat', `sauts Paul : ${track.Paul.join(' ; ') || 'aucun'}`);
log('résultat', `ordres reçus par Paul pendant la mesure : ${schedules.length - startSchedules}`);
schedules.slice(startSchedules).forEach((e) => log('ordre', `${((e.at - t0) / 1000).toFixed(1)}s ${e.s}`));
await browser.close();
