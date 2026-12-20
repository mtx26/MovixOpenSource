// Lecteur sous contrainte, film HLS : un nouveau décodeur chez l'hôte ne déplace
// pas le salon ; des sauts répétés, avec des commandes du worker en retard, ne
// ramènent pas l'hôte à l'ancienne position.
import { analyse, hostAndGuest, MODE_LABELS, MOVIES, positions, sleep, socketFrames, tracker, until } from '../lib.mjs';

// Deux fenêtres de 4 s mauvaises déclenchent un nouveau décodeur, au plus deux
// fois : 30 s les couvrent.
const RECOVERY_WATCH_MS = 30_000;
const DECODER = /Images perdues en masse : nouveau décodeur/;
const SEEKS = 16;
// Course entre un saut et une commande du worker arrivée après lui : une fois sur
// 16 reste tolérée sur une machine chargée ; la course non corrigée en donne 4.
const PULLBACKS_MAX = 1;

// Salon HLS en pause, Paul sur le réseau rapide, puis l'hôte lance la lecture.
async function startRoom(host, paul, mode) {
  await hostAndGuest(host, paul, { movie: MOVIES.hls, mode });
  await host.play();
}

// Compteurs d'images truqués : 90 % d'images perdues à chaque relevé.
function dropFrames() {
  let total = 0;
  HTMLVideoElement.prototype.getVideoPlaybackQuality = function () {
    total += 200;
    return { totalVideoFrames: total, droppedVideoFrames: Math.floor(total * 0.9), creationTime: performance.now() };
  };
}

const decoder = (mode) => ({
  name: `decodeur-${mode}-hls`,
  description: `${MODE_LABELS[mode]}, HLS : pertes d'images forcées chez l'hôte, nouveau décodeur ; Paul ne reçoit aucun ordre et ne saute pas, l'hôte reprend plus loin`,
  async run(ctx) {
    const host = await ctx.participant('Hôte');
    const paul = await ctx.participant('Paul');
    let recoveries = 0;
    host.page.on('console', (message) => {
      if (!DECODER.test(message.text())) return;
      recoveries += 1;
      host.log(message.text());
    });
    const orders = socketFrames(paul, /playback:schedule|"playback:state"/);
    await startRoom(host, paul, mode);
    // Lecture établie : la surveillance des images ne compte que la lecture fluide.
    await sleep(8000);
    const before = await host.position();
    ctx.log('test', `perte d'images forcée chez l'hôte (à ${before.t} s)`);
    const since = Date.now();
    const ordersBefore = orders.length;
    await host.page.evaluate(dropFrames);
    await sleep(RECOVERY_WATCH_MS);
    // Pendant un rattachement, la vidéo de l'hôte lit brièvement 0 : on attend la fin.
    const after = await until(async () => {
      const now = await host.position();
      return now && now.t > before.t && now;
    }, { timeout: 10_000 }).catch(() => host.position());
    const received = orders.slice(ordersBefore);
    for (const order of received) ctx.log(paul.name, `ordre reçu : ${order.text}`, order.at);
    const { forward, back } = analyse(await tracker(paul), { since });
    // Sans nouveau décodeur, le reste ne prouverait rien.
    ctx.check(recoveries >= 1, `nouveau décodeur chez l'hôte (${recoveries} fois)`);
    ctx.check(received.length === 0, `Paul ne reçoit aucun ordre de lecture (${received.length})`);
    ctx.check(forward.length + back.length === 0, `Paul ne saute pas (${forward.length + back.length})`);
    ctx.check(after.t > before.t, `l'hôte reprend plus loin (${before.t} s → ${after.t} s${after.paused ? ', en pause' : ''})`);
    ctx.note(`${recoveries} décodeur(s), ${received.length} ordre(s) reçu(s)`);
  },
});

// Commandes du worker livrées 150 ms en retard, comme sur une machine lente : une
// commande calculée pendant un saut arrive après sa fin.
function slowWorkerCommands() {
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
}

// Saute à `target`, puis relève pendant 2 s toute position revenue à moins de 5 s
// de l'ancienne (qui a continué d'avancer).
async function seekAndWatch(target) {
  const video = document.querySelector('video');
  const from = video.currentTime;
  const seen = [];
  video.currentTime = target;
  const end = performance.now() + 2000;
  while (performance.now() < end) {
    await new Promise((resolve) => setTimeout(resolve, 20));
    if (Math.abs(video.currentTime - from) < 5 && Math.abs(video.currentTime - target) > 5) seen.push(+video.currentTime.toFixed(2));
  }
  return { from: +from.toFixed(2), back: seen.slice(0, 3), end: +video.currentTime.toFixed(2) };
}

const seekRace = (mode) => ({
  name: `sauts-repetes-${mode}-hls`,
  description: `${MODE_LABELS[mode]}, HLS, commandes du worker en retard de 150 ms : sur ${SEEKS} sauts, l'hôte est ramené à l'ancienne position au plus ${PULLBACKS_MAX} fois`,
  async run(ctx) {
    const host = await ctx.participant('Hôte', { init: slowWorkerCommands });
    const paul = await ctx.participant('Paul');
    await startRoom(host, paul, mode);
    await sleep(6000);
    let pullbacks = 0;
    for (let i = 0; i < SEEKS; i += 1) {
      const target = i % 2 === 0 ? 70 + i : 10 + i;
      const result = await host.page.evaluate(seekAndWatch, target);
      if (result.back.length) pullbacks += 1;
      host.log(`saut ${result.from} → ${target} ; ramené en arrière : ${result.back.length ? result.back.join(', ') : 'non'} ; fin ${result.end}`);
      await sleep(1500 + ((i * 137) % 250));
    }
    const [h, p] = await positions([host, paul]);
    ctx.log('mesure', `fin : hôte ${h?.t} · Paul ${p?.t}`);
    ctx.check(pullbacks <= PULLBACKS_MAX, `l'hôte ramené à l'ancienne position ${pullbacks} fois sur ${SEEKS} (max ${PULLBACKS_MAX})`);
    ctx.note(`${pullbacks}/${SEEKS} retours en arrière`);
  },
});

export default [...Object.keys(MODE_LABELS).map(decoder), ...Object.keys(MODE_LABELS).map(seekRace)];
