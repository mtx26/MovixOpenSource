// Vérification de bout en bout, serveur en données fictives déjà lancé :
// un hôte et un invité dans deux navigateurs, épisode suivant puis autre film.
import { mkdirSync } from 'node:fs';
import { chromium } from '/tmp/pw/node_modules/playwright-core/index.mjs';

const BASE = process.argv[2] || 'http://127.0.0.1:3100';
const SHOTS = '/tmp/wp-e2e/shots';
mkdirSync(SHOTS, { recursive: true });
const browser = await chromium.launch({
  executablePath: `${process.env.HOME}/.cache/ms-playwright/chromium-1234/chrome-linux64/chrome`,
  args: ['--autoplay-policy=no-user-gesture-required'],
});
const errors = [];
const step = (message, data = '') => console.log(`✔ ${message}`, data && JSON.stringify(data));

async function newPage(name) {
  const context = await browser.newContext({ locale: 'fr-FR', viewport: { width: 1280, height: 800 } });
  const page = await context.newPage();
  page.on('pageerror', (error) => errors.push(`[${name}] ${error.message}`));
  page.name = name;
  return page;
}

const party = (page) => page.locator('[data-premid-party-context]').evaluate((el) => ({
  title: el.dataset.premidPartyTitle,
  season: el.dataset.premidPartySeason,
  episode: el.dataset.premidPartyEpisode,
  participants: el.dataset.premidPartyParticipants,
}));
const waitParty = (page, key, value, timeout = 20000) => page.waitForFunction(
  ([k, v]) => document.querySelector('[data-premid-party-context]')?.dataset[k] === v, [key, value], { timeout },
);
const showControls = async (page) => {
  for (const [x, y] of [[600, 380], [640, 420], [660, 400]]) await page.mouse.move(x, y);
};

const host = await newPage('hôte');
const guest = await newPage('invité');
try {
  // 1. L'hôte crée un salon depuis l'épisode 1.
  await host.goto(`${BASE}/watch/tv/2001/s/1/e/1`);
  await host.waitForSelector('video', { timeout: 30000 });
  await showControls(host);
  await host.locator('button[aria-label="Watch Party"]').first().click({ timeout: 15000 });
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
  step('invité dans le salon', await party(guest));

  // 3. #28 : l'hôte passe à l'épisode suivant avec le bouton du lecteur.
  await host.waitForSelector('video', { timeout: 30000 });
  await showControls(host);
  await host.getByText('S1:02', { exact: true }).click({ timeout: 20000 });
  await host.waitForURL('**/watch/tv/2001/s/1/e/2', { timeout: 15000 });
  step('hôte sur la page de lecture de S1E2');
  await host.waitForURL(roomUrl, { timeout: 60000 });
  step('hôte revenu tout seul au salon');
  await waitParty(guest, 'premidPartyEpisode', '2');
  step('invité passé à S1E2', await party(guest));
  await guest.waitForTimeout(1500);
  await guest.screenshot({ path: `${SHOTS}/invite-apres-episode-suivant.png` });
  await host.waitForTimeout(1500);
  await showControls(host);
  await host.screenshot({ path: `${SHOTS}/hote-apres-episode-suivant.png` });
  await guest.getByText('L\'hôte choisit le prochain contenu…').first().waitFor({ timeout: 5000 });
  step('message vu par l’invité : « L’hôte choisit le prochain contenu… »');
  await waitParty(host, 'premidPartyEpisode', '2');
  step('hôte lui aussi sur S1E2, et toujours hôte', { participants: (await party(host)).participants });

  // 4. #29 : l'hôte change de contenu pour un film.
  await host.click('button[title="Paramètres"]');
  await host.getByText('Changer le contenu', { exact: true }).click({ timeout: 10000 });
  await host.fill('input[placeholder="Rechercher un film ou une série..."]', 'Racines');
  await host.getByText('Les Racines du silence').first().click({ timeout: 15000 });
  await host.waitForURL('**/watch/movie/1001', { timeout: 15000 });
  step('hôte sur la page de lecture du film');
  await host.waitForURL(roomUrl, { timeout: 60000 });
  await waitParty(guest, 'premidPartyTitle', 'Les Racines du silence');
  step('invité passé au film', await party(guest));
  await guest.waitForTimeout(1500);
  await guest.screenshot({ path: `${SHOTS}/invite-apres-film.png` });

  const promoted = await guest.getByText('est maintenant l\'hôte').count();
  if (promoted) throw new Error('un invité a été promu hôte pendant l’absence de l’hôte');
  step('aucun invité promu pendant les allers-retours de l’hôte');

  // 5. « Retour » ne relance pas le film en solo.
  await host.goBack();
  await host.waitForTimeout(1500);
  if (host.url().includes('/watch/')) throw new Error(`Retour a relancé une page de lecture : ${host.url()}`);
  step('Retour ne ramène pas sur la page de lecture', { url: host.url() });
} catch (error) {
  for (const page of [host, guest]) await page.screenshot({ path: `${SHOTS}/${page.name}.png` }).catch(() => {});
  console.error(`✖ ${error.message.split('\n')[0]}\n  hôte : ${host.url()}\n  invité : ${guest.url()}\n  captures : ${SHOTS}`);
  process.exitCode = 1;
} finally {
  if (errors.length) console.log('Exceptions JS :', errors);
  await browser.close();
}
