// Gestes du salon, Paul sur réseau lent : pause perso et « Rejoindre » en Fluide,
// arrivée et gestes signés en démocratie, geste croisé, tableau des écarts en Synchro.
import path from 'node:path';
import { bothFormats, chat, closeSettings, fr, hostAndGuest, openSettings, positions, sampler, setControl, settled, sleep, until } from '../lib.mjs';

// Zone morte de Fluide (0,5 s) plus une marge : « Rejoindre » ramène Paul dedans.
const REJOIN_GAP_MAX = 0.6;
// Vidéos en pause : aucun décalage de mesure, la même image est attendue.
const SAME_FRAME = 0.1;
// Geste croisé : la lecture l'emporte et Paul reste jusqu'à 1 s derrière elle,
// tout au long de l'observation.
const CROSSED_GAP_MAX = 1;
const CROSSED_WATCH_MS = 5000;
// Paul met en pause 0,3 s après la relance, sans l'avoir encore reçue.
const CROSSED_DELAY_MS = 300;
// Le serveur refuse le geste d'un autre qui lui parvient moins d'1 s après un
// geste accepté ; la pause de Paul met jusqu'à 0,5 s à l'atteindre (réseau lent).
// Partie plus de 0,5 s après la relance, elle pourrait ne plus être croisée.
const CROSSED_MAX_MS = 500;
// Saut en démocratie : chacun se pose à moins d'1 s de la cible.
const SEEK_TO = 60;
const SEEK_TOLERANCE = 1;
// Gestes signés dans le chat (le serveur écrit « Paul a relancé la lecture »…).
const SIGNED_BY_PAUL = /Paul a (relancé|mis en pause|sauté)/;

const gap = (a, b) => (a && b ? Math.abs(a.t - b.t).toFixed(2) : '?');
const playState = (x) => (x ? `${x.t} s ${x.paused ? 'en pause' : 'en lecture'}` : 'sans vidéo');

// Hôte sur le réseau rapide, Paul sur le lent, salon en pause. La démocratie
// n'est activée qu'une fois Paul calé : l'arrivée en démocratie a son propre
// scénario. Un salon relancé sans geste ôterait son sens au geste testé : échec.
async function room(ctx, { control = 'host', ...options }) {
  const host = await ctx.participant('Hôte');
  const paul = await ctx.participant('Paul', { net: 'slow' });
  await hostAndGuest(host, paul, options);
  if (control !== 'host') {
    await setControl(host, control);
    host.log('démocratie activée, Paul déjà calé');
  }
  const [h, p] = await positions([host, paul]);
  if (!(h?.paused && p?.paused)) throw new Error(`salon relancé sans geste avant le test (hôte ${playState(h)}, Paul ${playState(p)})`);
  return { host, paul };
}

// Un arrivant n'envoie aucun geste avant d'être calé sur le salon : le démarrage
// de son lecteur ne compte pas, même quand il a le droit d'agir.
const arriveeDemocratie = (format, movie) => ({
  name: `arrivee-democratie-${format}`,
  description: `Démocratie, ${format.toUpperCase()} : l'arrivée de Paul (réseau lent) dans le salon en pause n'envoie aucun geste ; le salon reste en pause`,
  async run(ctx) {
    const host = await ctx.participant('Hôte');
    const paul = await ctx.participant('Paul', { net: 'slow' });
    await hostAndGuest(host, paul, { movie, control: 'democratic' });
    const [h, p] = await positions([host, paul]);
    ctx.check(h?.paused && p?.paused, `le salon reste en pause (hôte ${playState(h)}, Paul ${playState(p)})`);
    const signed = await chat(host, SIGNED_BY_PAUL);
    ctx.check(!signed.length, `aucun geste de Paul dans le chat de l'hôte${signed.length ? ` (${signed.join(' | ')})` : ''}`);
  },
});

