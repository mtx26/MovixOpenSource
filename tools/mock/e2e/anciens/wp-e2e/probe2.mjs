import { chromium } from '/tmp/pw/node_modules/playwright-core/index.mjs';
const browser = await chromium.launch({ executablePath: `${process.env.HOME}/.cache/ms-playwright/chromium-1234/chrome-linux64/chrome`, args: ['--autoplay-policy=no-user-gesture-required'] });
const ctx = await browser.newContext({ locale: 'fr-FR', viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true });
const page = await ctx.newPage();
await page.goto('http://127.0.0.1:3100/watch/tv/2001/s/1/e/1');
await page.waitForTimeout(6000);
await page.locator('video').first().tap({ force: true });
const more = page.locator('button[aria-label*="plus" i], button[aria-label*="more" i], button[title*="plus" i]');
console.log('boutons « … » :', await more.count(), JSON.stringify(await more.evaluateAll((els) => els.map((e) => e.getAttribute('aria-label') || e.getAttribute('title')))));
await more.first().tap();
await page.waitForTimeout(800);
const info = await page.evaluate(() => [...document.querySelectorAll('[aria-label="Watch Party"], [title*="Watch" i], button')].filter((el) => /watch ?party/i.test(el.getAttribute('aria-label') || el.getAttribute('title') || el.textContent || '')).map((el) => {
  const r = el.getBoundingClientRect(); const cs = getComputedStyle(el);
  return { aria: el.getAttribute('aria-label'), text: (el.textContent || '').trim().slice(0, 30), rect: [r.x, r.y, r.width, r.height].map(Math.round), display: cs.display, vis: cs.visibility, op: cs.opacity };
}));
console.log(JSON.stringify(info));
await page.screenshot({ path: '/tmp/wp-e2e/probe2.png' });
await browser.close();
