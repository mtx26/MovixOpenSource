import './setup';
import { deepStrictEqual as same } from 'node:assert';
import strings from 'virtual:strings';
import { test } from 'node:test';
import { cases } from '../../tests/fixtures/filmographie.json';
import { life, profession } from '../src/app/lib/personWords';
import { setPrefs } from '../src/app/lib/store';
import { filmography, keyOf } from '../src/app/lib/tmdb';
import { routes } from '../src/service/sources';

for (const c of cases) test(`filmographie : ${c.name}`, () => {
  const f = filmography(c.person);
  same([f.played.map(keyOf), f.made.map(keyOf), f.madeFirst], [c.played, c.made, c.madeFirst]);
});

test('naissance et métier, accordés au genre comme sur le site', () => {
  // Les textes sont vides dans les tests : ceux d'une seule langue suffisent à voir l'accord.
  const words: { [k: string]: string } = {
    person_born: 'Naissance : %s', person_born_male: 'Né le %s', person_born_female: 'Née le %s', person_died: 'Décès : %s', person_died_female: 'Morte le %s',
    person_job_acting: 'Acteur', person_job_acting_female: 'Actrice', person_job_acting_neutral: 'Interprète', person_job_directing_female: 'Réalisatrice', person_job_visual_effects: 'Effets visuels',
  };
  Object.assign((strings as any).fr, words);
  setPrefs({ lang: 'fr' });
  same(life({ born: '1995-12-27', died: '', gender: 3 }), 'Naissance : 27 décembre 1995');
  same(life({ born: '1995-12-27', died: '', gender: 2 }), 'Né le 27 décembre 1995');
  same(life({ born: '1995-12-27', died: '2020-03-03', gender: 1 }), 'Née le 27 décembre 1995 · Morte le 3 mars 2020');
  same(life({ born: '', died: '', gender: 1 }), '');
  same(['Acting', 'Directing', 'Visual Effects', 'Puppets', ''].map((department) => profession({ department, gender: 1 })), ['Actrice', 'Réalisatrice', 'Effets visuels', 'Puppets', '']);
  same([0, 2, 3].map((gender) => profession({ department: 'Acting', gender })), ['Acteur', 'Acteur', 'Interprète']);
});

test('« Encore » ne lit que ses propres liens', () => {
  same(routes({ type: 'movie', tmdbId: 299534, linksId: '1825463' }).map((r) => r.path), ['api/links/movie/1825463']);
});
