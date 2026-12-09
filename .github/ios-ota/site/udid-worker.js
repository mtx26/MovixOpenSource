// Publié comme _worker.js ; _routes.json ne lui confie que les adresses
// ci-dessous, le reste du site reste statique.
//
// POST /udid/retour : le profil « Profile Service » de /udid/ fait envoyer
//      par iOS un message signé dont le contenu est un plist (UDID,
//      PRODUCT). Le Worker renvoie l'iPhone vers /udid/, qui affiche
//      l'UDID : iOS ouvre la cible d'une redirection 301 dans Safari.
// GET  /udid/ajout : indique si l'ajout par mot de passe est configuré.
// POST /udid/ajout : avec le bon mot de passe, ajoute l'UDID au compte Apple
//      puis lance le workflow « iOS OTA publish », qui re-signe l'app avec un
//      profil incluant cet iPhone ; sans jeton GitHub, l'exécution horaire
//      s'en charge.
//
// La signature d'iOS n'est pas vérifiée : le mot de passe est la seule
// protection des 100 places annuelles du compte. Les secrets du projet Pages
// sont écrits par publish.py et valent « off » quand l'ajout est désactivé ;
// seule l'empreinte SHA-256 du mot de passe y est gardée.

const UDID = /^(?:[0-9A-Fa-f]{40}|[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16})$/;
const PRODUCT = /^[A-Za-z]+[0-9]+,[0-9]+$/;
const SHA256 = /^[0-9a-f]{64}$/;
const LIMIT = 65536;
const APPLE = 'https://api.appstoreconnect.apple.com/v1/';

const encoder = new TextEncoder();
const base64url = (bytes) =>
  btoa(String.fromCharCode(...new Uint8Array(bytes))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const json64 = (value) => base64url(encoder.encode(JSON.stringify(value)));
const reply = (status, body) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } });
const enabled = (env) => SHA256.test(env.MOT_DE_PASSE_SHA256 || '');

function value(plist, key) {
  const match = plist.match(new RegExp(`<key>${key}</key>\\s*<string>([^<]*)</string>`));
  return match ? match[1].trim() : '';
}

async function passwordMatches(env, password) {
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', encoder.encode(password)));
  const actual = [...digest].map((byte) => byte.toString(16).padStart(2, '0')).join('');
  // Comparaison à durée constante : deux empreintes de même longueur.
  let diff = 0;
  for (let i = 0; i < 64; i += 1) diff |= actual.charCodeAt(i) ^ env.MOT_DE_PASSE_SHA256.charCodeAt(i);
  return diff === 0;
}

async function appleToken(env) {
  const der = Uint8Array.from(atob(env.ASC_KEY.replace(/-----[^-]+-----|\s/g, '')), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
  const now = Math.floor(Date.now() / 1000);
  const unsigned = `${json64({ alg: 'ES256', kid: env.ASC_KEY_ID, typ: 'JWT' })}.${json64({
    iss: env.ASC_ISSUER_ID, iat: now, exp: now + 600, aud: 'appstoreconnect-v1',
  })}`;
  // WebCrypto signe déjà au format r||s attendu par un JWT ES256.
  const signature = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, encoder.encode(unsigned));
  return `${unsigned}.${base64url(signature)}`;
}

async function apple(token, method, path, body) {
  const response = await fetch(APPLE + path, {
    method,
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: body && JSON.stringify(body),
  });
  if (!response.ok) throw new Error(`App Store Connect ${method} ${path.split('?')[0]} : HTTP ${response.status}`);
  return response.status === 204 ? null : response.json();
}

// « ok » si l'iPhone vient d'être ajouté ou réactivé, « deja » s'il était déjà actif.
async function register(env, udid, product) {
  const token = await appleToken(env);
  const variants = [...new Set([udid, udid.toLowerCase(), udid.toUpperCase()])].join(',');
  const { data } = await apple(token, 'GET', `devices?filter[udid]=${variants}&limit=200`);
  const known = data.find((device) => device.attributes.udid.toLowerCase() === udid.toLowerCase());
  if (known?.attributes.status === 'ENABLED') return 'deja';
  if (known) {
    await apple(token, 'PATCH', `devices/${known.id}`, {
      data: { type: 'devices', id: known.id, attributes: { status: 'ENABLED' } },
    });
  } else {
    const name = `Movix ${(product || 'iPhone').replace(',', '-')} ${udid.slice(-6)}`;
    await apple(token, 'POST', 'devices', { data: { type: 'devices', attributes: { name, platform: 'IOS', udid } } });
  }
  return 'ok';
}

// Lance la re-signature de ce que la page sert et renvoie le profil publié
// jusqu'ici, que /udid/ surveille pour savoir quand l'installation est prête.
async function republish(env, request) {
  let current = {};
  try {
    current = await (await env.ASSETS.fetch(new URL('/release.json', request.url))).json();
  } catch {
    // Pas encore de publication : rien à surveiller.
  }
  if (env.GITHUB_TOKEN && env.GITHUB_TOKEN !== 'off') {
    const inputs = current.source === 'fork' && current.ref ? { source: 'fork', ref: current.ref } : { source: 'officiel' };
    try {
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
    } catch (error) {
      // L'iPhone est déjà sur le compte : l'exécution horaire le prendra en compte.
      console.error(String(error));
    }
  }
  return typeof current.profile === 'string' ? current.profile : '';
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
    const etat = await register(env, udid, typeof modele === 'string' && PRODUCT.test(modele) ? modele : '');
    return reply(200, { etat, profil: etat === 'ok' ? await republish(env, request) : '' });
  } catch (error) {
    console.error(String(error));
    return reply(502, { etat: 'erreur' });
  }
}

export default {
  async fetch(request, env) {
    const { pathname } = new URL(request.url);
    if (pathname === '/udid/retour' && request.method === 'POST') return retour(request);
    if (pathname === '/udid/ajout' && request.method === 'GET') return reply(200, { actif: enabled(env) });
    if (pathname === '/udid/ajout' && request.method === 'POST') return ajout(request, env);
    return new Response(null, { status: 405 });
  },
};
