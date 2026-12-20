// Lecture d'un film HLS du mock : MSE (blob:), avance, segments demandés.
import { chromium } from '/tmp/pw/node_modules/playwright-core/index.mjs';
const BASE = process.argv[2] || 'http://localhost:3200';
const MOVIE = process.argv[3] || '1002';
const browser = await chromium.launch({ executablePath: process.env.HOME + '/.cache/ms-playwright/chromium-1234/chrome-linux64/chrome', args: ['--autoplay-policy=no-user-gesture-required'] });
const page = await (await browser.newContext({ locale: 'fr-FR', viewport: { width: 1280, height: 800 } })).newPage();
const errors = []; const hls = [];
page.on('pageerror', (e) => errors.push(e.message));
page.on('requestfinished', (r) => { if (r.url().includes('/__mock/hls/')) hls.push(r.url().split('/__mock/hls/')[1]); });
await page.goto(`${BASE}/watch/movie/${MOVIE}`);
await page.locator('video').first().waitFor({ timeout: 30000 });
await page.waitForFunction(() => (document.querySelector('video')?.currentTime ?? 0) > 3, null, { timeout: 30000 });
const t1 = await page.evaluate(() => document.querySelector('video').currentTime);
await page.waitForTimeout(2000);
const info = await page.evaluate(() => { const v = document.querySelector('video'); return { src: v.currentSrc.slice(0, 5), t: v.currentTime, w: v.videoWidth, h: v.videoHeight, paused: v.paused }; });
console.log(JSON.stringify({ t1, ...info, requests: hls.slice(-6), count: hls.length, errors }));
await browser.close();
