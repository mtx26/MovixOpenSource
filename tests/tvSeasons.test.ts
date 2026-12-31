import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { countedSeasons } from '../src/utils/tvSeasons.ts';

const cases = JSON.parse(readFileSync(new URL('./fixtures/saisons.json', import.meta.url), 'utf8'));
for (const { name, seasons, expected } of cases) {
  test(`saisons : ${name}`, () => {
    assert.deepEqual(countedSeasons(seasons).map((season) => season.season_number), expected);
  });
}
test('saisons : fiche sans liste de saisons', () => assert.deepEqual(countedSeasons(undefined), []));
