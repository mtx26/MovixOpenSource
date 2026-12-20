import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import http from 'node:http';
import net from 'node:net';
import os from 'node:os';
import path from 'node:path';
import { loadScenarios } from './lib.mjs';
import { startSlowNet } from './slownet.mjs';

const BODY = Buffer.alloc(64 * 1024, 'x');

test('le réseau lent ne freine que la vidéo et le salon, WebSocket compris', { timeout: 20_000 }, async (t) => {
  const site = http.createServer((req, res) => res.end(BODY));
  site.on('upgrade', (req, socket) => {
    socket.write('HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n\r\n');
    socket.on('data', (data) => socket.write(`écho ${data}`));
  });
  await new Promise((resolve) => site.listen(0, '127.0.0.1', resolve));
  const slow = await startSlowNet({ target: `http://127.0.0.1:${site.address().port}`, kbps: 400 });
  t.after(async () => {
    await slow.close();
    site.closeAllConnections();
    site.close();
  });
  const timed = async (route) => {
    const start = Date.now();
    assert.equal((await (await fetch(slow.url + route)).arrayBuffer()).byteLength, BODY.length);
    return Date.now() - start;
  };
  // 64 Ko à 400 kbit/s : 1,3 s au moins.
  const video = await timed('/__mock/hls/360p/segment0.ts');
  assert.ok(video >= 1200, `segment HLS servi en ${video} ms`);
  const page = await timed('/src/main.tsx');
  assert.ok(page < 1000, `page servie en ${page} ms`);

  const socket = net.connect(slow.port, '127.0.0.1');
  t.after(() => socket.destroy());
  socket.write('GET /socket.io/?EIO=4&transport=websocket HTTP/1.1\r\nHost: localhost\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n\r\n');
  let received = '';
  await new Promise((resolve, reject) => {
    socket.on('error', reject);
    socket.on('data', (data) => {
      const upgraded = !received.includes('101 Switching') && `${received}${data}`.includes('101 Switching');
      received += data;
      if (upgraded) socket.write('ping');
      if (received.includes('écho ping')) resolve();
    });
  });
});

// loadScenarios refuse tout scénario hors contrat.
test('chaque scénario respecte le contrat', async () => {
  assert.ok((await loadScenarios()).length > 0);
});

test('un nom de scénario en double est refusé', async (t) => {
  const dir = mkdtempSync(path.join(os.tmpdir(), 'movix-e2e-scenarios-'));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  writeFileSync(path.join(dir, 'a.mjs'), 'export default [{ name: "x", description: "a", run() {} }, { name: "x", description: "b", run() {} }];');
  await assert.rejects(loadScenarios(dir), /nom déjà pris/);
});
