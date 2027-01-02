import './setup';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import cases from '../../tests/fixtures/page-4k.json';
import { estimateRates, soonState } from '../../src/components/uhd/uhdProgress';
import { readUhdBoard } from '../../src/utils/uhdBoard';
import { moreTitles } from '../src/app/lib/uhd';

const steps = ([download, transfer, encoding, eta]: any[]) => ({ download, transfer, encoding, eta });
for (const c of cases.liste as any[])
  test(c.nom, () => {
    const b = readUhdBoard(c.reponse);
    const key = (x: any) => `${x.kind}:${x.tmdb}`;
    assert.deepEqual(
      { quality: b.quality, qualities: b.qualities, available: b.available.map((x) => [key(x), x.best || null]), upcoming: b.upcoming.map((x) => [key(x), x.download, x.transfer, x.encoding, x.eta]) },
      c.attendu,
    );
  });
for (const c of cases.bientot as any[])
  test(c.nom, () => {
    const rates = estimateRates(c.avant && { steps: steps(c.avant), at: 0 }, { steps: steps(c.maintenant), at: c.secondes * 1000 });
    assert.deepEqual(soonState(steps(c.maintenant), rates), { unit: c.etat, count: c.nombre });
  });
test('une rangée se lit par paquets, et continue tant que le profil limité a trop peu de titres', async () => {
  const titles: any[] = Array.from({ length: 70 }, (_x, n) => ({ kind: 'movie', tmdb: n + 1, title: `${n + 1}` }));
  const fifth = async (all: any[]) => all.filter((i) => i.id % 5 === 0);
  const one = await moreTitles({ titles, items: [], next: 0 }, fifth);
  assert.deepEqual([one.items.length, one.next], [12, 60]);
  const two = await moreTitles(one, fifth);
  assert.deepEqual([two.items.length, two.next >= 70], [14, true]);
});
