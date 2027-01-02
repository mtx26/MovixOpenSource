// Informations d'examen App Review d'une version iOS dans App Store Connect :
// compte de démo et notes, utilisés par la notarisation AltStore PAL comme par
// l'App Store. Lancé par .github/workflows/ios-app-review-info.yml.
//
// MODE=inspect lit seulement ; apply écrit le compte de démo et les notes ;
// resubmit fait apply puis renvoie la dernière soumission refusée.
//
// Les journaux d'Actions du dépôt sont publics : rien ici n'affiche le mot de
// passe de démo ni les coordonnées de contact, seulement leur présence.
import {
  ascClientFromEnv,
  describeReviewDetail,
  readReviewDetail,
  requireEnv,
  writeReviewDetail,
} from './asc-api.mjs';

const MODES = ['inspect', 'apply', 'resubmit'];

const mode = process.env.MODE || 'inspect';
if (!MODES.includes(mode)) throw new Error(`MODE inconnu : ${mode}`);
const appId = requireEnv('ASC_APP_ID');
const wantedVersion = process.env.VERSION?.trim() || '';
const api = ascClientFromEnv();
const demoPassword = mode === 'inspect' ? '' : requireEnv('ASC_DEMO_ACCOUNT_PASSWORD');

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
if (mode === 'inspect') {
  console.log(`Informations d'examen actuelles :\n${describeReviewDetail(await readReviewDetail(api, target.id))}`);
} else {
  const { before, after } = await writeReviewDetail(api, target.id, demoPassword);
  console.log(`Informations d'examen avant :\n${describeReviewDetail(before)}`);
  console.log(`\nInformations d'examen après écriture :\n${describeReviewDetail(after)}`);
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
