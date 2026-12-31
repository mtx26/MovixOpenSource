// Plugin Vite du mode « données fictives » (serveur de dev uniquement). Le code
// de src/ écrit les hôtes TMDB en dur, et les images passent aussi par <img> et
// des fonds CSS : on réécrit donc ces hôtes dans le code servi, sans toucher aux
// fichiers, puis on répond sous /__mock/.
import { readFileSync } from 'node:fs';
import { handleTmdb } from './tmdb.mjs';
import { renderImage } from './images.mjs';
import { handleMainApi } from './mainApi.mjs';
import { realTmdb, usesRealTmdb } from './realTmdb.mjs';
import { startWatchparty } from './watchparty.mjs';

export const MOCK_ENV = {
  VITE_SITE_URL: 'http://localhost:3000',
  VITE_TMDB_API_KEY: 'donnees-fictives',
  VITE_MAIN_API: '/__mock/main',
  VITE_PROXIES_EMBED_API: '/__mock/proxies',
  VITE_ANALYTICS_PROVIDER: 'none',
};

// Le serveur est ouvert au réseau local : seuls les fichiers du site doivent en
// sortir. Une liste `server.fs.deny` remplace celle de Vite, d'où sa reprise
// en tête (valeurs par défaut de Vite 8).
export const MOCK_FS_DENY = [
  '.env', '.env.*', '*.{crt,pem,key,p12,pfx,cer,der}', '.npmrc', '.yarnrc.yml', '**/.git/**',
  '**/.secrets/**', '*.{p8,mobileprovision,keystore,jks}',
  '**/app/**', '**/API/**', '**/.claude/**', '**/.superpowers/**',
];

const HOSTS = [
  ['https://api.themoviedb.org', '/__mock/tmdb'],
  ['https://image.tmdb.org', '/__mock/img'],
];
const API_PREFIXES = ['/__mock/main', '/__mock/proxies'];

export function rewriteTmdbUrls(code) {
  return HOSTS.reduce((out, [host, local]) => out.replaceAll(host, local), code);
}

// La watch party se joint à l'adresse du site, que Vite relaie au vrai serveur
// (watchparty.mjs) : la même adresse marche depuis le PC et le téléphone.
export function rewriteWatchpartyApi(code) {
  return code.replaceAll('import.meta.env.VITE_WATCHPARTY_API', 'window.location.origin');
}

const comparablePath = (file) => file.replace(/\\/g, '/').toLowerCase();

export function shouldRewrite(id, srcDir) {
  const file = comparablePath(id.split('?')[0]);
  return file.startsWith(`${comparablePath(srcDir).replace(/\/$/, '')}/`) && !file.includes('/node_modules/');
}

function send(res, status, contentType, body, cacheControl = 'no-store') {
  res.statusCode = status;
  res.setHeader('Content-Type', contentType);
  res.setHeader('Cache-Control', cacheControl);
  res.end(body);
}

// Flux HLS de test (media/hls/) : la playlist principale, puis un dossier par
// qualité. Le motif n'admet qu'un nom simple par niveau, donc aucun autre fichier.
const HLS_PREFIX = '/__mock/hls/';
const HLS_FILE = /^(?:[\w-]+\/)?[\w-]+\.(m3u8|ts)$/;
const HLS_TYPES = { m3u8: 'application/vnd.apple.mpegurl', ts: 'video/mp2t' };

function sendHls(res, file) {
  const match = HLS_FILE.exec(file);
  let body = null;
  try {
    body = match && readFileSync(new URL(`./media/hls/${file}`, import.meta.url));
  } catch {
    // Fichier absent : 404 plus bas.
  }
  if (!body) return send(res, 404, 'text/plain; charset=utf-8', 'Not found');
  // Comme un hébergeur : segments en cache, playlists relues.
  return send(res, 200, HLS_TYPES[match[1]], body, match[1] === 'ts' ? 'max-age=3600' : 'no-cache');
}

const reported = new Set();

function sendJson(req, res, pathname, { status, body, unknownRoute }) {
  const key = `${req.method} ${pathname}`;
  if (unknownRoute) {
    res.setHeader('X-Mock-Unknown-Route', '1');
    if (!reported.has(key)) {
      reported.add(key);
      console.warn(`[mock] non simulé : ${key}`);
    }
  }
  send(res, status, 'application/json; charset=utf-8', JSON.stringify(body));
}

export function mockMiddleware(req, res, next) {
  const { pathname, searchParams } = new URL(req.url ?? '/', 'http://mock');
  const real = usesRealTmdb && /^\/__mock\/(?:tmdb|img)(\/.*)$/.exec(pathname);
  if (real) {
    return realTmdb(real[1], searchParams).then(
      ({ status, contentType, body }) => send(res, status, contentType, body),
      next,
    );
  }
  if (pathname.startsWith('/__mock/tmdb/')) {
    return sendJson(req, res, pathname, handleTmdb(pathname.slice('/__mock/tmdb'.length), searchParams));
  }
  if (pathname.startsWith('/__mock/img/')) {
    const image = renderImage(pathname.slice(pathname.lastIndexOf('/')));
    return send(res, 200, image.contentType, image.body, 'max-age=3600');
  }
  if (pathname.startsWith(HLS_PREFIX)) return sendHls(res, pathname.slice(HLS_PREFIX.length));
  const prefix = API_PREFIXES.find((p) => pathname === p || pathname.startsWith(`${p}/`));
  if (prefix) {
    return sendJson(req, res, pathname, handleMainApi(req.method ?? 'GET', pathname.slice(prefix.length) || '/'));
  }
  return next();
}

const BANNER_STYLE = [
  'position:fixed',
  'left:8px',
  'bottom:calc(8px + env(safe-area-inset-bottom))',
  'z-index:2147483647',
  'pointer-events:none',
  'padding:2px 8px',
  'border-radius:999px',
  'background:#f59e0b',
  'color:#000',
  'font:600 11px/1.4 system-ui,-apple-system,sans-serif',
].join(';');

export function movixMock({ srcDir }) {
  return {
    name: 'movix-mock',
    apply: 'serve',
    enforce: 'pre',
    configureServer(server) {
      server.middlewares.use(mockMiddleware);
      const stopWatchparty = startWatchparty();
      server.httpServer?.once('close', stopWatchparty);
    },
    transform(code, id) {
      if (!shouldRewrite(id, srcDir)) return null;
      const rewritten = rewriteWatchpartyApi(rewriteTmdbUrls(code));
      return rewritten === code ? null : { code: rewritten, map: null };
    },
    transformIndexHtml() {
      return [{
        tag: 'div',
        attrs: { id: 'movix-mock-banner', style: BANNER_STYLE },
        children: 'Données fictives',
        injectTo: 'body',
      }];
    },
  };
}
