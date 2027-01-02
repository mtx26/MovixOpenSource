// Vraies fiches et images TMDB, si MOCK_TMDB_KEY_FILE donne un fichier qui contient une clé v3. La clé reste sur le
// serveur. Chaque réponse est gardée sur le disque : les captures de tous les appareils montrent les mêmes données.
import { createHash } from 'node:crypto';
import { mkdir, readFile, rename, writeFile } from 'node:fs/promises';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const KEY_FILE = process.env.MOCK_TMDB_KEY_FILE;
const CACHE = process.env.MOCK_TMDB_CACHE || fileURLToPath(new URL('../../node_modules/.cache/movix-mock-tmdb', import.meta.url));

export const usesRealTmdb = Boolean(KEY_FILE);
const apiKey = KEY_FILE ? readFileSync(KEY_FILE, 'utf8').trim() : '';

const failure = (status, message) => ({
  status, contentType: 'application/json; charset=utf-8', body: Buffer.from(JSON.stringify({ success: false, status_message: message })),
});

async function load(url, file) {
  let response;
  try {
    response = await fetch(url, { signal: AbortSignal.timeout(15_000) });
  } catch {
    // L'erreur de fetch peut contenir l'adresse, donc la clé : elle n'est pas reprise.
    return failure(502, 'TMDB ne répond pas');
  }
  const body = Buffer.from(await response.arrayBuffer());
  const answer = { status: response.status, contentType: response.headers.get('content-type') ?? 'application/octet-stream', body };
  if (response.ok) {
    await mkdir(CACHE, { recursive: true });
    const temporary = `${file}.${process.pid}.${Math.random().toString(36).slice(2)}`;
    await writeFile(temporary, JSON.stringify({ ...answer, body: body.toString('base64') }));
    await rename(temporary, file);
  }
  return answer;
}

const pending = new Map();

// `path` : /3/… (API) ou /t/p/… (images).
export async function realTmdb(path, params = new URLSearchParams()) {
  const isApi = path.startsWith('/3/');
  if (!isApi && !path.startsWith('/t/p/')) return failure(404, 'Adresse inconnue');
  const query = new URLSearchParams(isApi ? params : undefined);
  query.delete('api_key');
  query.sort();
  const file = `${CACHE}/${createHash('sha256').update(`${path}?${query}`).digest('hex')}.json`;
  try {
    const saved = JSON.parse(await readFile(file, 'utf8'));
    return { ...saved, body: Buffer.from(saved.body, 'base64') };
  } catch {
    // Pas encore gardée.
  }
  if (isApi) query.set('api_key', apiKey);
  const url = isApi ? `https://api.themoviedb.org${path}?${query}` : `https://image.tmdb.org${path}`;
  if (!pending.has(file)) pending.set(file, load(url, file).finally(() => pending.delete(file)));
  return pending.get(file);
}
