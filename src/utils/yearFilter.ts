// Filtre « Année » : une année (« 1994 ») ou une décennie (« 1990s »). Module sans import : testé par node --test.

export const isDecade = (year: string): boolean => /^(19|20)\d0s$/.test(year);

/** La date `YYYY-MM-DD` tombe dans l'année ou la décennie choisie. */
export const matchesYear = (date: string | null | undefined, year: string): boolean =>
  Boolean(date) && date!.startsWith(isDecade(year) ? year.slice(0, 3) : year);

/** Paramètres de `discover` ; une décennie en cours s'arrête à `today`. */
export function yearParams(year: string, mediaType: 'movie' | 'tv', today: string): Record<string, string> {
  if (!isDecade(year)) return { [mediaType === 'movie' ? 'primary_release_year' : 'first_air_date_year']: year };
  const date = mediaType === 'movie' ? 'primary_release_date' : 'first_air_date';
  const last = `${year.slice(0, 3)}9-12-31`;
  return { [`${date}.gte`]: `${year.slice(0, 4)}-01-01`, [`${date}.lte`]: last < today ? last : today };
}

/** Décennies depuis 1920, puis années depuis 1870 : la même liste partout. */
export function yearOptions(currentYear: number, decadeLabel: (year: number) => string): { value: string; label: string }[] {
  const decade = Math.floor(currentYear / 10);
  return [
    ...Array.from({ length: decade - 191 }, (_, i) => (decade - i) * 10).map((year) => ({ value: `${year}s`, label: decadeLabel(year) })),
    ...Array.from({ length: currentYear - 1869 }, (_, i) => ({ value: String(currentYear - i), label: String(currentYear - i) })),
  ];
}
