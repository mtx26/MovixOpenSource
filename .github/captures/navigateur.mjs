// Captures LG et site dans Chrome. tour.mjs : export default { nom: async (x) => {…}, autre: [{ cle: valeur }, async (x) => {…}] }.
// Une page neuve par entrée, avec profil.json (plus la graine donnée) dans localStorage ; une image à la fin, x.photo('nom') en route.
import { createRequire } from 'node:module';
import { appendFileSync, readFileSync, writeFileSync } from 'node:fs';
const { chromium } = createRequire(process.env.DEPS + '/package.json')('playwright-core');
const lg = process.argv[2] === 'lg', BANC = 'http://127.0.0.1:8099', IMAGES = process.env.IMAGES;
const { default: tour, ecran = {} } = await import('./tour/tour.mjs');
const profil = JSON.parse(readFileSync(new URL('./profil.json', import.meta.url)));
const base = lg ? {} : { settings_christmas_theme: '0', snow_enabled: 'false' };
const local = (u) => u.replace(/^https:\/\/(api\.themoviedb\.org|image\.tmdb\.org|api\.movix\.men)/, BANC);
const b = await chromium.launch({ channel: 'chrome', args: lg ? ['--allow-file-access-from-files', '--disable-web-security'] : [] });
let rate = 0; const listes = {};
for (const [nom, entree] of Object.entries(tour)) {
  const [graine, faire] = Array.isArray(entree) ? entree : [{}, entree];
  const c = await b.newContext({ locale: 'fr-FR', timezoneId: 'Europe/Brussels', viewport: lg ? { width: 1920, height: 1080 } : { width: 1280, height: 800 }, ...(lg ? {} : { deviceScaleFactor: 2 }), ...ecran });
  await c.addInitScript(([s, prefixe]) => {
    if (!localStorage.length) for (const k in s) localStorage.setItem(prefixe + k, typeof s[k] === 'string' ? s[k] : JSON.stringify(s[k]));
    addEventListener('DOMContentLoaded', () => { const e = document.createElement('style'); e.textContent = '#movix-mock-banner{display:none!important}'; document.head.append(e); });
  }, [{ ...profil, ...base, ...graine }, lg ? 'mx:' : '']);
  if (lg) await c.route(/^https?:/, async (r) => {
    const u = r.request().url(), rep = (status, corps) => r.fulfill({ status, contentType: 'application/json', headers: { 'access-control-allow-origin': '*' }, body: JSON.stringify(corps) });
    if (u.startsWith(BANC)) return r.continue();
    if (/:8765\//.test(u)) {
      if (/\/site$/.test(u)) return rep(200, { domain: null });
      if (!/\/fetch$/.test(u)) return rep(404, {});
      const q = JSON.parse(r.request().postData()), url = local(q.url);
      if (!url.startsWith(BANC)) return rep(200, { status: 404, body: '{}' });
      const a = await fetch(url, { method: q.method || 'GET', headers: q.headers, body: q.body ?? undefined });
      return rep(200, { status: a.status, body: await a.text() });
    }
    if (/^https:\/\/i\.ytimg\.com\//.test(u)) return r.continue();
    const url = local(u); if (!url.startsWith(BANC)) return r.abort();
    const a = await fetch(url); return r.fulfill({ status: a.status, contentType: a.headers.get('content-type'), headers: { 'access-control-allow-origin': '*' }, body: Buffer.from(await a.arrayBuffer()) });
  });
  const p = await c.newPage(); p.setDefaultTimeout(20000);
  p.on('pageerror', (e) => { rate++; console.log(nom, 'EXCEPTION', e.message.slice(0, 200)); });
  const wait = (ms) => p.waitForTimeout(ms), photo = async (n) => { await p.screenshot({ path: `${IMAGES}/${n}.png` }); console.log('  image', n); };
  // Affiches de TMDB visibles à l'écran : chargées, et pas cassées.
  const images = () => p.waitForFunction(() => [...document.images].filter((i) => /tmdb|__mock/.test(i.src) && i.getBoundingClientRect().top < innerHeight && i.getBoundingClientRect().bottom > 0).every((i) => i.complete && i.naturalWidth), null, { timeout: 20000 })
    .catch(() => { console.log(nom, 'images pas toutes chargées'); appendFileSync(`${IMAGES}/../incomplet.txt`, `${nom} : images pas toutes chargées\n`); });
  if (!lg) p.on('response', async (r) => {
    const u = new URL(r.url()); if (!u.pathname.startsWith('/__mock/tmdb/3/')) return;
    try { const j = await r.json(); if (j.page && j.results) { u.searchParams.delete('api_key'); u.searchParams.sort(); listes[u.pathname.slice(12) + u.search] = j.results.map((v) => v.id).join(); } } catch { /* page fermée */ }
  });
  const x = { p, wait, photo, images,
    k: async (...t) => { for (const z of t) { await p.keyboard.press(z); await wait(300); } },
    aller: (chemin) => p.goto('http://localhost:3000' + chemin, { waitUntil: 'domcontentloaded' }),
    texte: (t) => p.getByText(t).first().waitFor(),
    menu: async (n) => { await p.locator('.rail a', { hasText: n }).evaluate((e) => e.click()); await wait(1000); },
    appuiLong: async () => { await p.keyboard.down('Enter'); await wait(700); await p.keyboard.up('Enter'); await wait(400); } };
  try {
    if (lg) await p.goto(`file://${process.cwd()}/app-webos/dist/app/index.html`);
    await faire(x);
  } catch (e) { rate++; console.log(nom, 'RATÉ', e.message.slice(0, 300)); }
  await images(); await wait(500); await photo(nom); await c.close();
}
await b.close(); if (!lg) writeFileSync(`${IMAGES}/../listes.json`, JSON.stringify(listes)); process.exit(rate ? 1 : 0);
