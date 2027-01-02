// À part, sans dépendance : l'appli LG reprend cette règle.
interface QuizTitle {
    type: string;
    tmdbId?: number | null;
    title: string;
}

export function wrappedMediaKey(item: QuizTitle): string {
    return `${item.type}:${item.tmdbId ?? item.title}`;
}

/**
 * Les trois affiches de la devinette, dans un ordre stable pour un profil mais
 * différent d'un profil à l'autre. Décalé par l'année seule, l'ordre était le
 * même pour tout le monde : en 2026, la bonne réponse était toujours la 3e.
 */
export function wrappedQuizOptions<T extends QuizTitle>(items: T[]): T[] {
    const options = items.slice(0, 3);
    if (options.length < 3) return options;
    let hash = 0;
    for (const item of options) {
        for (const char of wrappedMediaKey(item)) hash = (hash * 31 + char.codePointAt(0)!) >>> 0;
    }
    const shift = hash % 3;
    return options.map((_, index) => options[(index + shift) % 3]);
}
