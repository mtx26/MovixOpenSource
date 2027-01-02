import assert from 'node:assert/strict';
import test from 'node:test';

import { DryRunStop, latestTag, nextStep, readOnly } from '../scripts/asc-pal-auto.mjs';

const APP_ID = '1234567890';
const target = { version: '2.6.18', build: '55' };

const version = (id, versionString, appVersionState, extra = {}) => ({
  id,
  attributes: { versionString, appVersionState, createdDate: `2026-12-${id.padStart(2, '0')}`, copyright: '2026 Movix', ...extra },
});
const build = (processingState) => ({ id: 'build-55', attributes: { processingState } });

// Faux App Store Connect : chaque route est « MÉTHODE chemin » (sans la
// query string) ; les appels sont enregistrés pour les assertions.
function fakeApi(routes) {
  const calls = [];
  const api = async (method, path, body) => {
    calls.push({ method, path, body });
    const key = `${method} ${path.split('?')[0]}`;
    if (!(key in routes)) throw new Error(`route inattendue : ${key}`);
    const handler = routes[key];
    return typeof handler === 'function' ? handler(body) : handler;
  };
  return { api, calls, writes: () => calls.filter((c) => c.method !== 'GET').map((c) => `${c.method} ${c.path}`) };
}

const notFound = () => {
  throw Object.assign(new Error('absent'), { status: 404 });
};
const echoDetail = (body) => ({ data: { id: 'detail-new', attributes: body.data.attributes } });
const noAltStore = { status: async () => null, request: async () => assert.fail('AltStore ne doit pas être appelé') };

function step(api, options = {}) {
  return nextStep({
    api,
    appId: APP_ID,
    target,
    demoPassword: 'mots de démo',
    altstore: noAltStore,
    wait: async () => {},
    log: () => {},
    ...options,
  });
}

test('latestTag keeps the highest ios-v tag by version, not by text', () => {
  const tags = ['ios-v2.6.9', 'ios-v2.6.18', 'ios-v2.6.17', 'ios-v2.7.0-beta', 'v3.0.0', ''].join('\n');
  assert.equal(latestTag(tags), '2.6.18');
});

test('a new version without build at Apple asks for an upload, without writing', async () => {
  const fake = fakeApi({
    [`GET /v1/apps/${APP_ID}/appStoreVersions`]: { data: [version('1', '2.6.17', 'READY_FOR_DISTRIBUTION')] },
    'GET /v1/builds': { data: [] },
  });
  const result = await step(fake.api);
  assert.equal(result.action, 'upload');
  assert.deepEqual(fake.writes(), []);
});

test('a processed build becomes a notarization version, reviewed and submitted', async () => {
  const fake = fakeApi({
    [`GET /v1/apps/${APP_ID}/appStoreVersions`]: { data: [version('1', '2.6.17', 'READY_FOR_DISTRIBUTION')] },
    'GET /v1/builds': { data: [build('VALID')] },
    'POST /v1/appStoreVersions': (body) => ({ data: { id: '2', attributes: { ...body.data.attributes, appVersionState: 'PREPARE_FOR_SUBMISSION' } } }),
    'PATCH /v1/appStoreVersions/2/relationships/build': null,
    'GET /v1/appStoreVersions/1/appStoreReviewDetail': {
      data: { id: 'detail-1', attributes: { contactFirstName: 'A', contactLastName: 'B', contactPhone: '1', contactEmail: 'a@b.c', notes: 'Réponses précédentes' } },
    },
    'GET /v1/appStoreVersions/2/appStoreReviewDetail': notFound,
    'POST /v1/appStoreReviewDetails': echoDetail,
    'GET /v1/appStoreVersions/2/appStoreVersionLocalizations': { data: [{ id: 'loc-fr', attributes: { locale: 'fr-FR', whatsNew: null } }] },
    'PATCH /v1/appStoreVersionLocalizations/loc-fr': { data: {} },
    'GET /v1/reviewSubmissions': { data: [{ id: 'old', attributes: { state: 'COMPLETE' } }] },
    'POST /v1/reviewSubmissions': { data: { id: 'sub', attributes: { state: 'READY_FOR_REVIEW' } } },
    'POST /v1/reviewSubmissionItems': { data: {} },
    'PATCH /v1/reviewSubmissions/sub': { data: { id: 'sub', attributes: { state: 'WAITING_FOR_REVIEW' } } },
  });
  const result = await step(fake.api);

  assert.equal(result.action, 'wait');
  assert.deepEqual(fake.writes(), [
    'POST /v1/appStoreVersions',
    'PATCH /v1/appStoreVersions/2/relationships/build',
    'POST /v1/appStoreReviewDetails',
    'PATCH /v1/appStoreVersionLocalizations/loc-fr',
    'POST /v1/reviewSubmissions',
    'POST /v1/reviewSubmissionItems',
    'PATCH /v1/reviewSubmissions/sub',
  ]);
  const body = (path) => fake.calls.find((c) => c.method !== 'GET' && c.path === path).body.data;
  const created = body('/v1/appStoreVersions');
  assert.deepEqual(created.attributes, {
    platform: 'IOS',
    versionString: '2.6.18',
    reviewType: 'NOTARIZATION',
    releaseType: 'AFTER_APPROVAL',
    copyright: '2026 Movix',
  });
  assert.deepEqual(fake.calls.find((c) => c.path === '/v1/appStoreVersions/2/relationships/build').body,
    { data: { type: 'builds', id: 'build-55' } });
  // Contact et réponses déjà données à Apple suivent la nouvelle version.
  const detail = body('/v1/appStoreReviewDetails').attributes;
  assert.equal(detail.contactEmail, 'a@b.c');
  assert.equal(detail.demoAccountPassword, 'mots de démo');
  assert.match(detail.notes, /Secret phrase[\s\S]*Réponses précédentes$/);
  assert.deepEqual(body('/v1/reviewSubmissions/sub').attributes, { submitted: true });
});

