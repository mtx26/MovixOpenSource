import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import ts from 'typescript';

// Modules purs : transpilés et évalués sans Vite.
function loadModule<T>(file: string, modules: Record<string, unknown> = {}): T {
  const code = ts.transpileModule(readFileSync(new URL(file, import.meta.url), 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, esModuleInterop: true },
  }).outputText;
  const module = { exports: {} };
  new Function('module', 'exports', 'require', code)(module, module.exports, (name: string) => modules[name]);
  return module.exports as T;
}

const catalog = JSON.parse(readFileSync(new URL('../src/data/rows.json', import.meta.url), 'utf8'));
const rows = loadModule<typeof import('../src/utils/homeRows.ts')>('../src/utils/homeRows.ts', {
  '../data/rows.json': catalog, './browserStorage': {},
});
const { videoQualityLabel } = loadModule<typeof import('../src/utils/videoQuality.ts')>('../src/utils/videoQuality.ts');
const years = loadModule<typeof import('../src/utils/yearFilter.ts')>('../src/utils/yearFilter.ts');
const stored = (values: Record<string, string>) => rows.readHomeRows((key) => values[key] ?? null);

// Mêmes cas que HomePrefsTests.swift.
test('accueil : sans réglage, toutes les rangées dans l’ordre d’office', () => {
  assert.deepEqual(rows.visibleHomeRows(stored({})), rows.DEFAULT_HOME);
  assert.deepEqual(rows.DEFAULT_HOME.filter((id) => !['reprendre', 'equipe'].includes(id)), catalog.pages.home);
});

test('accueil : les rangées choisies d’abord, puis les autres, sans les cachées ni les inconnues', () => {
  const extra = catalog.homeExtras[0];
  const shown = rows.visibleHomeRows({ order: [extra, 'films', 'inconnue', extra], hidden: ['plateformes'] });
  assert.deepEqual(shown.slice(0, 2), [extra, 'films']);
  assert.equal(shown.includes('plateformes') || shown.includes('inconnue'), false);
  assert.equal(shown.length, rows.DEFAULT_HOME.length);
});

test('accueil : tout caché redonne la disposition d’office', () => {
  assert.deepEqual(rows.visibleHomeRows(rows.customHomeRows(rows.homeOrder(stored({})), [])), rows.DEFAULT_HOME);
});

test('accueil : le réglage écrit par l’écran redonne exactement ce qui est visible', () => {
  const order = rows.homeOrder({ order: ['films', 'films'], hidden: [] });
  assert.equal(new Set(order).size, order.length);
  assert.deepEqual(rows.visibleHomeRows(rows.customHomeRows(order, [order[5], order[1]])), [order[1], order[5]]);
});

test('accueil : ancien réglage des plateformes repris, valeur illisible ignorée', () => {
  const old = { settings_hide_streaming_platforms: 'true' };
  assert.equal(rows.visibleHomeRows(stored(old)).includes('plateformes'), false);
  assert.equal(rows.visibleHomeRows(stored({ ...old, settings_home_rows: '{"order":[],"hidden":[]}' })).includes('plateformes'), true);
  for (const bad of ['pas du json', 'null', '{"order":3,"hidden":[1]}']) {
    assert.deepEqual(rows.visibleHomeRows(stored({ settings_home_rows: bad })), rows.DEFAULT_HOME);
  }
});

test('qualité : la classe standard la plus proche, largeur comprise', () => {
  assert.equal(videoQualityLabel(1920, 1080), '1080p');
  assert.equal(videoQualityLabel(1920, 872), '1080p');
  assert.equal(videoQualityLabel(1024, 576), '576p');
  assert.equal(videoQualityLabel(0, 0), null);
});

test('année : décennie par dates, sans dépasser aujourd’hui', () => {
  assert.deepEqual(years.yearParams('1990s', 'movie', '2027-01-02'), { 'primary_release_date.gte': '1990-01-01', 'primary_release_date.lte': '1999-12-31' });
  assert.deepEqual(years.yearParams('2020s', 'tv', '2027-01-02'), { 'first_air_date.gte': '2020-01-01', 'first_air_date.lte': '2027-01-02' });
  assert.deepEqual(years.yearParams('1994', 'tv', '2027-01-02'), { first_air_date_year: '1994' });
  assert.equal(years.matchesYear('1999-12-31', '1990s') && years.matchesYear('1994-05-01', '1994'), true);
  assert.equal(years.matchesYear('2000-01-01', '1990s') || years.matchesYear(null, '1990s') || years.matchesYear('1995-01-01', '1994'), false);
  const options = years.yearOptions(2027, (year) => `Années ${year}`);
  assert.deepEqual([options[0].value, options[10].value, options[11].value, options.at(-1)?.value], ['2020s', '1920s', '2027', '1870']);
});
