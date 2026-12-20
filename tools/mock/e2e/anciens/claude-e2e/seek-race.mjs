// Synchro : l'hôte fait une série de sauts. Les commandes du worker arrivent à la page avec
// 150 ms de retard (machine lente simulée) : une commande de placement calculée pendant un
// saut arrive alors après sa fin. On compte les fois où l'hôte est ramené à l'ancienne position.
//   node seek-race.mjs <adresse>
import { chromium } from '/tmp/pw/node_modules/playwright-core/index.mjs';

const [BASE] = process.argv.slice(2);
const t0 = Date.now();
const log = (who, text) => console.log(`${((Date.now() - t0) / 1000).toFixed(1).padStart(6)}s [${who}] ${text}`);
const browser = await chromium.launch({
  executablePath: `${process.env.HOME}/.cache/ms-playwright/chromium-1234/chrome-linux64/chrome`,
  args: ['--autoplay-policy=no-user-gesture-required'],
});
const open = async (name, slowCommands) => {
  const context = await browser.newContext({ locale: 'fr-FR', viewport: { width: 1280, height: 800 } });
  if (slowCommands) await context.addInitScript(() => {
    const NativeWorker = window.Worker;
    window.Worker = class extends NativeWorker {
      addEventListener(type, listener, ...rest) {
        if (type !== 'message') return super.addEventListener(type, listener, ...rest);
        return super.addEventListener(type, (event) => {
          if (event.data?.type === 'command') setTimeout(() => listener(event), 150);
          else listener(event);
        }, ...rest);
      }
    };
  });
  return { name, page: await context.newPage() };
};
const host = await open('Hôte', true);
const paul = await open('Paul', false);
const wait = (ms) => host.page.waitForTimeout(ms);

await host.page.goto(`${BASE}/watch/movie/${process.env.MOVIE || 1002}`);
await host.page.waitForSelector('video', { timeout: 60000 });
for (const [x, y] of [[600, 380], [640, 420]]) await host.page.mouse.move(x, y);
await host.page.locator('button[aria-label="Watch Party"]').first().click({ timeout: 15000 });
await host.page.fill('input[placeholder="Comment voulez-vous être appelé ?"]', 'Hôte');
await host.page.click('button[type="submit"]');
await host.page.waitForURL('**/watchparty/room/**');
const code = (await host.page.locator('span.font-mono').first().textContent()).trim();
if ((process.env.MODE || 'lossless') === 'lossless') {
  await host.page.click('button[title="Paramètres"]');
  await host.page.getByText('Synchro', { exact: true }).first().click({ timeout: 5000 });
  await host.page.keyboard.press('Escape');
}
await wait(3000);
await host.page.evaluate(() => document.querySelector('video').pause());
await wait(1500);
await paul.page.goto(`${BASE}/watchparty/join/${code}`);
await paul.page.fill('input[placeholder="Entrez votre pseudo"]', 'Paul');
await paul.page.click('button[type="submit"]');
await paul.page.waitForURL('**/watchparty/room/**', { timeout: 60000 });
await paul.page.waitForSelector('video', { timeout: 60000 });
await wait(4000);
await host.page.evaluate(() => document.querySelector('video').play().catch(() => {}));
await wait(6000);

// Chaque saut : on note toute position revenue près de l'ancienne dans les 2 s qui suivent.
const SEEKS = Number(process.env.SEEKS || 16);
let yanks = 0;
for (let i = 0; i < SEEKS; i += 1) {
  const result = await host.page.evaluate(async (target) => {
    const video = document.querySelector('video');
    const from = video.currentTime;
    const seen = [];
    video.currentTime = target;
    const end = performance.now() + 2000;
    while (performance.now() < end) {
      await new Promise((r) => setTimeout(r, 20));
      // Revenu à moins de 5 s de l'ancienne position (qui a continué d'avancer).
      if (Math.abs(video.currentTime - from) < 5 && Math.abs(video.currentTime - target) > 5) seen.push(+video.currentTime.toFixed(2));
    }
    return { from: +from.toFixed(2), target, back: seen.slice(0, 3), end: +video.currentTime.toFixed(2) };
  }, i % 2 === 0 ? 70 + i : 10 + i);
  if (result.back.length) yanks += 1;
  log('saut', `${result.from} → ${result.target} ; ramené en arrière : ${result.back.length ? result.back.join(', ') : 'non'} ; fin ${result.end}`);
  await wait(1500 + (i * 137) % 250);
}
const [h, p] = await Promise.all([host, paul].map(({ page }) => page.evaluate(() => +document.querySelector('video').currentTime.toFixed(2))));
log('résultat', `${yanks} saut(s) sur ${SEEKS} où l'hôte a été ramené à l'ancienne position ; fin : hôte ${h} · Paul ${p}`);
await browser.close();
