// Équipe d'un titre. Module commun au site et à l'appli LG (`app-webos`) : sans import ni DOM.

/** Membre de l'équipe TMDB (`credits.crew`) : une ligne par métier. */
export interface DetailsCrewMember {
  id: number;
  name: string;
  job: string;
  profile_path: string | null;
}

/** Membre de l'équipe avec tous ses métiers réunis. */
export interface DetailsGroupedCrewMember {
  id: number;
  name: string;
  jobs: string[];
  profile_path: string | null;
}

/** TMDB rend une ligne par métier : on réunit les métiers de chaque personne. */
export function groupDetailsCrew(crew: DetailsCrewMember[]): DetailsGroupedCrewMember[] {
  const grouped = new Map<number, DetailsGroupedCrewMember>();
  for (const member of crew) {
    const existing = grouped.get(member.id);
    if (!existing) {
      grouped.set(member.id, {
        id: member.id,
        name: member.name,
        jobs: [member.job],
        profile_path: member.profile_path,
      });
    } else if (!existing.jobs.includes(member.job)) {
      existing.jobs.push(member.job);
    }
  }
  return Array.from(grouped.values());
}
