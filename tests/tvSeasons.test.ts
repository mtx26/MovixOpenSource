import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { countedSeasons, localDay, shownSeasons } from '../src/utils/tvSeasons.ts';

const cases = JSON.parse(readFileSync(new URL('./fixtures/saisons.json', import.meta.url), 'utf8'));
const numbers = (seasons: Array<{ season_number: number }>) => seasons.map((season) => season.season_number);
for (const { name, today, show, seasons, tabs, counted } of cases) {
  test(`saisons : ${name}`, () => {
    assert.deepEqual(numbers(shownSeasons(seasons)), tabs);
    assert.deepEqual(numbers(countedSeasons({ ...show, seasons }, today)), counted);
  });
}
test('saisons : fiche sans liste de saisons', () => assert.deepEqual(countedSeasons({}), []));
test('jour de l’appareil', () => assert.equal(localDay(new Date(2027, 0, 5, 23, 59).getTime()), '2027-01-05'));
