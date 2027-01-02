import { MediaType } from '../../shared/types';
import { limit } from './age';
import { api } from './service';
import { avatarOf } from './sharedLists';
import { get } from './store';

/** Commentaire d'un membre, ou réponse (`commentsRoutes.js`) ; écrire demande la vérification du site, absente ici. */
export interface Comment {
  id: number;
  author: string;
  avatar: string | null;
  vip: boolean;
  admin: boolean;
  spoiler: boolean;
  text: string;
  likes: number;
  replies: number;
  at: number;
}
/** Le plus que le serveur donne par page. */
const MAX = 50;

/** Ni pour un profil limité en âge, ni quand ils sont masqués dans les réglages du site. */
export const commentsOn = () => !limit() && get('settings_hide_comments_section') !== 'true';

const text = (v: unknown) => (typeof v === 'string' ? v.trim() : '');
export const toComments = (all: any): Comment[] =>
  (Array.isArray(all) ? all : [])
    .filter((c) => c && Number(c.id) && text(c.content))
    .map((c) => ({
      id: Number(c.id), author: text(c.username), avatar: avatarOf(c.avatar), vip: Number(c.is_vip) === 1, admin: Number(c.is_admin) === 1, spoiler: Number(c.is_spoiler) === 1,
      text: text(c.content), likes: Number(c.reactions) || 0, replies: Number(c.repliesCount) || 0, at: Number(c.created_at) || 0,
    }));

// shortcut: les 50 premiers, les plus aimés d'abord ; lire la page suivante si des titres en ont souvent plus.
export const comments = async (type: MediaType, id: number) => {
  const r = await api(`api/comments/${type}/${id}?limit=${MAX}`);
  return { all: toComments(r.comments), total: Number(r.total) || 0 };
};
export const replies = async (id: number) => toComments((await api(`api/comments/${id}/replies?limit=${MAX}`)).replies);
