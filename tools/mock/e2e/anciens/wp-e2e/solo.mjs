// Même réseau dégradé, lecture en solo (sans salon) : la vidéo avance-t-elle ?
import { chromium } from '/tmp/pw/node_modules/playwright-core/index.mjs';
const [LATENCY, KBPS] = process.argv.slice(2).map(Number);
const browser = await chromium.launch({ executablePath: `${process.env.HOME}/.cache/ms-playwright/chromium-1234/chrome-linux64/chrome`, args: ['--autoplay-policy=no-user-gesture-required'] });
const context = await browser.newContext({ locale: 'fr-FR', viewport: { width: 1280, height: 800 } });
const page = await context.newPage();
await page.goto('http://127.0.0.1:3100/');
await page.evaluate(() => import('/src/pages/Watch/WatchMovie.tsx').catch(() => import('/src/components/HLSPlayer.tsx')));
const cdp = await context.newCDPSession(page);
await cdp.send('Network.enable');
await cdp.send('Network.emulateNetworkConditions', { offline: false, latency: LATENCY, downloadThroughput: KBPS * 125, uploadThroughput: KBPS * 125 });
await page.goto('http://127.0.0.1:3100/watch/movie/1001', { timeout: 120000 });
await page.waitForSelector('video', { timeout: 120000 });
await page.evaluate(() => { const v = document.querySelector('video'); v.currentTime = 0; v.play(); });
const start = Date.now();
for (let i = 1; i <= 8; i++) {
  await page.waitForTimeout(4000);
  const s = await page.evaluate(() => { const v = document.querySelector('video'); return { t: v.currentTime.toFixed(1), paused: v.paused, rs: v.readyState }; });
  console.log(`${((Date.now() - start) / 1000).toFixed(0)} s écoulées : vidéo à ${s.t} s (readyState ${s.rs}${s.paused ? ', en pause' : ''})`);
}
await browser.close();
