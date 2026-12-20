// Changement de contenu : l'hôte passe à l'épisode suivant (MP4), puis à un film
// en HLS ; l'invité suit, vidéo chargée, sans jamais devenir hôte.
import { createRoom, fr, joinRoom, openSettings, settled, sleep, spread } from '../lib.mjs';

// Après un changement, chacun recharge sa vidéo puis le salon le recale : 1,5 s
// couvre ce recalage.
const CHANGE_GAP_MAX = 1.5;

const reached = (promise) => promise.then(() => true, () => false);

// Marqueurs du salon posés par la page : titre, saison, épisode, participants.
const partyState = (p) => p.page.evaluate(() => {
  const data = document.querySelector('[data-premid-party-context]')?.dataset;
  return data && {
    title: data.premidPartyTitle,
    season: data.premidPartySeason,
    episode: data.premidPartyEpisode,
    participants: data.premidPartyParticipants,
  };
});
const waitParty = (p, key, value, timeout = 30_000) => reached(p.page.waitForFunction(
  ([k, v]) => document.querySelector('[data-premid-party-context]')?.dataset[k] === v, [key, value], { timeout },
));

// La vidéo de l'invité est chargée dans le bon format (HLS : flux `blob:` de
// hls.js) et, si le salon joue, elle avance.
async function guestVideo(ctx, guest, format) {
  await guest.ready();
  const state = () => guest.page.evaluate(() => {
    const video = document.querySelector('video');
    return { hls: video.currentSrc.startsWith('blob:'), paused: video.paused, time: video.currentTime };
  });
  const before = await state();
  ctx.check(before.hls === (format === 'HLS'), `vidéo de l'invité en ${format} (${before.hls ? 'HLS' : 'MP4'} lu)`);
  if (before.paused) return;
  await sleep(2000);
  ctx.check((await state()).time > before.time, 'la vidéo de l\'invité avance');
}

async function together(ctx, people, label) {
  const close = (all) => all.every(Boolean) && spread(all) < CHANGE_GAP_MAX;
  const all = await settled(people, close, 20_000);
  ctx.check(close(all), `${label} : hôte et invité à moins de ${fr(CHANGE_GAP_MAX)} s (écart ${spread(all).toFixed(2)} s)`);
}

const contentChange = (name, device, description) => ({
  name,
  description,
  async run(ctx) {
    const host = await ctx.participant('Hôte', { device });
    const guest = await ctx.participant('Invité');

    // 1. L'hôte crée un salon depuis l'épisode 1, avec le bouton du lecteur ; il joue.
    const { code, url: roomUrl } = await createRoom(host, { path: '/watch/tv/2001/s/1/e/1', paused: false });

    // 2. L'invité rejoint avec le code.
    await joinRoom(guest, code);
    if (!ctx.check(await waitParty(guest, 'premidPartyParticipants', '2'), `invité dans le salon ${code}`)) return;

    // 3. Épisode suivant avec le bouton du lecteur.
    await sleep(2000);
    await host.pressControl(host.page.getByText('S1:02', { exact: true }));
    const back = await reached((async () => {
      await host.page.waitForURL('**/watch/tv/2001/s/1/e/2');
      await host.page.waitForURL(roomUrl, { timeout: 60_000 });
    })());
    if (!ctx.check(back, 'hôte allé chercher S1E2 puis revenu seul au salon')) return;
    const episode = await waitParty(guest, 'premidPartyEpisode', '2');
    if (!ctx.check(episode, `invité passé à S1E2 ${JSON.stringify(await partyState(guest))}`)) return;
    await guestVideo(ctx, guest, 'MP4');
    await together(ctx, [host, guest], 'S1E2');

    // 4. Autre contenu : un film en HLS, depuis les paramètres du salon.
    const panel = await openSettings(host);
    await panel.getByText('Changer le contenu', { exact: true }).click({ timeout: 10_000 });
    await host.page.fill('input[placeholder="Rechercher un film ou une série..."]', 'Royaume du bout');
    await host.page.getByText('Le Royaume du bout du monde').first().click({ timeout: 15_000 });
    const backFromMovie = await reached((async () => {
      await host.page.waitForURL('**/watch/movie/1002');
      await host.page.waitForURL(roomUrl, { timeout: 60_000 });
    })());
    if (!ctx.check(backFromMovie, 'hôte allé chercher le film puis revenu seul au salon')) return;
    const movie = await waitParty(guest, 'premidPartyTitle', 'Le Royaume du bout du monde');
    if (!ctx.check(movie, `invité passé au film ${JSON.stringify(await partyState(guest))}`)) return;
    await guestVideo(ctx, guest, 'HLS');
    await together(ctx, [host, guest], 'film');

    // 5. Pendant les allers-retours, l'invité ne voit que le choix en cours.
    const lines = await guest.page.locator('text=/a quitté|a rejoint|maintenant l\'hôte|choisit le prochain/').allTextContents();
    const afterJoin = lines.slice(lines.findIndex((text) => text.includes('choisit le prochain')));
    const unexpected = afterJoin.filter((text) => !text.includes('choisit le prochain'));
    ctx.check(!unexpected.length, `aucun départ, retour ni invité promu annoncé pendant les changements ${unexpected.length ? JSON.stringify(unexpected) : ''}`);

    // 6. « Retour » ne relance pas le film en solo.
    await host.page.goBack();
    await sleep(1500);
    ctx.check(!host.page.url().includes('/watch/'), `Retour ne ramène pas sur la page de lecture (${host.page.url()})`);
  },
});

export default [
  contentChange('changement-contenu', 'desktop', 'Hôte sur ordinateur : épisode suivant (MP4) puis film HLS ; l\'invité suit, vidéo chargée, à 1,5 s près, sans annonce parasite ; Retour ne relance pas la lecture'),
  contentChange('changement-contenu-mobile', 'iphone', 'Même parcours, hôte au format iPhone (contrôles au toucher, menu « … »)'),
];
