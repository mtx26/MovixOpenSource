// API principale (VITE_MAIN_API) et proxy d'extraction en données fictives. Seule
// la lecture est simulée, par les chemins les plus courts, sans extraction : un
// MP4 direct dans les liens communautaires, ou une m3u8 directe par la source
// Ibdov, que hls.js lit comme les vrais flux. Une route absente de OVERRIDES
// répond 404, comme quand l'API est indisponible, ce que le site sait déjà
// afficher.

// Vidéo de test servie par Vite depuis ce dossier (licence dans le README).
export const TEST_VIDEO = '/tools/mock/media/big-buck-bunny-360p-2min.mp4';
// La même en HLS (media/hls/), servie par le plugin.
export const TEST_HLS = '/__mock/hls/master.m3u8';

// Un film sur deux (identifiant pair) lit le flux HLS, les autres et tous les
// épisodes le MP4 : une seule source par film, donc pas de choix automatique.
export const isHlsMovie = (id) => Number(id) % 2 === 0;

// Les liens se terminant par .mp4 deviennent la source « mp4 » du lecteur.
const LINK = { url: TEST_VIDEO, label: 'Vidéo de test', language: 'Français', isVip: false };
const HLS_PLAYER = { name: 'Flux HLS de test', url: TEST_HLS, type: 'VF' };

// [méthode, chemin sous /api, corps renvoyé en 200 selon la correspondance]
const OVERRIDES = [
  ['GET', /^\/api\/links\/movie\/(\d+)$/, ([, id]) => ({
    success: true,
    data: { links: isHlsMovie(id) ? [] : [LINK] },
  })],
  // Série : un tableau d'épisodes ; saison et épisode (paramètres) sont ignorés.
  ['GET', /^\/api\/links\/tv\/\d+$/, () => ({ success: true, data: [{ links: [LINK] }] })],
  ['GET', /^\/api\/ibdov\/movie\/(\d+)$/, ([, id]) => ({
    success: true,
    players: { vf: isHlsMovie(id) ? [HLS_PLAYER] : [], vostfr: [] },
  })],
];

const NOT_SIMULATED = { status: 404, body: { error: 'Route non simulée (données fictives)' }, unknownRoute: true };

export function handleMainApi(method, pathname) {
  for (const [m, pattern, body] of OVERRIDES) {
    const match = m === method && pattern.exec(pathname);
    if (match) return { status: 200, body: body(match) };
  }
  return NOT_SIMULATED;
}
