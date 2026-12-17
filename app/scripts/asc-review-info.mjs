// Informations d'examen App Review d'une version iOS dans App Store Connect :
// compte de démo et notes, utilisés par la notarisation AltStore PAL comme par
// l'App Store. Lancé par .github/workflows/ios-app-review-info.yml.
//
// MODE=inspect lit seulement ; apply écrit le compte de démo et les notes ;
// resubmit fait apply puis renvoie la dernière soumission refusée.
//
// Les journaux d'Actions du dépôt sont publics : rien ici n'affiche le mot de
// passe de démo ni les coordonnées de contact, seulement leur présence.
import crypto from 'node:crypto';

const DEMO_ACCOUNT_NAME = 'secret-phrase';
const NOTES = `The app works without an account; signing in only adds sync, watch history, lists and profiles.

To sign in: tap "Login" at the top right, choose "Secret phrase", paste the 12 words given in the Password field (separated by spaces), complete the "Verify you are human" check and log in. There is no username: accounts are identified only by this phrase.

The demo account is a standard account with sample watch history and a list. A few extra features (Live TV, downloads, Watch Party, some player settings) are reserved for supporter (VIP) accounts. They are optional and not needed to use the app's main features: browsing, search, details pages and playback.`;

const API = 'https://api.appstoreconnect.apple.com';
const MODES = ['inspect', 'apply', 'resubmit'];

function requireEnv(name) {
  const value = process.env[name]?.trim();
  if (!value) throw new Error(`${name} manquant`);
  return value;
}

const mode = process.env.MODE || 'inspect';
if (!MODES.includes(mode)) throw new Error(`MODE inconnu : ${mode}`);
const appId = requireEnv('ASC_APP_ID');
const wantedVersion = process.env.VERSION?.trim() || '';
const keyId = requireEnv('ASC_API_KEY_ID');
const issuerId = requireEnv('ASC_API_ISSUER_ID');
// Une clé collée sur une seule ligne garde ses retours à la ligne échappés.
const privateKey = requireEnv('ASC_API_KEY_P8').replace(/\\n/g, '\n');
const demoPassword = mode === 'inspect' ? '' : requireEnv('ASC_DEMO_ACCOUNT_PASSWORD');

// Jeton ES256 d'App Store Connect, valable 10 minutes (20 au plus).
function makeToken() {
  const encode = (value) => Buffer.from(JSON.stringify(value)).toString('base64url');
  const now = Math.floor(Date.now() / 1000);
  const unsigned = `${encode({ alg: 'ES256', kid: keyId, typ: 'JWT' })}.${encode({
    iss: issuerId,
    iat: now,
    exp: now + 600,
    aud: 'appstoreconnect-v1',
  })}`;
  const signature = crypto.sign('sha256', Buffer.from(unsigned), { key: privateKey, dsaEncoding: 'ieee-p1363' });
  return `${unsigned}.${signature.toString('base64url')}`;
}

const token = makeToken();