test('a dry run reads everything and stops before the first write', async () => {
  const fake = fakeApi({
    [`GET /v1/apps/${APP_ID}/appStoreVersions`]: { data: [version('1', '2.6.17', 'READY_FOR_DISTRIBUTION')] },
    'GET /v1/builds': { data: [build('VALID')] },
  });
  await assert.rejects(step(readOnly(fake.api)), (error) => error instanceof DryRunStop
    && error.message === 'POST /v1/appStoreVersions');
  assert.deepEqual(fake.writes(), []);
});

test('an older version still in review makes the new one wait', async () => {
  const fake = fakeApi({
    [`GET /v1/apps/${APP_ID}/appStoreVersions`]: {
      data: [version('1', '2.6.17', 'WAITING_FOR_REVIEW'), version('0', '2.6.16', 'READY_FOR_DISTRIBUTION')],
    },
  });
  const result = await step(fake.api);
  assert.equal(result.action, 'wait');
  assert.equal(result.appleIssue, undefined);
  assert.deepEqual(fake.writes(), []);
});

test('a version rejected by Apple asks a human to answer', async () => {
  const fake = fakeApi({
    [`GET /v1/apps/${APP_ID}/appStoreVersions`]: { data: [version('2', '2.6.18', 'REJECTED')] },
  });
  const result = await step(fake.api);
  assert.equal(result.action, 'wait');
  assert.deepEqual(result.appleIssue, { version: '2.6.18', state: 'REJECTED' });
});

test('a notarized version is processed by AltStore, then published', async () => {
  const fake = fakeApi({
    [`GET /v1/apps/${APP_ID}/appStoreVersions`]: { data: [version('2', '2.6.18', 'READY_FOR_DISTRIBUTION')] },
    'GET /v1/appStoreVersions/2/alternativeDistributionPackage': { data: { id: 'adp-2' } },
    'GET /v1/alternativeDistributionPackages/adp-2/versions': { data: [{ id: 'v1', attributes: { state: 'COMPLETED' } }] },
  });
  const requested = [];
  let polls = 0;
  const altstore = {
    status: async () => (requested.length === 0 ? null
      : (polls += 1) < 2 ? { status: 'pending' }
        : { status: 'success', downloadURL: 'https://example.test/adp.zip', downloadExpired: false }),
    request: async (id) => requested.push(id),
  };
  const result = await step(fake.api, { altstore });
  assert.deepEqual(requested, ['adp-2']);
  assert.equal(result.action, 'publish');
  assert.equal(result.adpId, 'adp-2');
  assert.deepEqual(fake.writes(), []);
});

test('after the upload, the build is awaited until Apple has processed it', async () => {
  let reads = 0;
  const fake = fakeApi({
    [`GET /v1/apps/${APP_ID}/appStoreVersions`]: { data: [version('1', '2.6.17', 'READY_FOR_DISTRIBUTION')] },
    'GET /v1/builds': () => ({ data: (reads += 1) === 1 ? [] : [build(reads === 2 ? 'PROCESSING' : 'INVALID')] }),
  });
  await assert.rejects(step(fake.api, { afterUpload: true }), /refusé par Apple : INVALID/);
  assert.equal(reads, 3);
});
