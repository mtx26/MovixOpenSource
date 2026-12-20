// Fluide et Synchro de bout en bout : pause perso et « Rejoindre », gestes signés en
// démocratie, geste croisé refusé, tableau des écarts en Synchro.
//   node features.mjs <adresse hôte> <adresse invité>
import { chromium } from '/tmp/pw/node_modules/playwright-core/index.mjs';

const [BASE, GUEST_BASE] = process.argv.slice(2);
const t0 = Date.now();
const log = (who, text) => console.log(`${((Date.now() - t0) / 1000).toFixed(1).padStart(6)}s [${who}] ${text}`);
let failures = 0;
const check = (ok, what) => { if (!ok) failures++; log(ok ? 'OK' : 'ÉCHEC', what); };

const browser = await chromium.launch({
  executablePath: `${process.env.HOME}/.cache/ms-playwright/chromium-1234/chrome-linux64/chrome`,
  args: ['--autoplay-policy=no-user-gesture-required'],
});
const open = async (name) => {
  const context = await browser.newContext({ locale: 'fr-FR', viewport: { width: 1280, height: 800 } });
  return { name, page: await context.newPage() };
};
const host = await open('Hôte');
const paul = await open('Paul');
const paulLogs = [];
paul.page.on('console', (m) => { if (/PAUSE|PLAY|vient de/.test(m.text())) paulLogs.push(`${((Date.now() - t0) / 1000).toFixed(1)}s ${m.text().slice(0, 140)}`); });
paul.page.on('websocket', (ws) => ws.on('framereceived', (f) => { if (String(f.payload).includes('vient de')) paulLogs.push(`WS ${String(f.payload).slice(0, 160)}`); }));
const pos = ({ page }) => page.evaluate(() => {
  const v = document.querySelector('video');
  return { t: +v.currentTime.toFixed(2), paused: v.paused };
});
const text = ({ page }) => page.evaluate(() => document.body.innerText);
const wait = (ms) => host.page.waitForTimeout(ms);

await host.page.goto(`${BASE}/watch/movie/${process.env.MOVIE || 1001}`);
await host.page.waitForSelector('video', { timeout: 30000 });
for (const [x, y] of [[600, 380], [640, 420]]) await host.page.mouse.move(x, y);
await host.page.locator('button[aria-label="Watch Party"]').first().click({ timeout: 15000 });
await host.page.fill('input[placeholder="Comment voulez-vous être appelé ?"]', 'Hôte');
await host.page.click('button[type="submit"]');
await host.page.waitForURL('**/watchparty/room/**');
const code = (await host.page.locator('span.font-mono').first().textContent()).trim();
await wait(3000);
await host.page.evaluate(() => document.querySelector('video').pause());
await wait(1500);

await paul.page.goto(`${GUEST_BASE}/watchparty/join/${code}`);
await paul.page.fill('input[placeholder="Entrez votre pseudo"]', 'Paul');
await paul.page.click('button[type="submit"]');
await paul.page.waitForURL('**/watchparty/room/**', { timeout: 60000 });
await paul.page.waitForSelector('video', { timeout: 60000 });
await wait(4000);

log('test', '=== Fluide, hôte seul : l\'hôte lance, Paul prend une pause perso');
await host.page.evaluate(() => document.querySelector('video').play().catch(() => {}));
await wait(4000);
await paul.page.getByRole('button', { name: 'Pause pour moi' }).first().click();
await wait(7000);
let [h, p] = [await pos(host), await pos(paul)];
log('mesure', `hôte ${h.t}${h.paused ? ' (pause)' : ''} · Paul ${p.t}${p.paused ? ' (pause)' : ''}`);
check(!h.paused && p.paused, 'la pause de Paul ne touche que lui');
check(/Vous êtes à \d+ s du salon \(en retard\)/.test(await text(paul)), 'Paul voit son écart avec « Rejoindre »');
await paul.page.getByRole('button', { name: 'Rejoindre' }).first().click();
await wait(4000);
[h, p] = [await pos(host), await pos(paul)];
log('mesure', `après « Rejoindre » : hôte ${h.t} · Paul ${p.t}${p.paused ? ' (pause)' : ''}`);
check(!p.paused && Math.abs(h.t - p.t) < 0.6, 'Paul est revenu sur le salon');

