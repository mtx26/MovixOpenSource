import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import test from 'node:test';

const generatorPath = fileURLToPath(
  new URL('../scripts/generate-ios-pal-source.mjs', import.meta.url),
);

const info = {
  CFBundleIdentifier: 'com.example.movix',
  CFBundleShortVersionString: '9.9.9',
  CFBundleVersion: '42',
  MinimumOSVersion: '15.6',
  CFBundleName: 'Movix',
  NSLocalNetworkUsageDescription: 'Chromecast',
  NSCameraUsageDescription: 'Camera',
};

const entitlements = {
  'application-identifier': 'TEAM.com.example.movix',
  'com.apple.developer.team-identifier': 'TEAM',
  'com.apple.developer.networking.networkextension': ['dns-settings'],
  'com.apple.developer.associated-domains': ['applinks:example.test'],
  'keychain-access-groups': ['TEAM.com.example.movix'],
};

// Reproduit un ADP : manifest et signature à la racine, variantes .ipa dans
// un sous-dossier.
async function makeFixture(dir, { files } = {}) {
  const adp = join(dir, 'adp');
  await mkdir(join(adp, 'variant'), { recursive: true });
  const layout = files ?? {
    'manifest.json': '{"a":1}',
    signature: 'sig',
    'variant/11111111-1111-1111-1111-111111111111.ipa': 'x'.repeat(10),
    'variant/22222222-2222-2222-2222-222222222222.ipa': 'x'.repeat(30),
  };
  for (const [name, content] of Object.entries(layout)) {
    await mkdir(join(adp, name, '..'), { recursive: true });
    await writeFile(join(adp, name), content);
  }
  const infoPath = join(dir, 'info.json');
  const entitlementsPath = join(dir, 'entitlements.json');
  await writeFile(infoPath, JSON.stringify(info));
  await writeFile(entitlementsPath, JSON.stringify(entitlements));
  return { adp, infoPath, entitlementsPath, output: join(dir, 'pal.json') };
}

function run(fixture, overrides = {}) {
  return execFileSync(process.execPath, [generatorPath], {
    stdio: 'pipe',
    env: {
      ...process.env,
      IOS_PAL_ADP_DIR: fixture.adp,
      IOS_PAL_INFO_PATH: fixture.infoPath,
      IOS_PAL_ENTITLEMENTS_PATH: fixture.entitlementsPath,
      IOS_PAL_MARKETPLACE_ID: '1234567890',
      IOS_PAL_ASSET_BASE_URL: 'https://example.test/download/ios-pal-v9.9.9-42/',
      IOS_SOURCE_ICON_URL: 'https://example.test/icon-1024.png',
      IOS_SOURCE_NOTES_URL: 'https://example.test/releases/tag/ios-pal-v9.9.9-42',
      IOS_SOURCE_DATE: '2026-01-02T03:04:05+02:00',
      IOS_PAL_OUTPUT: fixture.output,
      ...overrides,
    },
  });
}

