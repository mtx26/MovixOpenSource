import './setup';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import cases from '../../tests/fixtures/episode-suivant.json';
import { isNextContentDue, NEXT_CONTENT_KEY, parseNextContentPrefs } from '../../src/utils/nextContentPrefs';
import { setNextContent } from '../src/app/lib/nextContent';
import * as store from '../src/app/lib/store';

for (const c of cases.lire as any[])
  test(c.name, () => {
    const { display, ...read } = parseNextContentPrefs(c.stored);
    assert.deepEqual(read, c.expected);
  });
for (const c of cases.moment as any[]) test(c.name, () => assert.equal(isNextContentDue(parseNextContentPrefs(c.stored), c.creditsStart, c.position, c.duration), c.due));
for (const c of cases.ecrire as any[])
  test(c.name, () => {
    store.setJson(NEXT_CONTENT_KEY, c.stored);
    setNextContent(c.changes);
    assert.deepEqual(store.json(NEXT_CONTENT_KEY, null), c.saved);
  });