async function api(method, path, body) {
  const response = await fetch(`${API}${path}`, {
    method,
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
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
}

const filled = (value) => (value ? 'renseigné' : 'vide');

function describeReviewDetail(detail) {
  const a = detail?.attributes;
  if (!a) return '  aucune information d’examen';
  const contact = a.contactFirstName && a.contactLastName && a.contactEmail && a.contactPhone;
  return [
    `  connexion requise : ${a.demoAccountRequired ? 'oui' : 'non'}`,
    `  identifiant de démo : ${a.demoAccountName === DEMO_ACCOUNT_NAME ? DEMO_ACCOUNT_NAME : filled(a.demoAccountName)}`,
    `  mot de passe de démo : ${filled(a.demoAccountPassword)}`,
    `  notes : ${a.notes?.startsWith(NOTES) ? 'à jour' : filled(a.notes)}`,
    `  contact : ${contact ? 'complet' : 'incomplet'}`,
  ].join('\n');
}

async function readReviewDetail(versionId) {
  try {
    return (await api('GET', `/v1/appStoreVersions/${versionId}/appStoreReviewDetail`)).data;
  } catch (error) {
    if (error.status === 404) return null;
    throw error;
  }
}

// --- Version visée ---
const versions = (await api('GET', `/v1/apps/${appId}/appStoreVersions?filter[platform]=IOS&limit=20`)).data;
console.log('Versions iOS :');
for (const v of versions) {
  const a = v.attributes;
  // reviewType distingue l'examen App Store de la notarisation (distribution alternative UE).
  console.log(`  ${a.versionString} : ${a.appVersionState || a.appStoreState}, App Store ${a.appStoreState}, examen ${a.reviewType || '—'}, sortie ${a.releaseType || '—'} (créée ${a.createdDate})`);
}
const target = wantedVersion
  ? versions.find((v) => v.attributes.versionString === wantedVersion)
  : [...versions].sort((x, y) => String(y.attributes.createdDate).localeCompare(String(x.attributes.createdDate)))[0];
if (!target) throw new Error(wantedVersion ? `Version ${wantedVersion} introuvable` : 'Aucune version iOS');
console.log(`\nVersion visée : ${target.attributes.versionString}`);

// --- Paquet de distribution alternative (ADP), créé après la notarisation ---
// L'URL de téléchargement signée n'est jamais affichée : les journaux sont publics.
try {
  const adp = (await api('GET', `/v1/appStoreVersions/${target.id}/alternativeDistributionPackage`)).data;
  console.log(`Paquet ADP : ${adp.id}`);
  const adpVersions = (await api('GET', `/v1/alternativeDistributionPackages/${adp.id}/versions`)).data;
  for (const v of adpVersions) {
    console.log(`  version ADP ${v.id} : ${v.attributes.version || '—'}, ${v.attributes.state || '—'}`);
  }
} catch (error) {
  console.log(error.status === 404 ? 'Paquet ADP : aucun pour cette version' : `Paquet ADP : lecture impossible (${error.message})`);
}

// --- Informations d'examen ---
let detail = await readReviewDetail(target.id);
console.log(`Informations d'examen actuelles :\n${describeReviewDetail(detail)}`);

if (mode !== 'inspect') {
  // Les notes déjà saisies à la main sont gardées sous les instructions de connexion.
  const previousNotes = detail?.attributes?.notes?.trim() || '';
  let notes = NOTES;
  if (previousNotes.includes(NOTES)) notes = previousNotes;
  else if (previousNotes) notes = `${NOTES}\n\n${previousNotes}`;
  const attributes = {
    demoAccountRequired: true,
    demoAccountName: DEMO_ACCOUNT_NAME,
    demoAccountPassword: demoPassword,
    notes,
  };
  const written = detail
    ? await api('PATCH', `/v1/appStoreReviewDetails/${detail.id}`, {
      data: { type: 'appStoreReviewDetails', id: detail.id, attributes },
    })
    : await api('POST', '/v1/appStoreReviewDetails', {
      data: {
        type: 'appStoreReviewDetails',
        attributes,
        relationships: { appStoreVersion: { data: { type: 'appStoreVersions', id: target.id } } },
      },
    });
  detail = written.data;
  const a = detail?.attributes || {};
  // Apple peut ne pas renvoyer le mot de passe : on ne le compare que s'il est lu.
  const ok = a.demoAccountRequired === true
    && a.demoAccountName === DEMO_ACCOUNT_NAME
    && (a.demoAccountPassword === undefined || a.demoAccountPassword === demoPassword)
    && a.notes === notes;
  console.log(`\nInformations d'examen après écriture :\n${describeReviewDetail(detail)}`);
  if (!ok) throw new Error('App Store Connect ne renvoie pas les valeurs écrites');
}

// --- Soumissions ---
const submissions = (await api('GET', `/v1/reviewSubmissions?filter[app]=${appId}&filter[platform]=IOS&limit=10`)).data;
console.log('\nSoumissions récentes :');
for (const s of submissions) {
  console.log(`  ${s.id} : ${s.attributes.state} (envoyée ${s.attributes.submittedDate || '—'})`);
}

if (mode === 'resubmit') {
  const rejected = submissions.find((s) => s.attributes.state === 'UNRESOLVED_ISSUES');
  if (!rejected) throw new Error('Aucune soumission en UNRESOLVED_ISSUES à renvoyer');
  const updated = await api('PATCH', `/v1/reviewSubmissions/${rejected.id}`, {
    data: { type: 'reviewSubmissions', id: rejected.id, attributes: { submitted: true } },
  });
  console.log(`\nSoumission ${rejected.id} renvoyée : ${updated.data.attributes.state}`);
}
