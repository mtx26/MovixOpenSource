// Tour des pages au format iPhone : smoke.browser.mjs, lancé tel quel sur le site
// du lanceur, avec une capture par page dans le dossier de sortie.
import path from 'node:path';
import { runNode } from '../lib.mjs';

export default {
  name: 'pages',
  description: 'Tour des pages au format iPhone (smoke.browser.mjs) : images, routes TMDB simulées, lecteur MP4, HLS et épisode au toucher',
  // Au-delà des délais de smoke.browser.mjs (10 min 30 au pire) : c'est lui qui dit quelle page bloque.
  timeout: 12 * 60_000,
  run: (ctx) => runNode(ctx, 'tools/mock/smoke.browser.mjs', [ctx.site], { SMOKE_SHOTS: path.join(ctx.out, 'pages') }),
};
