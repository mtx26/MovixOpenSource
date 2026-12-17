// Éléments communs aux générateurs de sources iOS (Classic/SideStore/Scarlet
// et AltStore PAL). Toute entrée hors format fait échouer la publication
// plutôt que servir une source invalide aux utilisateurs.

export function fail(message) {
  console.error(message);
  process.exit(1);
}

export function required(name) {
  const value = process.env[name];
  if (!value) {
    fail(`${name} is required`);
  }
  return value;
}

export function requiredHttps(name) {
  const value = required(name);
  if (!value.startsWith('https://')) {
    fail(`${name} must be an https URL: ${value}`);
  }
  return value;
}

// Date de version : celle du commit taggé quand le workflow la fournit
// (déterministe par tag), sinon la date du jour en UTC. Le push d'un tag
// annoté arrive sans head_commit, d'où le repli.
export function sourceDate() {
  const rawDate = process.env.IOS_SOURCE_DATE ?? '';
  return /^\d{4}-\d{2}-\d{2}/.test(rawDate)
    ? rawDate.slice(0, 10)
    : new Date().toISOString().slice(0, 10);
}

export const subtitle = 'Films et séries en streaming.';
export const tintColor = '#8b5cf6';

// Le domaine tourne sous blocage FAI : la liste vivante est celle de
// VITE_MIRRORS_CONFIG_URL (rentry.co/movix), que l'app et le service worker
// relisent au démarrage. On aligne ce lien à chaque rotation — il n'est lu que
// par l'interface des stores, jamais par l'installation elle-même, donc un
// domaine périmé ici n'empêche personne d'installer l'app.
export const website = 'https://movix.online';

export const appDescription =
  "Application iOS officielle de Movix : navigation intégrée, lecture " +
  "vidéo native, image dans l'image, Chromecast et DNS sécurisé.";
