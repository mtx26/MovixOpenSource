import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { getNextContentPrefs, isAutoNextEpisodeEnabled, isThresholdReached, saveAutoNextEpisodeEnabled } from '../src/utils/nextContentPrefs.ts';

const prefsWith = (stored: Record<string, string>) => {
  Object.defineProperty(globalThis, 'localStorage', { configurable: true, value: { getItem: (key: string) => stored[key] ?? null } });
  return getNextContentPrefs();
};

test('sans réglage : 10 s au générique, sinon la toute fin de l’épisode', () => {
  const prefs = prefsWith({});
  assert.equal(prefs.trigger, 'segment');
  assert.equal(prefs.autoplaySeconds, 10);
  assert.equal(isThresholdReached(prefs, 2700 - 60, 2700), false);
  assert.equal(isThresholdReached(prefs, 2700 - 25, 2700), true);
  // Vidéo de 10 min : le décompte de 10 s tient avant la fin.
  assert.equal(isThresholdReached(prefs, 600 - 25, 600), true);
});

test('« Désactivée » déjà choisi est gardé', () => {
  assert.equal(prefsWith({ playerNextContent: '{"autoplaySeconds":0}' }).autoplaySeconds, 0);
});

test('ancien seuil : gardé, sans lancement automatique', () => {
  const prefs = prefsWith({ playerNextContentThresholdMode: 'percentage', playerNextContentThresholdValue: '80' });
  assert.deepEqual([prefs.percentage, prefs.autoplaySeconds], [80, 0]);
});

test('épisode suivant automatique : lire le réglage n’écrit rien, le choisir l’écrit', () => {
  const stored = new Map<string, string>();
  Object.defineProperty(globalThis, 'localStorage', { configurable: true, value: {
    getItem: (key: string) => stored.get(key) ?? null, setItem: (key: string, value: string) => stored.set(key, value),
  } });
  assert.equal(isAutoNextEpisodeEnabled(), true);
  assert.equal(stored.size, 0);
  saveAutoNextEpisodeEnabled(false);
  assert.deepEqual([...stored], [['playerAutoNextEpisodePref', 'false']]);
  assert.equal(isAutoNextEpisodeEnabled(), false);
});

test('le lecteur n’enregistre l’épisode suivant automatique que depuis le bouton du réglage', () => {
  const source = readFileSync(new URL('../src/components/HLSPlayer.tsx', import.meta.url), 'utf8');
  assert.doesNotMatch(source, /playerAutoNextEpisodePref/);
  assert.equal(source.match(/saveAutoNextEpisodeEnabled\(/g)?.length, 1);
  assert.match(source, /const chooseAutoNextEpisode = \(enabled: boolean\) => \{\s*setAutoNextEpisodeEnabled\(enabled\);\s*saveAutoNextEpisodeEnabled\(enabled\);\s*\};/);
});
