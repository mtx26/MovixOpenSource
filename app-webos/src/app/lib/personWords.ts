import { DEPARTMENT_KEYS, personGenderContext } from '../../../../src/components/details/person/personWords';
import { t, tmdbLang } from './i18n';

/** Mot accordé au genre TMDB s'il existe, sinon le mot de base. */
function agreed(key: string, gender: number): string {
  const context = personGenderContext(gender);
  const word = context ? t(`${key}_${context}`) : '';
  return context && word !== `${key}_${context}` ? word : t(key);
}

/** « 27 décembre 1995 » ; vide sans date lisible. */
function longDay(day: string): string {
  const [y, m, d] = day.split('-').map(Number);
  return y && m && d ? new Date(y, m - 1, d).toLocaleDateString(tmdbLang(), { day: 'numeric', month: 'long', year: 'numeric' }) : '';
}

/** « Née le 27 décembre 1995 », « Né le … · Mort le … ». */
export const life = (p: { born: string; died: string; gender: number }): string =>
  [['person_born', longDay(p.born)], ['person_died', longDay(p.died)]]
    .filter(([, day]) => day)
    .map(([key, day]) => agreed(key, p.gender).replace('%s', day))
    .join(' · ');

/** « Actrice », « Réalisateur »… ; un métier inconnu garde le mot de TMDB. */
export function profession(p: { department: string; gender: number }): string {
  const key = DEPARTMENT_KEYS[p.department];
  return key ? agreed(`person_job_${key.replace(/[A-Z]/g, (c) => `_${c.toLowerCase()}`)}`, p.gender) : p.department;
}
