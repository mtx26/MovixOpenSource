import axios from 'axios';

/** Pourquoi un profil n'a pas été enregistré : refusé par le serveur, ou pas de réponse. Mêmes phrases que les applis. */
export function profileSaveErrorKey(error: unknown): string {
  const status = axios.isAxiosError(error) ? error.response?.status : undefined;
  return status === 400 || status === 404 ? 'profile.changeRefused' : 'profile.changeSilent';
}