test('pal source describes the notarized ADP from the app it contains', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'movix-pal-source-'));
  try {
    const fixture = await makeFixture(dir);
    run(fixture);
    const source = JSON.parse(await readFile(fixture.output, 'utf8'));

    // Clé primaire distincte de la source Classic, figée pour toujours.
    assert.equal(source.identifier, 'com.movix.source.pal');
    const app = source.apps[0];
    assert.equal(app.bundleIdentifier, 'com.example.movix');
    assert.equal(app.marketplaceID, '1234567890');

    const latest = app.versions[0];
    assert.equal(latest.version, '9.9.9');
    assert.equal(latest.buildVersion, '42');
    assert.equal(latest.minOSVersion, '15.6');
    assert.equal(latest.date, '2026-01-02');
    // La variante la plus lourde, pour ne pas sous-estimer le téléchargement.
    assert.equal(latest.size, 30);

    const base = 'https://example.test/download/ios-pal-v9.9.9-42/';
    assert.deepEqual(latest.assetURLs, {
      manifest: `${base}manifest.json`,
      signature: `${base}signature`,
      '11111111-1111-1111-1111-111111111111': `${base}11111111-1111-1111-1111-111111111111.ipa`,
      '22222222-2222-2222-2222-222222222222': `${base}22222222-2222-2222-2222-222222222222.ipa`,
    });
    assert.equal(latest.downloadURL, latest.assetURLs.manifest);

    // Tout ce que porte le binaire, sauf les deux identifiants implicites.
    assert.deepEqual(app.appPermissions.entitlements, [
      'com.apple.developer.associated-domains',
      'com.apple.developer.networking.networkextension',
      'keychain-access-groups',
    ]);
    assert.deepEqual(app.appPermissions.privacy, {
      NSCameraUsageDescription: 'Camera',
      NSLocalNetworkUsageDescription: 'Chromecast',
    });
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

// AltStore PAL cherche la version installée dans `versions` ; sans elle, il
// la croit à jour et ne propose pas la mise à jour.
test('pal source keeps the versions already published after the new one', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'movix-pal-source-'));
  try {
    const fixture = await makeFixture(dir);
    await writeFile(fixture.output, JSON.stringify({
      apps: [{
        versions: [
          { version: '9.9.9', buildVersion: '42', downloadURL: 'https://example.test/stale' },
          { version: '9.9.8', buildVersion: '41', downloadURL: 'https://example.test/old' },
        ],
      }],
    }));
    run(fixture);
    const { versions } = JSON.parse(await readFile(fixture.output, 'utf8')).apps[0];
    assert.deepEqual(
      versions.map((v) => [v.version, v.buildVersion, v.downloadURL]),
      [
        ['9.9.9', '42', 'https://example.test/download/ios-pal-v9.9.9-42/manifest.json'],
        ['9.9.8', '41', 'https://example.test/old'],
      ],
    );
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test('pal source generator refuses inputs that would publish a broken source', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'movix-pal-source-'));
  try {
    const fixture = await makeFixture(dir);
    const cases = [
      { IOS_PAL_MARKETPLACE_ID: 'com.movix.app' },
      { IOS_PAL_ASSET_BASE_URL: 'https://example.test/no-trailing-slash' },
      { IOS_PAL_ASSET_BASE_URL: 'http://example.test/' },
      { IOS_PAL_ADP_DIR: join(dir, 'absent') },
      { IOS_PAL_INFO_PATH: join(dir, 'absent.json') },
      { IOS_SOURCE_NOTES_URL: '' },
    ];
    for (const overrides of cases) {
      assert.throws(() => run(fixture, overrides), undefined, `should reject ${JSON.stringify(overrides)}`);
    }
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test('pal source generator refuses an incomplete or ambiguous ADP', async () => {
  const layouts = {
    'no manifest': { signature: 's', 'variant/a.ipa': 'x' },
    'no signature': { 'manifest.json': '{}', 'variant/a.ipa': 'x' },
    'no variant': { 'manifest.json': '{}', signature: 's' },
    // Deux fichiers servis sous la même clé d'assetURLs.
    'duplicate key': { 'manifest.json': '{}', signature: 's', 'variant/a.ipa': 'x', 'other/a.ipa': 'y' },
    // GitHub renommerait cet asset : l'URL annoncée ne servirait rien.
    'unsafe name': { 'manifest.json': '{}', signature: 's', 'variant/a b.ipa': 'x' },
  };
  for (const [label, files] of Object.entries(layouts)) {
    const dir = await mkdtemp(join(tmpdir(), 'movix-pal-source-'));
    try {
      const fixture = await makeFixture(dir, { files });
      assert.throws(() => run(fixture), undefined, `should reject an ADP with ${label}`);
    } finally {
      await rm(dir, { recursive: true, force: true });
    }
  }
});
