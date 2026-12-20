// État de l'ABR hls.js sur un lien lent : estimation de débit et niveaux.
import { chromium } from '/tmp/pw/node_modules/playwright-core/index.mjs';
const [BASE = 'http://localhost:3203', MOVIE = '1002', SECONDS = '32'] = process.argv.slice(2);
const browser = await chromium.launch({ executablePath: process.env.HOME + '/.cache/ms-playwright/chromium-1234/chrome-linux64/chrome', args: ['--autoplay-policy=no-user-gesture-required'] });
const page = await (await browser.newContext({ locale: 'fr-FR', viewport: { width: 1280, height: 800 } })).newPage();
let hlsUrl = null;
page.on('request', (r) => { if (!hlsUrl && /\/deps\/hls[^/]*\.js/.test(r.url())) hlsUrl = r.url(); });
await page.goto(`${BASE}/watch/movie/${MOVIE}`);
await page.locator('video').first().waitFor({ timeout: 30000 });
console.log('module', hlsUrl);
await page.evaluate(async (url) => {
  const H = (await import(url)).default;
  const orig = H.prototype.trigger;
  H.prototype.trigger = function (...a) { window.__hls = this; return orig.apply(this, a); };
}, hlsUrl);
for (let i = 0; i < Number(SECONDS) / 4; i++) {
  await page.waitForTimeout(4000);
  console.log(JSON.stringify(await page.evaluate(() => {
    const h = window.__hls, v = document.querySelector('video');
    if (!h) return { t: v.currentTime };
    return { t: +v.currentTime.toFixed(1), bw: Math.round(h.bandwidthEstimate), auto: h.autoLevelEnabled, manual: h.manualLevel, load: h.loadLevel, next: h.nextAutoLevel, cap: h.autoLevelCapping, min: h.minAutoLevel, max: h.maxAutoLevel, start: h.startLevel, levels: h.levels.map((l) => l.bitrate) };
  })));
}
await browser.close();
