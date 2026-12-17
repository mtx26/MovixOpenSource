// Watch party de bout en bout, serveur en données fictives lancé : un hôte et
// un invité dans deux navigateurs. L'hôte passe à l'épisode suivant (MP4), puis
// à un film en HLS ; l'invité doit suivre, vidéo chargée, sans jamais devenir hôte.
//   node tools/mock/watchparty.e2e.mjs [adresse] [--mobile]
// --mobile : hôte au format iPhone (contrôles au toucher, menu « … »).
// Playwright n'est pas une dépendance du dépôt : `playwright-core` suffit avec
// un Chrome ou Edge installé (variable BROWSER sinon), `playwright` avec le sien.
import { existsSync, mkdirSync } from 'node:fs';
import { createRequire } from 'node:module';
import os from 'node:os';
import path from 'node:path';

const require = createRequire(import.meta.url);
const loadPlaywright = () => {
  for (const name of ['playwright', 'playwright-core']) {
    try {
      return require(name);
    } catch {
      // Paquet suivant.
    }
  }
  console.error('Playwright introuvable : npm install --no-save playwright-core (voir tools/mock/README.md).');
  process.exit(2);
};
const BROWSERS = [
  process.env.BROWSER,
  'C:/Program Files/Google/Chrome/Application/chrome.exe',
  'C:/Program Files (x86)/Google/Chrome/Application/chrome.exe',
  'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe',
  'C:/Program Files/Microsoft/Edge/Application/msedge.exe',
  '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
  '/usr/bin/google-chrome',
  '/usr/bin/chromium',
  '/usr/bin/microsoft-edge',
];
const IPHONE = { viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true };
const DESKTOP = { viewport: { width: 1280, height: 800 } };

const args = process.argv.slice(2);
const BASE = (args.find((arg) => !arg.startsWith('--')) || 'http://localhost:3000').replace(/\/$/, '');
const MOBILE = args.includes('--mobile');
const SHOTS = process.env.SMOKE_SHOTS || path.join(os.tmpdir(), 'movix-watchparty-e2e');
mkdirSync(SHOTS, { recursive: true });

const browser = await loadPlaywright().chromium.launch({
  // Sans Chrome trouvé, Playwright prend le sien (paquet `playwright`).
  executablePath: BROWSERS.find((candidate) => candidate && existsSync(candidate)),
  // La vidéo de test démarre seule, comme sur un iPhone (vidéo muette).
  args: ['--autoplay-policy=no-user-gesture-required'],
});
const errors = [];
const step = (message, data) => console.log(`✔ ${message}`, data ? JSON.stringify(data) : '');

async function open(name, device) {
  const page = await (await browser.newContext({ locale: 'fr-FR', ...device })).newPage();
  page.on('pageerror', (error) => errors.push(`[${name}] ${error.message}`));
  page.name = name;
  return page;
}

// Marqueurs du salon posés par la page : titre, saison, épisode, participants.
const partyState = (page) => page.evaluate(() => {
  const data = document.querySelector('[data-premid-party-context]')?.dataset;
  return data && {
    title: data.premidPartyTitle,
    season: data.premidPartySeason,
    episode: data.premidPartyEpisode,
    participants: data.premidPartyParticipants,
  };
});
const waitParty = (page, key, value, timeout = 30000) => page.waitForFunction(
  ([k, v]) => document.querySelector('[data-premid-party-context]')?.dataset[k] === v, [key, value], { timeout },
);

// La vidéo de l'invité est chargée dans le bon format (HLS : flux `blob:` de
// hls.js) et, si le salon joue, elle avance.
async function guestVideo(format) {
  await guest.waitForFunction(() => (document.querySelector('video')?.readyState ?? 0) >= 2, null, { timeout: 60000 });
  const state = () => guest.evaluate(() => {
    const video = document.querySelector('video');
    return { hls: video.currentSrc.startsWith('blob:'), paused: video.paused, time: video.currentTime };
  });
  const before = await state();
  if (before.hls !== (format === 'HLS')) throw new Error(`vidéo de l'invité en ${before.hls ? 'HLS' : 'MP4'}, ${format} attendu`);
  if (!before.paused) {
    await guest.waitForTimeout(2000);
    if ((await state()).time <= before.time) throw new Error('la vidéo de l\'invité n\'avance pas');
  }
  return { format, paused: before.paused };
}

