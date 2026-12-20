// Invité headless qui reste dans un salon et journalise ce qu'il reçoit.
import { mkdirSync } from 'node:fs';
import { chromium } from '/tmp/pw/node_modules/playwright-core/index.mjs';

const [BASE, CODE, MINUTES = '30'] = process.argv.slice(2);
const SHOTS = '/tmp/wp-e2e/guest-shots';
mkdirSync(SHOTS, { recursive: true });
const log = (...a) => console.log(new Date().toLocaleTimeString('fr-FR'), ...a);

const browser = await chromium.launch({
  executablePath: `${process.env.HOME}/.cache/ms-playwright/chromium-1234/chrome-linux64/chrome`,
  args: ['--autoplay-policy=no-user-gesture-required'],
});
const page = await (await browser.newContext({ locale: 'fr-FR', viewport: { width: 1280, height: 800 } })).newPage();
page.on('pageerror', (e) => log('ERREUR page:', e.message));

await page.goto(`${BASE}/watchparty/join/${CODE}`);
await page.fill('input[placeholder="Entrez votre pseudo"]', 'Invité Claude');
await page.click('button[type="submit"]');
await page.waitForSelector('[data-premid-party-context]', { state: 'attached', timeout: 20000 });
log('rejoint le salon', page.url());

const state = () => page.evaluate(() => {
  const d = document.querySelector('[data-premid-party-context]')?.dataset ?? {};
  const body = document.body.innerText;
  return {
    url: location.pathname,
    titre: d.premidPartyTitle, saison: d.premidPartySeason, episode: d.premidPartyEpisode,
    participants: d.premidPartyParticipants,
    invitePromu: /Invité Claude.{0,40}est maintenant l'hôte/.test(body),
  };
});

let last = '';
let lastChat = '';
let shot = 0;
const end = Date.now() + Number(MINUTES) * 60_000;
while (Date.now() < end) {
  const s = await state().catch((e) => ({ erreur: e.message }));
  const key = JSON.stringify(s);
  if (key !== last) {
    last = key;
    log('état', key);
    await page.screenshot({ path: `${SHOTS}/${String(++shot).padStart(2, '0')}.png` }).catch(() => {});
  }
  const chat = await page.locator('text=/choisit le prochain contenu|maintenant l\'hôte|a quitté|a rejoint/').allTextContents().catch(() => []);
  const chatKey = JSON.stringify([...new Set(chat)]);
  if (chat.length && chatKey !== lastChat) { lastChat = chatKey; log('chat', chatKey); }
  await page.waitForTimeout(2000);
}
await browser.close();
