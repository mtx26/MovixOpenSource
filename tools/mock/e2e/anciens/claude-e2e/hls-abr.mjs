// Film HLS sur un lien lent : qualités chargées et avance de la lecture pendant 40 s.
import { chromium } from '/tmp/pw/node_modules/playwright-core/index.mjs';
const [BASE = 'http://localhost:3203', MOVIE = '1002', SECONDS = '40'] = process.argv.slice(2);
const browser = await chromium.launch({ executablePath: process.env.HOME + '/.cache/ms-playwright/chromium-1234/chrome-linux64/chrome', args: ['--autoplay-policy=no-user-gesture-required'] });
const page = await (await browser.newContext({ locale: 'fr-FR', viewport: { width: 1280, height: 800 } })).newPage();
const done = [];
const t0 = Date.now();
page.on('requestfinished', (r) => { if (r.url().includes('/__mock/hls/')) done.push(`${((Date.now() - t0) / 1000).toFixed(0)}s:${r.url().split('/__mock/hls/')[1].replace('/seg_', ':').replace('.ts', '')}`); });
await page.goto(`${BASE}/watch/movie/${MOVIE}`);
await page.locator('video').first().waitFor({ timeout: 30000 });
const samples = [];
for (let i = 0; i < Number(SECONDS) / 4; i++) {
  await page.waitForTimeout(4000);
  samples.push(await page.evaluate(() => { const v = document.querySelector('video'); return `${v.currentTime.toFixed(1)}/${v.videoHeight}p`; }));
}
console.log('lecture toutes les 4 s :', samples.join(' '));
console.log('fichiers :', done.join(' '));
await browser.close();
