import { toDateKey } from './calendarEntries';

/** Questionnaire de « Suggestions », le même sur le site et les télés. */
export interface SuggestionOption {
  value: string;
  labelKey: string;
  /** Genres de films TMDB. */
  genres?: number[];
  length?: 'short' | 'medium' | 'long' | 'series';
  /** Première et dernière année, comprises ; `null` : jusqu'à aujourd'hui. */
  years?: [number, number | null];
}
export interface SuggestionQuestion {
  id: string;
  textKey: string;
  multiSelect?: boolean;
  options: SuggestionOption[];
}
/** Réponse de chaque question ; plusieurs pour les genres. */
export type SuggestionAnswers = { [id: string]: SuggestionOption | SuggestionOption[] };
/** Une recherche TMDB `/discover`. */
export interface SuggestionSearch {
  type: 'movie' | 'tv';
  page: number;
  params: { [name: string]: string };
}

/** Les textes sont des clés de traduction du site. */
export const questions: SuggestionQuestion[] = [
  {
    id: 'mood',
    textKey: 'suggestionPage.q.mood',
    options: [
      { value: 'happy', labelKey: 'suggestionPage.q.moodHappy', genres: [35, 12, 16] },
      { value: 'sad', labelKey: 'suggestionPage.q.moodSad', genres: [18, 10749] },
      { value: 'relaxed', labelKey: 'suggestionPage.q.moodRelaxed', genres: [35, 10751, 99] },
      { value: 'excited', labelKey: 'suggestionPage.q.moodExcited', genres: [28, 12, 53] },
    ],
  },
  {
    id: 'company',
    textKey: 'suggestionPage.q.company',
    options: [
      { value: 'alone', labelKey: 'suggestionPage.q.companyAlone', genres: [53, 9648, 27, 878] },
      { value: 'partner', labelKey: 'suggestionPage.q.companyPartner', genres: [10749, 35, 18] },
      { value: 'friends', labelKey: 'suggestionPage.q.companyFriends', genres: [35, 28, 12, 27] },
      { value: 'family', labelKey: 'suggestionPage.q.companyFamily', genres: [10751, 16, 12, 14] },
    ],
  },
  {
    id: 'genres',
    textKey: 'suggestionPage.q.genres',
    multiSelect: true,
    options: [
      { value: 'action', labelKey: 'genres.id_28', genres: [28] },
      { value: 'adventure', labelKey: 'genres.id_12', genres: [12] },
      { value: 'animation', labelKey: 'genres.id_16', genres: [16] },
      { value: 'comedy', labelKey: 'genres.id_35', genres: [35] },
      { value: 'crime', labelKey: 'genres.id_80', genres: [80] },
      { value: 'documentary', labelKey: 'genres.id_99', genres: [99] },
      { value: 'drama', labelKey: 'genres.id_18', genres: [18] },
      { value: 'family', labelKey: 'genres.id_10751', genres: [10751] },
      { value: 'fantasy', labelKey: 'genres.id_14', genres: [14] },
      { value: 'history', labelKey: 'genres.id_36', genres: [36] },
      { value: 'horror', labelKey: 'genres.id_27', genres: [27] },
      { value: 'music', labelKey: 'genres.id_10402', genres: [10402] },
      { value: 'mystery', labelKey: 'genres.id_9648', genres: [9648] },
      { value: 'romance', labelKey: 'genres.id_10749', genres: [10749] },
      { value: 'scifi', labelKey: 'genres.id_878', genres: [878] },
      { value: 'thriller', labelKey: 'genres.id_53', genres: [53] },
      { value: 'war', labelKey: 'genres.id_10752', genres: [10752] },
      { value: 'western', labelKey: 'genres.id_37', genres: [37] },
    ],
  },
  {
    id: 'duration',
    textKey: 'suggestionPage.q.duration',
    options: [
      { value: 'any', labelKey: 'suggestionPage.q.durationAny' },
      { value: 'short', labelKey: 'suggestionPage.q.durationShort', length: 'short' },
      { value: 'medium', labelKey: 'suggestionPage.q.durationMedium', length: 'medium' },
      { value: 'long', labelKey: 'suggestionPage.q.durationLong', length: 'long' },
      { value: 'series', labelKey: 'suggestionPage.q.durationSeries', length: 'series' },
    ],
  },
  {
    id: 'era',
    textKey: 'suggestionPage.q.era',
    options: [
      { value: 'recent', labelKey: 'suggestionPage.q.eraRecent', years: [2020, null] },
      { value: 'modern', labelKey: 'suggestionPage.q.eraModern', years: [2010, 2019] },
      { value: '2000s', labelKey: 'suggestionPage.q.era2000s', years: [2000, 2009] },
      { value: '90s', labelKey: 'suggestionPage.q.era90s', years: [1990, 1999] },
      { value: '80s', labelKey: 'suggestionPage.q.era80s', years: [1980, 1989] },
      { value: 'classic', labelKey: 'suggestionPage.q.eraClassic', years: [1900, 1979] },
      { value: 'any', labelKey: 'suggestionPage.q.eraAny' },
    ],
  },
  {
    id: 'intention',
    textKey: 'suggestionPage.q.intention',
    options: [
      { value: 'learn', labelKey: 'suggestionPage.q.intentionLearn', genres: [99, 36, 878] },
      { value: 'escape', labelKey: 'suggestionPage.q.intentionEscape', genres: [14, 12, 878, 10752] },
      { value: 'laugh', labelKey: 'suggestionPage.q.intentionLaugh', genres: [35, 10402] },
      { value: 'netflix', labelKey: 'suggestionPage.q.intentionChill', genres: [10749, 18, 53] },
    ],
  },
];

