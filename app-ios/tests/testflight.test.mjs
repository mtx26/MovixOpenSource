import assert from 'node:assert/strict';
import test from 'node:test';

import { prepare, testers } from '../scripts/testflight.mjs';

const ID = 'com.movix.phone';
const app = { id: 'app', attributes: { bundleId: ID } };

function fakeApi(routes) {
  const writes = [];
  return {
    writes,
    api: async (method, path, body) => {
      if (method !== 'GET') writes.push({ path, data: body.data });
      const answer = routes[`${method} ${path.split('?')[0]}`];
      assert.ok(answer, `route inattendue : ${method} ${path}`);
      return { data: typeof answer === 'function' ? answer() : answer };
    },
  };
}

test('prepare registers the exact bundle ID and reports a missing app record', async () => {
  const { api, writes } = fakeApi({
    'GET /v1/bundleIds': [{ attributes: { identifier: `${ID}.other` } }],
    'POST /v1/bundleIds': {},
    'GET /v1/apps': [],
  });
  assert.equal(await prepare(api, ID, 'Movix'), null);
  assert.equal(writes[0].data.attributes.identifier, ID);
});

const routes = {
  'GET /v1/apps': [app],
  'GET /v1/betaGroups': [{ id: 'ext', attributes: { name: 'Movix', isInternalGroup: false } }],
  'POST /v1/betaGroups': { id: 'int' },
  'GET /v1/users': [{ attributes: { username: 'A@b.c', firstName: 'A', lastName: 'B' } }],
  'POST /v1/betaTesters': {},
};

test('testers waits for the build, then adds only the account holder to an internal group', async () => {
  const states = ['PROCESSING', 'VALID'];
  const { api, writes } = fakeApi({
    ...routes,
    'GET /v1/builds': () => [{ attributes: { processingState: states.shift() } }],
    'GET /v1/betaGroups/int/betaTesters': [],
  });
  await testers(api, ID, '7', { wait: async () => {} });
  assert.deepEqual(writes.map((w) => w.path), ['/v1/betaGroups', '/v1/betaTesters']);
  assert.equal(writes[0].data.attributes.isInternalGroup, true);
  assert.deepEqual(writes[1].data.relationships.betaGroups.data, [{ type: 'betaGroups', id: 'int' }]);
});

test('testers changes nothing for an invalid build or a holder already invited', async () => {
  const invalid = fakeApi({ ...routes, 'GET /v1/builds': [{ attributes: { processingState: 'INVALID' } }] });
  await assert.rejects(testers(invalid.api, ID, '7'), /INVALID/);
  assert.deepEqual(invalid.writes, []);
  const done = fakeApi({
    ...routes,
    'GET /v1/builds': [{ attributes: { processingState: 'VALID' } }],
    'GET /v1/betaGroups': [{ id: 'int', attributes: { name: 'Movix', isInternalGroup: true } }],
    'GET /v1/betaGroups/int/betaTesters': [{ attributes: { email: 'a@b.c' } }],
  });
  await testers(done.api, ID, '7');
  assert.deepEqual(done.writes, []);
});
