import './setup';
import { deepStrictEqual as same } from 'node:assert';
import { test } from 'node:test';
import cases from '../../tests/fixtures/commentaires.json';
import { timeAgo } from '../../src/utils/timeAgo';
import { commentsOn, toComments } from '../src/app/lib/comments';
import * as store from '../src/app/lib/store';

for (const c of cases.age) test(c.nom, () => same(timeAgo(Date.parse(c.at), Date.parse(c.now)), { unit: c.unit, count: c.count }));
for (const c of cases.lecture) test(c.nom, () => same(toComments([c.raw]), c.comment ? [c.comment] : []));
for (const c of cases.montres)
  test(c.nom, () => {
    Object.keys(store.all()).forEach((k) => store.set(k, null, true));
    Object.entries(c.values).forEach(([k, v]) => store.set(k, v, true));
    if (c.age) store.setJson('tv_account', { token: 'x', userType: 'oauth', userId: 'u', profileId: 'p', name: 'Enfant', avatar: null, age: c.age });
    same(commentsOn(), c.shown);
  });
