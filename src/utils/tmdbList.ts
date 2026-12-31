import axios, { AxiosRequestConfig } from 'axios';
import { filterContentByAge } from './contentAgeFilter';
import { kidQueries, mixLists } from './kidCatalog';

const TMDB = 'https://api.themoviedb.org/3';

/** Suffixe des caches de listes : celles d'un profil limité ne servent pas aux autres. */
export const ageCacheSuffix = (ageLimit: number): string => (ageLimit > 0 ? `_age${ageLimit}` : '');

/**
 * Liste TMDB (`axios.get`), remplacée sous une limite d'âge par des listes
 * triées par classification, pour que les rangées restent pleines.
 */
export async function getTmdbList(url: string, config: AxiosRequestConfig, ageLimit: number) {
  const path = url.slice(TMDB.length);
  const queries = kidQueries({ path, params: config.params }, ageLimit);
  if (queries.length === 1 && queries[0].path === path) return axios.get(url, config);

  const responses = await Promise.all(queries.map((q) => axios.get(TMDB + q.path, { ...config, params: q.params })));
  const lists = responses.map((response, n) => {
    const type = { '/discover/movie': 'movie', '/discover/tv': 'tv' }[queries[n].path];
    // TMDB ne dit pas le type des titres d'une liste « discover ».
    return response.data.results.map((item: { id: number; media_type?: string }) => (type ? { ...item, media_type: type } : item));
  });
  // Les tendances ne sont pas triées par âge : les pages n'en gardent que les premières, il faut donc trier avant.
  if (queries[0].path === path && path.startsWith('/trending/')) {
    const type = path.split('/')[2];
    lists[0] = await filterContentByAge(lists[0].map((item: { id: number; media_type?: string }) => ({ media_type: type, ...item })), ageLimit);
  }
  const pages = Math.max(...responses.map((response) => response.data.total_pages || 0));
  return { data: { results: mixLists(lists), total_pages: pages } };
}

/** Affiches candidates d'une tuile de genre : elles s'affichent sans autre filtre, leur âge est donc vérifié ici. */
export async function getGenrePosterCandidates(type: 'movie' | 'tv', params: AxiosRequestConfig['params'], ageLimit: number) {
  const { data } = await getTmdbList(`${TMDB}/discover/${type}`, { params }, ageLimit);
  const results = Array.isArray(data?.results) ? data.results : [];
  if (ageLimit <= 0) return results;
  return filterContentByAge(results.slice(0, 10).map((item: { id: number }) => ({ ...item, media_type: type })), ageLimit);
}
