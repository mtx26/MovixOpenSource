// Publié comme _worker.js ; _routes.json ne lui confie que les adresses
// ci-dessous, le reste du site reste statique.
//
// POST /udid/retour : le profil « Profile Service » de /udid/ fait envoyer
//      par iOS un message signé dont le contenu est un plist (UDID,
//      PRODUCT). Le Worker renvoie l'iPhone vers /udid/, qui affiche
//      l'UDID : iOS ouvre la cible d'une redirection 301 dans Safari.
// GET  /udid/etat?udid=… : indique si cet iPhone est dans le profil publié.
//      release.json n'en garde qu'un HMAC, dont la clé (APPAREILS_CLE),
//      nouvelle à chaque publication, n'est connue que du Worker.
// GET  /udid/ajout : indique si l'ajout par mot de passe est configuré.
// POST /udid/ajout : avec le bon mot de passe, lance le workflow « iOS OTA
//      publish » avec cet UDID : il l'ajoute au compte Apple puis re-signe
//      ce que la page sert. /udid/ suit l'avancement par /udid/etat.
//
// La signature d'iOS n'est pas vérifiée : le mot de passe est la seule
// protection des 100 places annuelles du compte. Le Worker ne détient ni la
// clé Apple ni le mot de passe, seulement son empreinte SHA-256 et un jeton
// GitHub limité aux Actions de ce dépôt. Ces secrets du projet Pages sont
// écrits par publish.py et valent « off » quand l'ajout est désactivé.

const UDID = /^(?:[0-9A-Fa-f]{40}|[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16})$/;
const PRODUCT = /^[A-Za-z]+[0-9]+,[0-9]+$/;
const SHA256 = /^[0-9a-f]{64}$/;
const LIMIT = 65536;

const encoder = new TextEncoder();
const hex = (bytes) => [...new Uint8Array(bytes)].map((byte) => byte.toString(16).padStart(2, '0')).join('');
const reply = (status, body) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } });
const enabled = (env) => SHA256.test(env.MOT_DE_PASSE_SHA256 || '') && Boolean(env.GITHUB_TOKEN) && env.GITHUB_TOKEN !== 'off';

function value(plist, key) {
  const match = plist.match(new RegExp(`<key>${key}</key>\\s*<string>([^<]*)</string>`));
  return match ? match[1].trim() : '';
}

async function passwordMatches(env, password) {
  const actual = hex(await crypto.subtle.digest('SHA-256', encoder.encode(password)));
  // Comparaison à durée constante : deux empreintes de même longueur.
  let diff = 0;
  for (let i = 0; i < 64; i += 1) diff |= actual.charCodeAt(i) ^ env.MOT_DE_PASSE_SHA256.charCodeAt(i);
  return diff === 0;
}

// Lance le workflow sur ce que la page sert : la branche de test si c'en est
// une, sinon la release officielle.
async function dispatch(env, request, udid, product) {
  let current = {};
  try {
    current = await (await env.ASSETS.fetch(new URL('/release.json', request.url))).json();
  } catch {
    // Pas encore de publication : release officielle.
  }
  const inputs = current.source === 'fork' && current.ref ? { source: 'fork', ref: current.ref } : { source: 'officiel' };
  inputs.udid = udid;
  inputs.nom = `Movix ${(product || 'iPhone').replace(',', '-')} ${udid.slice(-6)}`;
  const response = await fetch(
    `https://api.github.com/repos/${env.GITHUB_REPOSITORY}/actions/workflows/ios-ota-publish.yml/dispatches`,
    {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${env.GITHUB_TOKEN}`,
        Accept: 'application/vnd.github+json',
        'User-Agent': 'Movix-OTA',
        'X-GitHub-Api-Version': '2022-11-28',
      },
      body: JSON.stringify({ ref: env.GITHUB_BRANCH, inputs }),
    },
  );
  if (!response.ok) throw new Error(`GitHub workflow dispatch : HTTP ${response.status}`);
}

async function etat(request, env) {
  const udid = new URL(request.url).searchParams.get('udid') || '';
  if (!UDID.test(udid) || !SHA256.test(env.APPAREILS_CLE || '')) return reply(400, { autorise: false });
  const key = await crypto.subtle.importKey('raw', encoder.encode(env.APPAREILS_CLE), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const mac = hex(await crypto.subtle.sign('HMAC', key, encoder.encode(udid.toLowerCase())));
  let devices = [];
  try {
    devices = (await (await env.ASSETS.fetch(new URL('/release.json', request.url))).json()).appareils;
  } catch {
    // Pas encore de publication.
  }
  return reply(200, { autorise: Array.isArray(devices) && devices.includes(mac) });
}

async function retour(request) {
  if (Number(request.headers.get('content-length')) > LIMIT) return new Response(null, { status: 413 });
  const body = await request.arrayBuffer();
  if (body.byteLength > LIMIT) return new Response(null, { status: 413 });
  const text = new TextDecoder().decode(body);
  const start = text.indexOf('<plist');
  const end = text.indexOf('</plist>', start);
  const plist = start >= 0 && end > start ? text.slice(start, end) : '';
  const udid = value(plist, 'UDID');
  if (!UDID.test(udid)) return new Response('UDID introuvable', { status: 400 });
  const page = new URL('/udid/', request.url);
  page.searchParams.set('udid', udid);
  const product = value(plist, 'PRODUCT');
  if (PRODUCT.test(product)) page.searchParams.set('modele', product);
  return Response.redirect(page.href, 301);
}

async function ajout(request, env) {
  if (!enabled(env)) return reply(503, { etat: 'indisponible' });
  let input;
  try {
    input = JSON.parse(await request.text());
  } catch {
    return reply(400, { etat: 'erreur' });
  }
  const { udid, modele, motDePasse } = input || {};
  if (typeof udid !== 'string' || !UDID.test(udid) || typeof motDePasse !== 'string' || motDePasse.length > 256) {
    return reply(400, { etat: 'erreur' });
  }
  if (!(await passwordMatches(env, motDePasse))) return reply(403, { etat: 'refuse' });
  try {
    await dispatch(env, request, udid, typeof modele === 'string' && PRODUCT.test(modele) ? modele : '');
    return reply(202, { etat: 'ok' });
  } catch (error) {
    console.error(String(error));
    return reply(502, { etat: 'erreur' });
  }
}

export default {
  async fetch(request, env) {
    const { pathname } = new URL(request.url);
    if (pathname === '/udid/retour' && request.method === 'POST') return retour(request);
    if (pathname === '/udid/etat' && request.method === 'GET') return etat(request, env);
    if (pathname === '/udid/ajout' && request.method === 'GET') return reply(200, { actif: enabled(env) });
    if (pathname === '/udid/ajout' && request.method === 'POST') return ajout(request, env);
    return new Response(null, { status: 405 });
  },
};
