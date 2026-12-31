// Synchro et Fluide sur réseau lent : l'hôte sur le réseau rapide, Paul et Marie
// derrière les deux réseaux lents. Lecture, saut voulu, pause puis reprise.
// Personne ne saute en avant hors du saut voulu, chaque attente du salon est
// annoncée puis suivie d'une reprise ; en Synchro tout le monde finit ensemble,
// en Fluide le salon n'attend jamais personne et qui en est loin le voit.
import { analyse, bothFormats, chat, createRoom, fr, joinRoom, sampler, sleep, spread, tracker, until } from '../lib.mjs';

const SEEK = 50;
// Synchro attend quiconque a plus d'1 s de retard : à la fin, tout le monde doit
// être à moins de la moitié de ce seuil.
const SPREAD_MAX = 0.5;
// Fluide ne corrige plus au-delà de 5 s d'écart avec le salon : la personne voit
// « Vous êtes à … du salon » et « Rejoindre ». L'hôte lui-même peut être à 0,5 s
// du salon (zone morte) : exigé au-delà de 6 s de l'hôte.
const FLUID_AWAY_FROM_HOST = 6;
const AWAY_BANNER = /Vous êtes à /;
const ANNOUNCES = /Synchro|Fluide|Pause automatique|Reprise|attend|n'attend plus|relance|a mis en pause|a sauté|vient de/;

const average = (values) => values.reduce((sum, value) => sum + value, 0) / Math.max(1, values.length);

function scenario(mode, format, movie) {
  const synchro = mode === 'synchro';
  return {
    name: `${mode}-${format}`,
    description: synchro
      ? `Synchro, ${format.toUpperCase()}, deux invités sur réseau lent : aucun saut en avant, chaque attente annoncée puis reprise, tous à ${fr(SPREAD_MAX)} s près à la fin`
      : `Fluide, ${format.toUpperCase()}, deux invités sur réseau lent : aucun saut en avant, le salon n'attend jamais personne ; un invité à plus de ${FLUID_AWAY_FROM_HOST} s de l'hôte voit son écart`,
    async run(ctx) {
      const host = await ctx.participant('Hôte');
      const guests = [await ctx.participant('Paul', { net: 'slow' }), await ctx.participant('Marie', { net: 'slower' })];
      const everyone = [host, ...guests];
      const { code } = await createRoom(host, { movie, mode, toStart: true });
      for (const guest of guests) await joinRoom(guest, code);
      // Le salon se met en place, en pause.
      await sleep(5000);
      const { sample, watch, samples } = sampler(ctx, everyone);
      await sample('salon prêt, en pause');
      const placedAt = Date.now();

      ctx.log('test', 'l\'hôte lance la lecture');
      await host.play();
      await watch(25, 'lecture');

      ctx.log('test', `l'hôte saute à ${SEEK} s en pleine lecture (saut voulu)`);
      await host.seek(SEEK);
      await watch(25, 'après le saut');

      ctx.log('test', 'l\'hôte met en pause, puis relance');
      await host.pause();
      await sleep(3000);
      const stops = await sample('en pause');
      await host.play();
      await watch(10, 'reprise');
      // Le salon peut encore attendre quelqu'un (réseau trop lent) : on laisse la
      // reprise annoncée se faire, puis on mesure l'écart, tout le monde en lecture.
      const roomBanner = () => host.page.evaluate(() => window.__wp.banners.at(-1)?.text || '');
      await until(async () => {
        const all = await sample('fin, attente');
        return all.every((p) => p && !p.paused) && !(await roomBanner());
      }, { timeout: 30_000, every: 1000 }).catch(() => {});
      await sleep(2000);
      const final = await sample('fin');

      // ——— Contrôles ———
      const data = await Promise.all(everyone.map(tracker));
      const lines = await chat(host, ANNOUNCES);
      for (const line of lines) ctx.log('chat', line);
      everyone.forEach((p, i) => {
        for (const banner of data[i].banners.filter((b) => b.text)) ctx.log(p.name, `bandeau : ${banner.text}`, banner.at);
        for (const jump of data[i].jumps.filter((j) => j.at > placedAt)) ctx.log(p.name, `saut ${jump.from} → ${jump.to}`, jump.at);
        const { forward } = analyse(data[i], { since: placedAt, seeks: [SEEK] });
        ctx.check(forward.length === 0, `${p.name} : aucun saut en avant hors saut voulu (${forward.length})`);
      });
      if (synchro) ctx.check(lines.some((line) => line.includes('« Synchro »')), 'activation annoncée dans le chat');
      else ctx.check(!lines.some((line) => line.includes('Pause automatique')), 'Fluide : le salon n\'attend jamais personne');
      const waits = lines.filter((line) => line.includes('Pause automatique')).length;
      const resumes = lines.filter((line) => line.includes('Reprise')).length;
      ctx.check(waits === 0 || resumes >= 1, `chaque attente est suivie d'une reprise annoncée (${waits} attente(s), ${resumes} reprise(s))`);
      const playing = final.filter((p) => p && !p.paused).length;
      const gap = spread(final);
      if (synchro) ctx.check(playing === everyone.length && gap < SPREAD_MAX, `tout le monde joue ensemble à la fin (écart ${gap.toFixed(2)} s, max ${fr(SPREAD_MAX)} s)`);
      else {
        guests.forEach((p, k) => {
          const i = k + 1;
          const away = final[0] && final[i] ? Math.abs(final[0].t - final[i].t) : 0;
          if (away <= FLUID_AWAY_FROM_HOST) return;
          const told = data[i].banners.some((b) => b.at > placedAt && AWAY_BANNER.test(b.text));
          ctx.check(told, `${p.name}, à ${away.toFixed(1)} s de l'hôte à la fin, voit son écart (« Vous êtes à … »)`);
        });
      }
      ctx.log('mesure', `positions d'arrêt avant la dernière reprise : ${stops.map((p) => p?.t).join(' / ')}`);

      // ——— Bilan comparable entre les modes ———
      const after = samples.filter((x) => x.at > placedAt + 3000);
      const spreads = after.filter((x) => x.all.every((p) => p && !p.paused)).map((x) => spread(x.all));
      const maxSpread = Math.max(0, ...spreads);
      ctx.log('bilan', `mesures où tout le monde joue : ${spreads.length}/${after.length} ; écart moyen ${average(spreads).toFixed(2)} s, max ${maxSpread.toFixed(2)} s`);
      everyone.forEach((p, i) => {
        const { forward, back, rates, imposedPauses, gaps, stalls } = analyse(data[i], { since: placedAt, seeks: [SEEK] });
        const jumped = forward.reduce((sum, j) => sum + j.to - j.from, 0);
        const stalled = stalls.reduce((sum, s) => sum + s.ms, 0) / 1000;
        ctx.log('bilan', `${p.name.padEnd(6)} sauts en avant ${forward.length} (${jumped.toFixed(1)} s sautées) · en arrière ${back.length} · changements de vitesse ${rates.length}${rates.length ? ` (${Math.min(...rates).toFixed(3)}–${Math.max(...rates).toFixed(3)})` : ''} · pauses imposées ${imposedPauses} · bandeaux « Rejoindre » ${gaps} · blocages de chargement ${stalls.length} (${stalled.toFixed(1)} s)`);
      });
      ctx.note(`écart final ${gap.toFixed(2)} s (${playing}/${everyone.length} en lecture), max en lecture ${maxSpread.toFixed(2)} s · ${waits} attente(s), ${resumes} reprise(s)`);
    },
  };
}

export default ['synchro', 'fluide'].flatMap((mode) => bothFormats((format, movie) => scenario(mode, format, movie)));
