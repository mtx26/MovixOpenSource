import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdirSync, mkdtempSync, rmSync } from 'node:fs';
import { createServer } from 'node:net';
import os from 'node:os';
import path from 'node:path';
import { findWatchpartyDeps, startWatchparty, watchpartyProxy, WATCHPARTY_DEPS } from './watchparty.mjs';
import { movixMock, rewriteWatchpartyApi } from './plugin.mjs';

function fakeNodeModules(modules) {
  const dir = mkdtempSync(path.join(os.tmpdir(), 'mock-deps-'));
  for (const name of modules) mkdirSync(path.join(dir, name), { recursive: true });
  return dir;
}

test('les dépendances du serveur viennent du premier dossier qui les a toutes', () => {
  const partial = fakeNodeModules(['express']);
  const complete = fakeNodeModules(WATCHPARTY_DEPS);
  try {
    assert.equal(findWatchpartyDeps([undefined, partial, complete]), complete);
    assert.equal(findWatchpartyDeps([partial]), null);
  } finally {
    rmSync(partial, { recursive: true, force: true });
    rmSync(complete, { recursive: true, force: true });
  }
});

test('Vite relaie au serveur watch party ses routes REST et son socket', () => {
  assert.deepEqual(watchpartyProxy(25599), {
    '/api/watchparty': { target: 'http://127.0.0.1:25599' },
    '/socket.io': { target: 'http://127.0.0.1:25599', ws: true },
  });
});

test('le salon joint la watch party à l’adresse du site', () => {
  const runtime = 'export const WATCHPARTY_API = normalizeBaseUrl(import.meta.env.VITE_WATCHPARTY_API as string) ||';
  assert.equal(
    rewriteWatchpartyApi(runtime),
    'export const WATCHPARTY_API = normalizeBaseUrl(window.location.origin as string) ||',
  );
  const other = 'const api = import.meta.env.VITE_MAIN_API;';
  assert.equal(rewriteWatchpartyApi(other), other);

  const srcDir = path.resolve('src');
  const plugin = movixMock({ srcDir });
  assert.match(plugin.transform(runtime, path.join(srcDir, 'config/runtime.ts')).code, /window\.location\.origin/);
});

const freePort = () => new Promise((resolve, reject) => {
  const probe = createServer().once('error', reject).listen(0, '127.0.0.1', () => {
    const { port } = probe.address();
    probe.close(() => resolve(port));
  });
});

const deps = findWatchpartyDeps();
test('le vrai serveur watch party démarre et répond', { skip: deps ? false : 'dépendances absentes (WATCHPARTY_NODE_MODULES)' }, async (t) => {
  const port = await freePort();
  const stop = startWatchparty({ port, deps, log: { warn() {} } });
  t.after(stop);
  let body;
  for (let attempt = 0; attempt < 50 && !body; attempt += 1) {
    body = await fetch(`http://127.0.0.1:${port}/api/watchparty/public`).then((res) => res.json()).catch(() => null);
    if (!body) await new Promise((resolve) => setTimeout(resolve, 100));
  }
  assert.ok(body, 'le serveur ne répond pas');
  assert.ok(Array.isArray(body.rooms ?? body), JSON.stringify(body).slice(0, 200));
});

test('sans dépendances, la watch party est désactivée avec un message', () => {
  const warnings = [];
  const stop = startWatchparty({ port: 1, deps: null, log: { warn: (message) => warnings.push(message) } });
  stop();
  assert.equal(warnings.length, 1);
  assert.match(warnings[0], /watch party désactivée/);
});
