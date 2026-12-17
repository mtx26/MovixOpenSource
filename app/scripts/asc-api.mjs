// Client de l'API App Store Connect et informations d'examen App Review,
// partagés par asc-review-info.mjs et asc-pal-auto.mjs.
//
// Les journaux d'Actions du dépôt sont publics : rien ici n'affiche le mot de
// passe de démo ni les coordonnées de contact.
import crypto from 'node:crypto';

const API = 'https://api.appstoreconnect.apple.com';

const DEMO_ACCOUNT_NAME = 'secret-phrase';
const NOTES = `The app works without an account; signing in only adds sync, watch history, lists and profiles.

To sign in: tap "Login" at the top right, choose "Secret phrase", paste the 12 words given in the Password field (separated by spaces), complete the "Verify you are human" check and log in. There is no username: accounts are identified only by this phrase.

The demo account is a standard account with sample watch history and a list. A few extra features (Live TV, downloads, Watch Party, some player settings) are reserved for supporter (VIP) accounts. They are optional and not needed to use the app's main features: browsing, search, details pages and playback.`;

const CONTACT_FIELDS = ['contactFirstName', 'contactLastName', 'contactPhone', 'contactEmail'];

export function requireEnv(name) {
  const value = process.env[name]?.trim();
  if (!value) throw new Error(`${name} manquant`);
  return value;
}

// Client lu dans ASC_API_KEY_ID, ASC_API_ISSUER_ID et ASC_API_KEY_P8. Chaque
// requête signe un jeton ES256 de 10 minutes : un script qui attend le
// traitement d'un build reste authentifié.
export function ascClientFromEnv() {
  const keyId = requireEnv('ASC_API_KEY_ID');
  const issuerId = requireEnv('ASC_API_ISSUER_ID');
  // Une clé collée sur une seule ligne garde ses retours à la ligne échappés.
  const privateKey = requireEnv('ASC_API_KEY_P8').replace(/\\n/g, '\n');

  function makeToken() {
    const now = Math.floor(Date.now() / 1000);
    const encode = (value) => Buffer.from(JSON.stringify(value)).toString('base64url');
    const unsigned = `${encode({ alg: 'ES256', kid: keyId, typ: 'JWT' })}.${encode({
      iss: issuerId,
      iat: now,
      exp: now + 600,
      aud: 'appstoreconnect-v1',
    })}`;
    const signature = crypto.sign('sha256', Buffer.from(unsigned), { key: privateKey, dsaEncoding: 'ieee-p1363' });
    return `${unsigned}.${signature.toString('base64url')}`;
  }

  return async function api(method, path, body) {
    const response = await fetch(`${API}${path}`, {
      method,
      headers: { Authorization: `Bearer ${makeToken()}`, 'Content-Type': 'application/json' },
      body: body ? JSON.stringify(body) : undefined,
    });
    const text = await response.text();
    const json = text ? JSON.parse(text) : null;
    if (!response.ok) {
      // Apple range la vraie cause d'un refus (409) dans meta.associatedErrors.
      const describe = (e) => `${e.code}: ${e.detail || e.title}`;
      const details = (json?.errors || []).map((e) => {
        const associated = Object.entries(e.meta?.associatedErrors || {})
          .map(([where, list]) => `\n    ${where} → ${list.map(describe).join(' ; ')}`)
          .join('');
        return describe(e) + associated;
      }).join(' ; ');
      throw Object.assign(new Error(`${method} ${path} → HTTP ${response.status} ${details}`), { status: response.status });
    }
    return json;
  };
}

// Ressource liée absente (404) : null plutôt qu'une erreur.
export async function getOrNull(api, path) {
  try {
    return (await api('GET', path)).data;
  } catch (error) {
    if (error.status === 404) return null;
    throw error;
  }
}

export function readReviewDetail(api, versionId) {
  return getOrNull(api, `/v1/appStoreVersions/${versionId}/appStoreReviewDetail`);
}

// Écrit le compte de démo et les notes d'examen d'une version. Les notes déjà
// saisies sont gardées sous les instructions de connexion ; `base` (examen
// d'une version précédente) complète notes et contact d'une version neuve.
export async function writeReviewDetail(api, versionId, demoPassword, base = {}) {
  const detail = await readReviewDetail(api, versionId);
  const current = detail?.attributes || {};
  const previousNotes = (current.notes || base.notes || '').trim();
  let notes = NOTES;
  if (previousNotes.includes(NOTES)) notes = previousNotes;
  else if (previousNotes) notes = `${NOTES}\n\n${previousNotes}`;
  const attributes = {
    demoAccountRequired: true,
    demoAccountName: DEMO_ACCOUNT_NAME,
    demoAccountPassword: demoPassword,
    notes,
  };
  for (const field of CONTACT_FIELDS) {
    if (!current[field] && base[field]) attributes[field] = base[field];
  }
  const written = detail
    ? await api('PATCH', `/v1/appStoreReviewDetails/${detail.id}`, {
      data: { type: 'appStoreReviewDetails', id: detail.id, attributes },
    })
    : await api('POST', '/v1/appStoreReviewDetails', {
      data: {
        type: 'appStoreReviewDetails',
        attributes,
        relationships: { appStoreVersion: { data: { type: 'appStoreVersions', id: versionId } } },
      },
    });
  const a = written.data?.attributes || {};
  // Apple peut ne pas renvoyer le mot de passe : on ne le compare que s'il est lu.
  const ok = a.demoAccountRequired === true
    && a.demoAccountName === DEMO_ACCOUNT_NAME
    && (a.demoAccountPassword === undefined || a.demoAccountPassword === demoPassword)
    && a.notes === notes;
  if (!ok) throw new Error('App Store Connect ne renvoie pas les informations d’examen écrites');
  return { before: detail, after: written.data };
}

export function describeReviewDetail(detail) {
  const a = detail?.attributes;
  if (!a) return '  aucune information d’examen';
  const filled = (value) => (value ? 'renseigné' : 'vide');
  const contact = CONTACT_FIELDS.every((field) => a[field]);
  return [
    `  connexion requise : ${a.demoAccountRequired ? 'oui' : 'non'}`,
    `  identifiant de démo : ${a.demoAccountName === DEMO_ACCOUNT_NAME ? DEMO_ACCOUNT_NAME : filled(a.demoAccountName)}`,
    `  mot de passe de démo : ${filled(a.demoAccountPassword)}`,
    `  notes : ${a.notes?.startsWith(NOTES) ? 'à jour' : filled(a.notes)}`,
    `  contact : ${contact ? 'complet' : 'incomplet'}`,
  ].join('\n');
}
