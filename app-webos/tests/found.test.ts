import './setup';
import { strictEqual, deepStrictEqual as same } from 'node:assert';
import { test } from 'node:test';
import cases from '../../tests/fixtures/recherche.json';
import * as found from '../src/app/lib/found';

const checks: { [rule: string]: (c: any) => void } = {
  people: (c) => same(found.people(c.query, c.found).map((p) => p.id), c.ids),
  job: (c) => strictEqual(found.job(c.person), c.job),
  sagaIds: (c) => same(found.sagaIds(c.found), c.ids),
  sagaShown: (c) => strictEqual(found.sagaShown(c.posters.map((poster: string | null) => ({ poster }))), c.shown),
};
for (const rule of Object.keys(checks)) for (const c of (cases as any)[rule]) test(c.name, () => checks[rule](c));