/** TMDB classe autrement les genres des séries ; un genre absent d'ici n'y existe pas. */
const TV_GENRES: { [id: number]: number } = { 16: 16, 18: 18, 35: 35, 37: 37, 80: 80, 99: 99, 9648: 9648, 10751: 10751, 12: 10759, 28: 10759, 14: 10765, 878: 10765, 10752: 10768 };
const RUNTIMES: { [length: string]: { [name: string]: string } } = {
  short: { 'with_runtime.lte': '90' },
  medium: { 'with_runtime.gte': '90', 'with_runtime.lte': '120' },
  long: { 'with_runtime.gte': '120' },
};

/** Recherches à essayer dans l'ordre, jusqu'au premier titre qui convient : les trois genres les plus cités, puis le premier seul. */
export function suggestionSearches(answers: SuggestionAnswers, now = new Date()): SuggestionSearch[] {
  const given = Object.keys(answers).reduce<SuggestionOption[]>((all, id) => all.concat(answers[id]), []);
  const length = given.map((o) => o.length).filter(Boolean)[0] || '';
  const years = given.map((o) => o.years).filter(Boolean)[0];
  const type = length === 'series' ? 'tv' : 'movie';
  const count: { [id: number]: number } = {};
  given.forEach((o) => (o.genres || []).forEach((movie) => {
    const id = type === 'tv' ? TV_GENRES[movie] : movie;
    if (id) count[id] = (count[id] || 0) + 1;
  }));
  const genres = Object.keys(count).map(Number).sort((a, b) => count[b] - count[a] || a - b).slice(0, 3);

  const date = type === 'movie' ? 'primary_release_date' : 'first_air_date';
  const today = toDateKey(now);
  const last = years && years[1] ? `${years[1]}-12-31` : today;
  const params: { [name: string]: string } = { sort_by: 'popularity.desc', include_adult: 'false', [`${date}.lte`]: last < today ? last : today, ...RUNTIMES[length] };
  if (years) params[`${date}.gte`] = `${years[0]}-01-01`;
  const search = (ids: number[], votes: number, page: number): SuggestionSearch => ({
    type, page, params: { ...params, 'vote_count.gte': String(votes), ...(ids.length ? { with_genres: ids.join() } : {}) },
  });
  const all = [1, 2, 3].map((page) => search(genres, 50, page));
  return genres.length > 1 ? all.concat(search(genres.slice(0, 1), 100, 1)) : all;
}