const pausePerso = (format, movie) => ({
  name: `pause-perso-${format}`,
  description: `Fluide, ${format.toUpperCase()} : « Pause pour moi » n'arrête que Paul, qui voit son écart ; « Rejoindre » le remet à moins de ${fr(REJOIN_GAP_MAX)} s du salon`,
  async run(ctx) {
    const { host, paul } = await room(ctx, { movie });
    ctx.log('test', 'l\'hôte lance, Paul prend une pause perso');
    await host.play();
    await sleep(4000);
    await paul.page.getByRole('button', { name: 'Pause pour moi' }).first().click();
    // L'écart se creuse pendant la pause de Paul.
    await sleep(7000);
    const [h, p] = await positions([host, paul]);
    ctx.check(h && p && !h.paused && p.paused, `la pause de Paul ne touche que lui (hôte ${h?.t} s, Paul ${p?.t} s)`);
    ctx.check(/Vous êtes à \d+ s du salon \(en retard\)/.test(await paul.text()), 'Paul voit son écart avec « Rejoindre »');
    await paul.page.getByRole('button', { name: 'Rejoindre' }).first().click();
    // Paul revenu lit vraiment (données chargées), pas seulement placé.
    const back = (all) => all.every(Boolean) && !all[1].paused && all[1].rs >= 3 && Math.abs(all[0].t - all[1].t) < REJOIN_GAP_MAX;
    const all = await settled([host, paul], back);
    ctx.check(back(all), `Paul est revenu sur le salon (écart ${gap(...all)} s, max ${fr(REJOIN_GAP_MAX)} s)`);
  },
});

const democratie = (format, movie) => ({
  name: `democratie-${format}`,
  description: `Démocratie, ${format.toUpperCase()} : Paul lance la lecture, met en pause (même image, geste signé dans le chat), puis saute à ${SEEK_TO} s ; le salon suit`,
  async run(ctx) {
    const { host, paul } = await room(ctx, { movie, control: 'democratic' });
    ctx.log('test', 'Paul lance la lecture pour le salon');
    await paul.play();
    const bothPlaying = (all) => all.every((x) => x && !x.paused);
    let all = await settled([host, paul], bothPlaying, 20_000);
    ctx.check(bothPlaying(all), 'l\'hôte suit la lecture lancée par Paul');
    // Lecture commune quelques secondes avant la pause.
    await sleep(3000);

    ctx.log('test', 'Paul met en pause pour le salon');
    await paul.pause();
    const sameFrame = ([h, p]) => h && p && h.paused && p.paused && Math.abs(h.t - p.t) < SAME_FRAME;
    all = await settled([host, paul], sameFrame);
    ctx.check(sameFrame(all), `tout le salon s'arrête sur la même image (hôte ${all[0]?.t} s, Paul ${all[1]?.t} s)`);
    ctx.check((await chat(host, /Paul a mis en pause/)).length > 0, 'le chat de l\'hôte signe le geste de Paul');
    await host.page.screenshot({ path: path.join(ctx.out, `democratie-${format}-chat.png`) });

    ctx.log('test', `Paul saute à ${SEEK_TO} s`);
    await paul.seek(SEEK_TO);
    const atTarget = (xs) => xs.every((x) => x && Math.abs(x.t - SEEK_TO) < SEEK_TOLERANCE);
    all = await settled([host, paul], atTarget, 30_000);
    ctx.check(atTarget(all), `le salon suit le saut de Paul à ${SEEK_TO} s (hôte ${all[0]?.t} s, Paul ${all[1]?.t} s)`);
  },
});

