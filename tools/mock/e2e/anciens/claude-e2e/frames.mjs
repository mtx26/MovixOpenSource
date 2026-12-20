import { chromium } from '/tmp/pw/node_modules/playwright-core/index.mjs';
const [BASE, MOVIE] = process.argv.slice(2);
const browser = await chromium.launch({ executablePath: process.env.HOME + '/.cache/ms-playwright/chromium-1234/chrome-linux64/chrome', args: ['--autoplay-policy=no-user-gesture-required'] });
const page = await (await browser.newContext({ viewport: { width: 1280, height: 800 } })).newPage();
await page.goto(`${BASE}/watch/movie/${MOVIE}`);
await page.waitForFunction(() => (document.querySelector('video')?.currentTime ?? 0) > 1, null, { timeout: 30000 });
const out = [];
for (let i = 0; i < 4; i++) { await page.waitForTimeout(3000); out.push(await page.evaluate(() => { const q = document.querySelector('video').getVideoPlaybackQuality(); return `${q.droppedVideoFrames}/${q.totalVideoFrames}`; })); }
console.log(MOVIE, 'perdues/total toutes les 3 s :', out.join(' '));
await browser.close();
