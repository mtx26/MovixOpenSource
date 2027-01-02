// Les données de tools/mock sans Vite, pour les applis des télés : /3/… et /t/p/… comme TMDB, /api/… comme l'API
// principale. `node tools/mock/server.mjs [port]` ; HOST=0.0.0.0 pour un autre appareil du réseau.
import { createServer } from 'node:http';
import { fileURLToPath } from 'node:url';
import { mockMiddleware } from './plugin.mjs';

const PREFIXES = [['/3/', '/__mock/tmdb'], ['/t/p/', '/__mock/img'], ['/api/', '/__mock/main']];

export const mockServer = () => createServer((req, res) => {
  // Les applis LG s'ouvrent en file://, donc depuis une autre origine.
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Headers', '*');
  if (req.method === 'OPTIONS') return res.writeHead(204).end();
  const prefix = PREFIXES.find(([start]) => req.url.startsWith(start));
  if (prefix) req.url = prefix[1] + req.url;
  return mockMiddleware(req, res, () => res.writeHead(404).end());
});

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const port = Number(process.argv[2] ?? 8098);
  const host = process.env.HOST ?? '127.0.0.1';
  mockServer().listen(port, host, () => console.log(`Données de test : http://${host}:${port}`));
}