const gesteCroise = (format, movie) => ({
  name: `geste-croise-${format}`,
  description: `Démocratie, ${format.toUpperCase()} : Paul met en pause ${fr(CROSSED_DELAY_MS / 1000)} s après la relance de l'hôte ; la lecture l'emporte, Paul la suit à ${fr(CROSSED_GAP_MAX)} s près et en est prévenu`,
  async run(ctx) {
    const { host, paul } = await room(ctx, { movie, control: 'democratic' });
    ctx.log('test', `l'hôte relance, Paul met en pause ${fr(CROSSED_DELAY_MS / 1000)} s après`);
    // Gestes programmés dans les pages sur l'horloge commune de la machine, 2 s
    // plus tard le temps que les deux evaluate arrivent. Sur une machine chargée,
    // un evaluate en retard ferait tomber la pause de Paul pendant que son lecteur
    // applique la relance reçue : elle serait ignorée.
    const at = Date.now() + 2000;
    const [played, paused] = await Promise.all([
      host.page.evaluate((when) => new Promise((resolve) => setTimeout(() => {
        document.querySelector('video').play().catch(() => {});
        resolve(Date.now());
      }, when - Date.now())), at),
      paul.page.evaluate((when) => new Promise((resolve) => setTimeout(() => {
        // Geste de Paul même si sa vidéo n'a pas encore redémarré.
        const video = document.querySelector('video');
        if (!video.paused) video.pause();
        else video.dispatchEvent(new Event('pause'));
        resolve(Date.now());
      }, when - Date.now())), at + CROSSED_DELAY_MS),
    ]);
    ctx.log('mesure', `pause de Paul ${paused - played} ms après la relance`);
    // Gestes non croisés : le résultat ne dirait rien du produit.
    if (!(paused - played >= 0 && paused - played < CROSSED_MAX_MS)) {
      throw new Error(`gestes non croisés : pause de Paul ${paused - played} ms après la relance (attendu de 0 à ${CROSSED_MAX_MS} ms), machine trop chargée ?`);
    }
    const bothPlaying = (all) => all.every((x) => x && !x.paused);
    await settled([host, paul], bothPlaying);
    // Le refus du geste de Paul fait l'aller-retour du réseau lent : une pause
    // acceptée à tort arrêterait le salon d'ici là.
    await sleep(3000);
    const { sample } = sampler(ctx, [host, paul]);
    let worst = { gap: 0 };
    for (const end = Date.now() + CROSSED_WATCH_MS; Date.now() < end; await sleep(500)) {
      const [h, p] = await sample('après le refus');
      const now = bothPlaying([h, p]) ? Math.abs(h.t - p.t) : Infinity;
      if (now >= worst.gap) worst = { gap: now, h, p };
    }
    ctx.check(worst.gap <= CROSSED_GAP_MAX,
      `la lecture l'emporte et Paul la suit à ${fr(CROSSED_GAP_MAX)} s près pendant ${CROSSED_WATCH_MS / 1000} s (pire mesure : hôte ${playState(worst.h)}, Paul ${playState(worst.p)})`);
    ctx.check((await chat(paul, /Hôte vient de relancer la lecture/)).length > 0, 'Paul est prévenu : « Hôte vient de relancer la lecture »');
  },
});

const tableauEcarts = (format, movie) => ({
  name: `tableau-ecarts-${format}`,
  description: `Synchro, ${format.toUpperCase()} : le tableau des écarts de l'hôte liste Paul`,
  async run(ctx) {
    const { host } = await room(ctx, { movie, mode: 'synchro' });
    await host.play();
    const panel = await openSettings(host);
    const read = async () => (await panel.innerText()).match(/Écarts des participants[\s\S]{0,200}/i)?.[0] ?? '';
    const text = await until(async () => {
      const found = await read();
      return /Paul/.test(found) && found;
    }, { timeout: 20_000 }).catch(read);
    host.log(`tableau : ${text.replace(/\n+/g, ' | ')}`);
    ctx.check(/Paul/.test(text), 'le tableau de l\'hôte liste Paul');
    await panel.getByText(/Écarts des participants/i).first().scrollIntoViewIfNeeded().catch(() => {});
    await host.page.screenshot({ path: path.join(ctx.out, `tableau-ecarts-${format}.png`) });
    await closeSettings(host);
  },
});

export default [pausePerso, arriveeDemocratie, democratie, gesteCroise, tableauEcarts].flatMap((make) => bothFormats(make));
