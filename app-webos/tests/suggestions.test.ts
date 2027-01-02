import assert from 'node:assert/strict';
import { test } from 'node:test';
import cases from '../../tests/fixtures/suggestions.json';
import { questions, SuggestionAnswers, suggestionSearches } from '../../src/utils/suggestionQuiz';

const answersOf = (given: { [id: string]: string[] }): SuggestionAnswers => {
  const all: SuggestionAnswers = {};
  questions.forEach((q) => given[q.id] && (all[q.id] = q.options.filter((o) => given[q.id].indexOf(o.value) >= 0)));
  return all;
};
for (const c of cases.recherches as any[]) test(c.nom, () => assert.deepEqual(suggestionSearches(answersOf(c.answers), new Date(c.now)), c.searches));
