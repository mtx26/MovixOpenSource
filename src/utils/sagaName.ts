// Suffixe que TMDB ajoute au nom : « Harry Potter - Saga », « Alien – Saga »,
// « Harry Potter Collection », « Star Wars - Collection ».
const SAGA_NAME_SUFFIX = /\s*(?:[-–—:]\s*(?:saga|collection)|\s+collection)\s*$/i;

/**
 * Nom à afficher, sans le suffixe TMDB. Le nom complet reste celui du `alt`,
 * de la recherche et des listes enregistrées.
 */
export function stripSagaSuffix(name: string): string {
  const stripped = name.replace(SAGA_NAME_SUFFIX, '').trim();
  return stripped || name;
}
