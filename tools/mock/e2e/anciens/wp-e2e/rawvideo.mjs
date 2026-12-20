// Capacité du réseau seul : une balise <video> nue lit le clip de test sous le même réseau dégradé.
import { chromium } from '/tmp/pw/node_modules/playwright-core/index.mjs';
const [LATENCY, KBPS, SEEK_EVERY] = process.argv.slice(2).map(Number);
const browser = await chromium.launch({ executablePath: `${process.env.HOME}/.cache/ms-playwright/chromium-1234/chrome-linux64/chrome`, args: ['--autoplay-policy=no-user-gesture-required'] });
const context = await browser.newContext();
const page = await context.newPage();
await page.goto('http://127.0.0.1:3100/tools/mock/media/big-buck-bunny-360p-2min.mp4?warm');
await page.goto('about:blank');
const cdp = await context.newCDPSession(page);
await cdp.send('Network.enable');
await cdp.send('Network.setCacheDisabled', { cacheDisabled: true });
await cdp.send('Network.emulateNetworkConditions', { offline: false, latency: LATENCY, downloadThroughput: KBPS * 125, uploadThroughput: KBPS * 125 });
await page.goto('http://127.0.0.1:3100/__mock/none').catch(() => {});
await page.setContent(`<video id=v muted playsinline src="http://127.0.0.1:3100/tools/mock/media/big-buck-bunny-360p-2min.mp4?r=${Date.now()}"></video>`);
await page.evaluate(() => { document.getElementById('v').play().catch(() => {}); });
const start = Date.now();
let wall = 0;
for (let i = 1; i <= Number(process.env.STEPS || 10); i++) {
  await page.waitForTimeout(3000);
  wall += 3;
  // Option : simuler le salon qui recale toutes les SEEK_EVERY s sur « temps écoulé ».
  if (SEEK_EVERY && wall % SEEK_EVERY === 0) await page.evaluate((w) => { document.getElementById('v').currentTime = w; }, wall);
  const s = await page.evaluate(() => { const v = document.getElementById('v'); const b = v.buffered; return { t: v.currentTime.toFixed(1), rs: v.readyState + ' tampon ' + (b.length ? b.start(0).toFixed(0) + '-' + b.end(b.length - 1).toFixed(0) : 'vide') }; });
  console.log(`${((Date.now() - start) / 1000).toFixed(0).padStart(2)} s écoulées : vidéo à ${s.t.padStart(5)} s (readyState ${s.rs})`);
}
await browser.close();
