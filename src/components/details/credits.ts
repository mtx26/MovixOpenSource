import type { TFunction } from 'i18next';
import { detailsJobLabel } from './jobs';
import type { DetailsPerson } from './DetailsPeopleRow';
import type { DetailsGroupedCrewMember } from './crew';

export { groupDetailsCrew } from './crew';
export type { DetailsCrewMember, DetailsGroupedCrewMember } from './crew';

/** Comédien du générique TMDB (`credits.cast`). */
export interface DetailsCastMember {
  id: number;
  name: string;
  character: string;
  profile_path: string | null;
}

/** URL d'une photo de profil à la largeur CSS voulue, ou `null`. */
export type DetailsProfileUrl = (path: string | null, cssWidth: number) => string | null;

/** Distribution et équipe au format des rangées de personnes. */
export function toDetailsPeople(
  cast: DetailsCastMember[],
  crew: DetailsGroupedCrewMember[],
  profileUrl: DetailsProfileUrl,
  t: TFunction,
): { castPeople: DetailsPerson[]; crewPeople: DetailsPerson[] } {
  return {
    castPeople: cast.map((actor, index) => ({
      id: `${actor.id}-${index}`,
      name: actor.name,
      role: actor.character || null,
      imageUrl: profileUrl(actor.profile_path, 200),
      to: `/person/${actor.id}`,
    })),
    crewPeople: crew.map((member) => ({
      id: member.id,
      name: member.name,
      role: member.jobs.map((job) => detailsJobLabel(job, t)).join(', '),
      imageUrl: profileUrl(member.profile_path, 48),
      to: `/person/${member.id}`,
    })),
  };
}
