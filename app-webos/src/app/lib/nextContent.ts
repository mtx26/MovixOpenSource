import { NEXT_CONTENT_KEY, NextContentPrefs, parseNextContentPrefs } from '../../../../src/utils/nextContentPrefs';
import * as store from './store';

/** Quand proposer l'épisode suivant, et quand le lancer : réglage du site, suivi d'un appareil à l'autre. */
export const nextContent = (): NextContentPrefs => parseNextContentPrefs(store.json(NEXT_CONTENT_KEY, null));
/** Les autres champs restent : le site y range aussi l'affichage de sa proposition. */
export const setNextContent = (changes: Partial<NextContentPrefs>) => store.setJson(NEXT_CONTENT_KEY, { ...store.json<object>(NEXT_CONTENT_KEY, {}), ...changes });
