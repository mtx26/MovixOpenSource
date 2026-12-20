// Trace qui règle video.currentTime (avec pile) chez l'hôte et l'invité autour d'un changement d'épisode.
import { chromium } from '/tmp/pw/node_modules/playwright-core/index.mjs';
const [BASE = 'http://localhost:3200'] = process.argv.slice(2);
const t0 = Date.now();
const t = () => ((Date.now() - t0) / 1000).toFixed(1).padStart(6);
const browser = await chromium.launch({ executablePath: `${process.env.HOME}/.cache/ms-playwright/chromium-1234/chrome-linux64/chrome`, args: ['--autoplay-policy=no-user-gesture-required'] });
const spy = () => {
  const desc = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'currentTime');
  Object.defineProperty(HTMLMediaElement.prototype, 'currentTime', {
    get() { return desc.get.call(this); },
    set(v) {
      const stack = (new Error().stack || '').split('\n').slice(2, 7).map((l) => l.trim().replace(/https?:\/\/[^/]+\//, '').replace(/\?[^:]*/, '')).join(' < ');
      console.debug(`SET currentTime ${Number(v).toFixed(2)} (from ${desc.get.call(this).toFixed(2)}) ${location.pathname} :: ${stack}`);
      desc.set.call(this, v);
    },
  });
  const origPlay = HTMLMediaElement.prototype.play;
  HTMLMediaElement.prototype.play = function () { console.debug(`PLAY() at ${this.currentTime.toFixed(2)} ${location.pathname} :: ${(new Error().stack || '').split('\n').slice(2, 4).map((l) => l.trim().replace(/https?:\/\/[^/]+\//, '').replace(/\?[^:]*/, '')).join(' < ')}`); return origPlay.call(this); };
};
async function open(name) {
  const ctx = await browser.newContext({ locale: 'fr-FR', viewport: { width: 1280, height: 800 } });
  await ctx.addInitScript(spy);
  const page = await ctx.newPage();
  page.on('console', (m) => { const x = m.text(); if (/^SET currentTime|^PLAY\(\)|loadProgress|Syncing|Server wants|media:updated|playback|WatchPartyRoom\]/.test(x) && tracing) console.log(`${t()}s [${name}] ${x.slice(0, 400)}`); });
  page.on('framenavigated', (f) => { if (f === page.mainFrame() && tracing) console.log(`${t()}s [${name}] NAV ${f.url().replace(BASE, '')}`); });
  return page;
}
let tracing = false;
const host = await open('hôte');
const guest = await open('invité');
await host.goto(`${BASE}/watch/tv/2002/s/1/e/9`);
await host.waitForSelector('video', { timeout: 30000 });
await host.waitForTimeout(1500);
for (const [x, y] of [[600, 380], [640, 420]]) await host.mouse.move(x, y);
await host.locator('button[aria-label="Watch Party"]').first().click({ timeout: 15000 });
await host.fill('input[placeholder="Comment voulez-vous être appelé ?"]', 'Hôte');
await host.click('button[type="submit"]');
await host.waitForURL('**/watchparty/room/**');
const roomUrl = host.url();
const code = (await host.locator('span.font-mono').first().textContent()).trim();
await guest.goto(`${BASE}/watchparty/join/${code}`);
await guest.fill('input[placeholder="Entrez votre pseudo"]', 'Invité');
await guest.click('button[type="submit"]');
await guest.waitForURL('**/watchparty/room/**');
await guest.waitForSelector('video', { timeout: 30000 });
await host.evaluate(() => { const v = document.querySelector('video'); v.currentTime = 25; v.play(); });
await host.waitForTimeout(5000);
console.log('==== changement');
tracing = true;
for (const [x, y] of [[600, 380], [640, 420]]) await host.mouse.move(x, y);
await host.getByText('S2:01', { exact: true }).click({ timeout: 15000 });
await host.waitForURL(roomUrl, { timeout: 60000 });
await host.waitForTimeout(6000);
tracing = false;
await browser.close();
