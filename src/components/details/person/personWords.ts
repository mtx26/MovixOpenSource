// Sans i18next : repris aussi par l'appli LG.
import { ACTING } from './personCredits';

/** Départements TMDB traduits (`details.person.department.*`) ; les autres s'affichent tels quels. */
export const DEPARTMENT_KEYS: Record<string, string> = {
  [ACTING]: 'acting',
  Directing: 'directing',
  Writing: 'writing',
  Production: 'production',
  Creator: 'creator',
  Sound: 'sound',
  Camera: 'camera',
  Editing: 'editing',
  Art: 'art',
  'Costume & Make-Up': 'costume',
  'Visual Effects': 'visualEffects',
  Lighting: 'lighting',
  Crew: 'crew',
};

/**
 * Contexte i18next du genre TMDB (1 femme, 2 homme, 3 non binaire) :
 * « Actrice », « Née le », « Interprète »… Genre inconnu (0) : le mot de base.
 */
export function personGenderContext(gender: number): 'female' | 'male' | 'neutral' | undefined {
  if (gender === 1) return 'female';
  if (gender === 2) return 'male';
  if (gender === 3) return 'neutral';
  return undefined;
}
