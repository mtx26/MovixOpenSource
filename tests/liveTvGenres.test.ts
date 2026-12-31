import assert from 'node:assert/strict';
import test from 'node:test';
import { genresByCount } from '../src/utils/liveTvPrefs.ts';

test('genres du plus fourni au moins fourni, comme sur les télés', () => {
  assert.deepEqual(genresByCount(['News', 'Sports', null, 'Sports', undefined, '']), ['Sports', 'News']);
});

test('à égalité, ordre alphabétique', () => {
  assert.deepEqual(genresByCount(['Music', 'Kids']), ['Kids', 'Music']);
});
