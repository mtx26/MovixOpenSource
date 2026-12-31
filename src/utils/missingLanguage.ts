// Langue voulue absente. Module commun au site et à l'appli LG (`app-webos`) :
// sans import ni DOM. Android TV a la même règle dans `SourceSelector.kt`.
// Cas communs : `tests/fixtures/sources.json`.

/**
 * Vrai s'il faut dire « Pas de VF, lecture en VOSTFR. » : la source lancée est
 * dans une autre langue, et aucune source trouvée n'est dans la langue voulue.
 * @param known langues de toutes les sources trouvées, même celles qui ne se lisent pas ici
 */
export const isLanguageMissing = (prefer: string, launched: string, known: string[]): boolean =>
  launched !== prefer && launched !== 'UNKNOWN' && known.indexOf(prefer) < 0;
