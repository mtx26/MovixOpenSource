/** Âge d'un message, commun au site et à LG ; Android TV et Apple TV jouent les mêmes cas : `tests/fixtures/commentaires.json`. */
export interface TimeAgo {
  unit: 'now' | 'minutes' | 'hours' | 'days' | 'date';
  count: number;
}

/** Plus de sept jours : la date elle-même se lit mieux. */
export function timeAgo(at: number, now = Date.now()): TimeAgo {
  const minutes = Math.floor((now - at) / 60000);
  const hours = Math.floor(minutes / 60);
  const days = Math.floor(hours / 24);
  if (days > 7) return { unit: 'date', count: 0 };
  if (days > 0) return { unit: 'days', count: days };
  if (hours > 0) return { unit: 'hours', count: hours };
  return minutes > 0 ? { unit: 'minutes', count: minutes } : { unit: 'now', count: 0 };
}