const host = await open('hôte', MOBILE ? IPHONE : DESKTOP);
const guest = await open('invité', DESKTOP);
// Au doigt, un toucher sur la vidéo affiche les contrôles ; à la souris, un survol.
const press = (locator) => (MOBILE ? locator.tap({ timeout: 15000 }) : locator.click({ timeout: 15000 }));
async function showControls() {
  await host.locator('video').first().waitFor({ timeout: 30000 });
  if (MOBILE) await host.locator('video').first().tap({ force: true });
  else for (const [x, y] of [[600, 380], [640, 420]]) await host.mouse.move(x, y);
}

try {
  // 1. L'hôte crée un salon depuis l'épisode 1, avec le bouton du lecteur.
  await host.goto(`${BASE}/watch/tv/2001/s/1/e/1`);
  await host.waitForTimeout(2000);
  await showControls();
  const direct = host.locator('button[aria-label="Watch Party"]').first();
  if (await direct.isVisible()) await press(direct);
  else {
    await press(host.locator('button[aria-label="Plus d\'options"]').first());
    await press(host.getByText('Watch Party', { exact: true }).first());
  }
  await host.waitForURL('**/watchparty/create');
  await host.fill('input[placeholder="Comment voulez-vous être appelé ?"]', 'Hôte');
  await host.click('button[type="submit"]');
  await host.waitForURL('**/watchparty/room/**');
  const roomUrl = host.url();
  const code = (await host.locator('span.font-mono').first().textContent()).trim();
  step('salon créé depuis S1E1', { code });

  // 2. L'invité rejoint avec le code.
  await guest.goto(`${BASE}/watchparty/join/${code}`);
  await guest.fill('input[placeholder="Entrez votre pseudo"]', 'Invité');
  await guest.click('button[type="submit"]');
  await guest.waitForURL('**/watchparty/room/**');
  await waitParty(guest, 'premidPartyParticipants', '2');
  step('invité dans le salon', await partyState(guest));

  // 3. Épisode suivant (#28) avec le bouton du lecteur.
  await host.waitForTimeout(2000);
  await showControls();
  await press(host.getByText('S1:02', { exact: true }));
  await host.waitForURL('**/watch/tv/2001/s/1/e/2');
  await host.waitForURL(roomUrl, { timeout: 60000 });
  step('hôte allé chercher S1E2 puis revenu seul au salon');
  await waitParty(guest, 'premidPartyEpisode', '2');
  step('invité passé à S1E2', { ...await partyState(guest), video: await guestVideo('MP4') });

  // 4. Autre contenu (#29) : un film en HLS, depuis les paramètres du salon.
  await host.click('button[title="Paramètres"]');
  await host.getByText('Changer le contenu', { exact: true }).click({ timeout: 10000 });
  await host.fill('input[placeholder="Rechercher un film ou une série..."]', 'Royaume du bout');
  await host.getByText('Le Royaume du bout du monde').first().click({ timeout: 15000 });
  await host.waitForURL('**/watch/movie/1002');
  await host.waitForURL(roomUrl, { timeout: 60000 });
  await waitParty(guest, 'premidPartyTitle', 'Le Royaume du bout du monde');
  step('invité passé au film', { ...await partyState(guest), video: await guestVideo('HLS') });

  // 5. Pendant les allers-retours, l'invité ne voit que le choix en cours.
  const chat = await guest.locator('text=/a quitté|a rejoint|maintenant l\'hôte|choisit le prochain/').allTextContents();
  const afterJoin = chat.slice(chat.findIndex((text) => text.includes('choisit le prochain')));
  if (afterJoin.some((text) => !text.includes('choisit le prochain'))) {
    throw new Error(`messages inattendus chez l'invité : ${JSON.stringify(afterJoin)}`);
  }
  step('aucun départ, retour ni invité promu annoncé pendant les changements');

  // 6. « Retour » ne relance pas le film en solo.
  await host.goBack();
  await host.waitForTimeout(1500);
  if (host.url().includes('/watch/')) throw new Error(`Retour a relancé une page de lecture : ${host.url()}`);
  step('Retour ne ramène pas sur la page de lecture');
} catch (error) {
  for (const page of [host, guest]) await page.screenshot({ path: path.join(SHOTS, `${page.name}.png`) }).catch(() => {});
  console.error(`✖ ${error.message.split('\n')[0]}\n  hôte : ${host.url()}\n  invité : ${guest.url()}\n  captures : ${SHOTS}`);
  process.exitCode = 1;
} finally {
  if (errors.length) {
    console.error('Exceptions JS :', errors);
    process.exitCode = 1;
  }
  await browser.close();
}
