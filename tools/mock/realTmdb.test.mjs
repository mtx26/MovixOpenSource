import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const folder = mkdtempSync(join(tmpdir(), 'mock-tmdb-'));
const KEY = 'c1ef1c71ve';
writeFileSync(join(folder, 'key'), `${KEY}\n`);
process.env.MOCK_TMDB_KEY_FILE = join(folder, 'key');
process.env.MOCK_TMDB_CACHE = join(folder, 'cache');
const realFetch = globalThis.fetch;
const asked = [];
let online = true;
globalThis.fetch = async (url, options) => {
  if (String(url).startsWith('http://127.0.0.1')) return realFetch(url, options);
  asked.push(String(url));
  if (!online) throw new Error(`fetch failed ${url}`);
  return new Response(JSON.stringify({ title: 'Dune' }), { headers: { 'content-type': 'application/json' } });
};
const { mockServer } = await import('./server.mjs');

test('avec une clé, TMDB répond une fois, puis le disque', async (t) => {
  const server = mockServer().listen(0, '127.0.0.1');
  t.after(() => server.close());
  await new Promise((resolve) => server.once('listening', resolve));
  const get = (path) => fetch(`http://127.0.0.1:${server.address().port}${path}`);

  assert.deepEqual(await (await get('/3/movie/1?language=fr-FR&api_key=donnees-fictives')).json(), { title: 'Dune' });
  assert.equal(asked[0], `https://api.themoviedb.org/3/movie/1?language=fr-FR&api_key=${KEY}`);
  await get('/t/p/w500/a.jpg');
  assert.equal(asked[1], 'https://image.tmdb.org/t/p/w500/a.jpg');

  online = false;
  // Même demande, paramètres dans un autre ordre : lue sur le disque.
  assert.equal((await get('/3/movie/1?api_key=autre&language=fr-FR')).status, 200);
  assert.equal(asked.length, 2);

  const failed = await get('/3/movie/2');
  assert.equal(failed.status, 502);
  assert.ok(!(await failed.text()).includes(KEY));
  for (const file of readdirSync(process.env.MOCK_TMDB_CACHE)) {
    assert.ok(!readFileSync(join(process.env.MOCK_TMDB_CACHE, file), 'utf8').includes(KEY));
  }
  // L'API principale reste simulée.
  assert.equal((await (await get('/api/links/movie/1001')).json()).success, true);
});
