process.env.TZ = 'Europe/Brussels';
import './setup';
import strings from 'virtual:strings';
import { deepStrictEqual, strictEqual } from 'node:assert';
import { test } from 'node:test';
import { exactAirTime, needsAirTime, upcomingDay } from '../../src/utils/episodeDates';
import { localDay } from '../../src/utils/tvSeasons';
import { airing } from '../src/app/lib/i18n';
import cases from '../../tests/fixtures/heure-de-sortie.json';

Object.assign(strings.fr, { airing_today: 'À venir · aujourd’hui à %s', airing_tomorrow: 'À venir · demain à %s', airing_at: 'À venir · %1$s à %2$s' });
for (const c of cases) {
  test(`heure de sortie : ${c.name}`, () => {
    const now = Date.parse(c.now);
    const today = localDay(now);
    strictEqual(needsAirTime(c.airDate, today), c.needsTime);
    const instant = c.needsTime ? exactAirTime(c) : null;
    if (instant === null) return strictEqual(!!upcomingDay(c.airDate, today), !!c.fr);
    deepStrictEqual(airing(instant, now), c.fr || '');
  });
}
