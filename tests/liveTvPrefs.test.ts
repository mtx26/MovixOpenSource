import assert from 'node:assert/strict';
import test from 'node:test';
import { startCatalog, withoutFavorites } from '../src/utils/liveTvPrefs.ts';

test("retirer une chaîne retire tous ses serveurs : l'étoile s'éteint", () => {
  const favorites = [{ key: 'vavoo:1' }, { key: 'vavoo:2' }, { key: 'vavoo:9' }, { key: 'northlive:1' }];
  assert.deepEqual(withoutFavorites(favorites, ['vavoo:1', 'vavoo:2']), [{ key: 'vavoo:9' }, { key: 'northlive:1' }]);
});

test('dernière liste rouverte si elle existe encore et reste accessible, sinon celle du pays, sinon la première accessible', () => {
  const catalogs = [{ id: 'autre_a' }, { id: 'vavoo_it' }, { id: 'vavoo_fr' }];
  assert.equal(startCatalog(catalogs, 'vavoo_it', () => true, 'vavoo_fr')?.id, 'vavoo_it');
  assert.equal(startCatalog(catalogs, 'autre_a', (id) => id !== 'autre_a', 'vavoo_fr')?.id, 'vavoo_fr');
  assert.equal(startCatalog(catalogs, 'disparue', (id) => id !== 'autre_a', 'vavoo_gb')?.id, 'vavoo_it');
  assert.equal(startCatalog([{ id: 'autre_a' }], null, () => false, 'vavoo_fr')?.id, 'autre_a');
});