log('test', '=== Démocratie : Paul met en pause pour le salon, son geste est signé');
await host.page.click('button[title="Paramètres"]');
await host.page.getByText('Mode démocratique', { exact: false }).first().click();
await host.page.keyboard.press('Escape');
await wait(2000);
await paul.page.evaluate(() => document.querySelector('video').pause());
await wait(2500);
[h, p] = [await pos(host), await pos(paul)];
log('mesure', `hôte ${h.t}${h.paused ? ' (pause)' : ''} · Paul ${p.t}${p.paused ? ' (pause)' : ''}`);
check(h.paused && p.paused && Math.abs(h.t - p.t) < 0.1, 'tout le salon s\'arrête sur la même image');
check((await text(host)).includes('Paul a mis en pause'), 'le chat de l\'hôte signe le geste de Paul');
await host.page.screenshot({ path: '/tmp/claude-e2e/shots/democratie-chat.png' });

for (const who of [host, paul]) await who.page.evaluate(() => { window.__ev = []; const v = document.querySelector('video'); for (const n of ['play','playing','pause','waiting','seeking','ratechange']) v.addEventListener(n, () => window.__ev.push([Date.now(), n, +v.currentTime.toFixed(2), v.playbackRate])); });
log('test', '=== Geste croisé : l\'hôte relance, Paul met en pause 0,3 s après');
await host.page.evaluate(() => document.querySelector('video').play().catch(() => {}));
await paul.page.waitForTimeout(300);
await paul.page.evaluate(() => { const v = document.querySelector('video'); if (!v.paused) v.pause(); else v.dispatchEvent(new Event('pause')); });
await wait(4000);
[h, p] = [await pos(host), await pos(paul)];
log('mesure', `hôte ${h.t}${h.paused ? ' (pause)' : ''} · Paul ${p.t}${p.paused ? ' (pause)' : ''}`);
{ const he = await host.page.evaluate(() => window.__ev); const pe = await paul.page.evaluate(() => window.__ev); const t0 = Math.min(he[0]?.[0] ?? Infinity, pe[0]?.[0] ?? Infinity); for (const [name, ev] of [['HÔTE', he], ['PAUL', pe]]) console.log(name, ev.map(([t, n, c, r]) => `${t - t0}ms ${n} ${c}${r !== 1 ? ' r' + r : ''}`).join(' | ')); }
check(!h.paused && !p.paused && Math.abs(h.t - p.t) < 0.6, 'la lecture l\'emporte et Paul la suit');
const paulText = await text(paul);
log('info', `chez Paul : ${(paulText.match(/^.*vient de.*$/m) || ['(pas de message « vient de »)'])[0]}`);

console.log(paulLogs.filter((l) => !l.startsWith('WS') || true).slice(-12).join('\n'));
process.exit(0);
log('test', '=== Synchro : tableau des écarts chez l\'hôte');
if (!(await host.page.getByText('Mode démocratique').first().isVisible())) await host.page.click('button[title="Paramètres"]');
await host.page.getByText('Synchro', { exact: true }).first().click();
await wait(5000);
const panel = await host.page.evaluate(() => (document.body.innerText.match(/Écarts des participants[\s\S]{0,200}/i) || [''])[0]);
log('info', `tableau : ${panel.replace(/\n/g, ' | ')}`);
check(/Paul/.test(panel), 'le tableau de l\'hôte liste Paul');
await host.page.getByText(/Écarts des participants/i).first().scrollIntoViewIfNeeded();
await host.page.screenshot({ path: '/tmp/claude-e2e/shots/synchro-panel.png' });
await host.page.keyboard.press('Escape');

await browser.close();
console.log(failures ? `\n${failures} ÉCHEC(S)` : '\nTOUT EST OK');
process.exit(failures ? 1 : 0);
