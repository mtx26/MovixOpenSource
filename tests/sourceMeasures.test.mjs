import assert from 'node:assert/strict';
import test from 'node:test';
import { build } from 'esbuild';

// Mesure des sources : une seule fois par lien, 4 s au plus avant le lancement, deux à la fois ensuite.

globalThis.localStorage = { getItem: () => null, setItem() {}, removeItem() {} };
globalThis.window = new EventTarget();
/** Vidéos ouvertes par les mesures : chaque essai répond à leur place. */
const opened = [];
globalThis.document = {
  createElement: () => {
    const video = { removeAttribute() {}, load() {} };
    Object.defineProperty(video, 'src', { set: (url) => opened.push({ url, video }) });
    return video;
  },
};
const answer = (url, height) => {
  const { video } = opened.find((one) => one.url === url);
  if (height) video.onloadedmetadata.call(null, Object.assign(video, { videoWidth: 0, videoHeight: height }));
  else video.onerror();
};
const bundle = await build({
  stdin: {
    contents: "export * from './src/utils/sourceQualitySort.ts'; export * from './src/utils/sourceQuality.ts';",
    resolveDir: process.cwd(),
    loader: 'ts',
  },
  bundle: true, format: 'esm', platform: 'neutral', mainFields: ['module', 'main'], write: false,
  define: { 'import.meta.env': '{}' },
});
const mod = await import(`data:text/javascript;base64,${Buffer.from(bundle.outputFiles[0].text).toString('base64')}`);
const urls = () => opened.map(({ url }) => url);
const tick = () => new Promise((resolve) => setImmediate(resolve));
const link = (name) => `https://media.test/${name}.mp4`;
const launch = (...names) => mod.sortSourcesByQuality({ nexus_hls: [], bravo: [], mp4: names.map((name) => ({ url: link(name) })) });

test.beforeEach(() => { mod.stopMeasuring(); opened.length = 0; });

test('le lancement attend 4 s au plus, et la mesure lente continue sans être dite muette', async (t) => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  const sorting = launch('lent', 'bas', 'haut');
  answer(link('bas'), 480);
  answer(link('haut'), 1080);
  t.mock.timers.tick(4000);
  const { mp4 } = await sorting;
  assert.deepEqual(mp4.map(({ url }) => url), [link('haut'), link('bas'), link('lent')]);
  assert.equal(mod.getMeasure(link('lent')), 'pending');
  answer(link('lent'), 720);
  await tick();
  assert.equal(mod.measuredHeight(link('lent')), 720);
});

test('un deuxième lancement attend les mesures déjà en cours', async () => {
  const both = [launch('un', 'deux'), launch('un', 'deux')];
  assert.equal(opened.length, 2);
  answer(link('un'), 480);
  answer(link('deux'), 1080);
  for (const { mp4 } of await Promise.all(both)) assert.equal(mp4[0].url, link('deux'));
});

test('un lien sans réponse après 12 s est muet', async (t) => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  mod.measureInBackground([{ url: link('muet') }]);
  t.mock.timers.tick(12000);
  await tick();
  assert.equal(mod.getMeasure(link('muet')), 'dead');
});

test('après le lancement : deux à la fois, jamais deux fois le même lien', async () => {
  const probes = ['a', 'b', 'c', 'a'].map((name) => ({ url: link(name) }));
  mod.measureInBackground(probes);
  mod.measureInBackground(probes);
  assert.deepEqual(urls(), [link('a'), link('b')]);
  assert.equal(mod.getMeasure(link('c')), 'pending');
  answer(link('a'), 1080);
  await tick();
  assert.deepEqual(urls(), [link('a'), link('b'), link('c')]);
  mod.measureInBackground(probes);
  assert.equal(opened.length, 3);
});

test('en quittant l’épisode, tout s’arrête et un lien muet a une nouvelle chance', async () => {
  mod.measureInBackground(['1', '2', '3', '4'].map((name) => ({ url: link(name) })));
  answer(link('1'), 1080);
  answer(link('2'), 0);
  await tick();
  assert.equal(mod.getMeasure(link('2')), 'dead');
  mod.stopMeasuring();
  await tick();
  assert.equal(opened.length, 4);
  assert.deepEqual(['1', '2', '3', '4'].map((name) => mod.getMeasure(link(name))), [[1080], undefined, undefined, undefined]);
  mod.measureInBackground([{ url: link('2') }]);
  assert.equal(opened.length, 5);
});

test('ce que le lecteur a vu prime sur une mesure en cours', async () => {
  mod.measureInBackground([{ url: link('lu') }]);
  mod.setMeasure(link('lu'), [1080]);
  answer(link('lu'), 0);
  await tick();
  assert.equal(mod.measuredHeight(link('lu')), 1080);
});
