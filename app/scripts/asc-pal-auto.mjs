// Mise à jour automatique de Movix sur AltStore PAL, lancée chaque heure par
// .github/workflows/ios-altstore-pal-auto.yml. Le script compare la dernière
// version iOS publiée par le créateur à celle de la source PAL, lit où en est
// cette version chez Apple et AltStore, puis fait l'étape suivante :
//   - aucun build chez Apple    → action « upload », compilée par le workflow ;
//   - build traité par Apple    → crée la version en notarisation, remplit
//                                 l'examen et la soumet ;
//   - version notarisée         → fait traiter l'ADP par AltStore, puis action
//                                 « publish » (workflow ios-altstore-pal) ;
//   - question ou refus d'Apple → issue sur le dépôt : seul un humain peut
//                                 répondre dans App Store Connect.
// Les autres états attendent le passage suivant. MODE=after-upload reprend
// juste après l'envoi (version et build en TARGET_VERSION et TARGET_BUILD) :
// il attend que le build soit traité puis le soumet.
//
// DRY_RUN=true lit tout et s'arrête avant la première écriture.
import { execFile } from 'node:child_process';
import { appendFile, readFile } from 'node:fs/promises';
import { setTimeout as sleep } from 'node:timers/promises';
import { pathToFileURL } from 'node:url';
import { promisify } from 'node:util';
import { ascClientFromEnv, getOrNull, readReviewDetail, requireEnv, writeReviewDetail } from './asc-api.mjs';

const UPSTREAM = 'movixstream/MovixOpenSource';
const DONE = new Set(['READY_FOR_DISTRIBUTION', 'REPLACED_WITH_NEW_VERSION']);
const TO_SUBMIT = new Set(['PREPARE_FOR_SUBMISSION', 'DEVELOPER_REJECTED', 'READY_FOR_REVIEW']);
// En cours chez Apple : rien à faire. Tout autre état (REJECTED,
// METADATA_REJECTED, INVALID_BINARY…) attend une réponse humaine.
const IN_REVIEW = new Set([
  'WAITING_FOR_REVIEW',
  'IN_REVIEW',
  'ACCEPTED',
  'PENDING_APPLE_RELEASE',
  'PENDING_DEVELOPER_RELEASE',
  'PROCESSING_FOR_DISTRIBUTION',
  'WAITING_FOR_EXPORT_COMPLIANCE',
]);
const WHATS_NEW = {
  fr: 'Nouvelle version de l’équipe Movix : corrections et améliorations.',
  en: 'New version from the Movix team: fixes and improvements.',
};
const APPLE_ISSUE_PREFIX = 'iOS PAL : Apple attend une réponse pour la version';

export class DryRunStop extends Error {}

// Client App Store Connect qui s'arrête à la première écriture.
export function readOnly(api) {
  return (method, path, body) => {
    if (method !== 'GET') throw new DryRunStop(`${method} ${path}`);
    return api(method, path, body);
  };
}

export function compareVersions(a, b) {
  const pa = a.split('.').map(Number);
  const pb = b.split('.').map(Number);
  for (let i = 0; i < 3; i += 1) if (pa[i] !== pb[i]) return pa[i] - pb[i];
  return 0;
}

// Plus haute version parmi des noms de tags, un par ligne.
export function latestTag(tagNames) {
  return tagNames
    .split('\n')
    .map((line) => line.trim().match(/^ios-v(\d+\.\d+\.\d+)$/)?.[1])
    .filter(Boolean)
    .sort(compareVersions)
    .at(-1);
}

const stateOf = (version) => version.attributes.appVersionState;
const nameOf = (version) => version.attributes.versionString;
const failed = (status) => /fail|error/i.test(status?.status || '');

// Décide et fait l'étape suivante pour la version `target` ({ version, build }).
// Renvoie { action, reason, adpId?, appleIssue? } ; action vaut upload,
// publish ou wait.
export async function nextStep({
  api,
  appId,
  target,
  demoPassword,
  altstore,
  afterUpload = false,
  wait = sleep,
  log = console.log,
  buildWaitMs = 45 * 60_000,
  altstoreWaitMs = 10 * 60_000,
}) {
  const waiting = (reason) => ({ action: 'wait', reason });

  function blocked(version) {
    const reason = `version ${nameOf(version)} : ${stateOf(version)}`;
    if (IN_REVIEW.has(stateOf(version))) return waiting(reason);
    return { ...waiting(reason), appleIssue: { version: nameOf(version), state: stateOf(version) } };
  }

  async function findBuild() {
    const query = `filter[app]=${appId}&filter[version]=${target.build}`
      + `&filter[preReleaseVersion.version]=${target.version}&limit=1`;
    const deadline = Date.now() + (afterUpload ? buildWaitMs : 0);
    for (;;) {
      const build = (await api('GET', `/v1/builds?${query}`)).data[0] ?? null;
      if ((build && build.attributes.processingState !== 'PROCESSING') || Date.now() >= deadline) return build;
      log(build ? 'Build en cours de traitement chez Apple…' : 'Build pas encore visible chez Apple…');
      await wait(60_000);
    }
  }

  async function publish(version) {
    const adp = await getOrNull(api, `/v1/appStoreVersions/${version.id}/alternativeDistributionPackage`);
    if (!adp) return waiting('ADP pas encore créé par Apple');
    const adpVersions = (await api('GET', `/v1/alternativeDistributionPackages/${adp.id}/versions`)).data;
    if (!adpVersions.some((v) => v.attributes.state === 'COMPLETED')) return waiting('ADP en préparation chez Apple');

    let status = await altstore.status(adp.id);
    if (!status || status.downloadExpired || failed(status)) {
      await altstore.request(adp.id);
      log(`Traitement de l'ADP ${adp.id} demandé à AltStore`);
      const deadline = Date.now() + altstoreWaitMs;
      do {
        await wait(30_000);
        status = await altstore.status(adp.id);
      } while (status?.status !== 'success' && !failed(status) && Date.now() < deadline);
    }
    if (status?.status === 'success' && status.downloadURL && !status.downloadExpired) {
      return { action: 'publish', reason: `ADP ${adp.id} prêt chez AltStore`, adpId: adp.id };
    }
    if (failed(status)) throw new Error(`AltStore n'a pas pu traiter l'ADP ${adp.id} : ${status.status}`);
    return waiting(`AltStore traite l'ADP ${adp.id} (${status?.status || 'statut inconnu'})`);
  }

  // Build, examen, notes de version, puis soumission.
  async function submit(version, build, previous) {
    await api('PATCH', `/v1/appStoreVersions/${version.id}/relationships/build`, {
      data: { type: 'builds', id: build.id },
    });
    const base = previous ? (await readReviewDetail(api, previous.id))?.attributes : undefined;
    await writeReviewDetail(api, version.id, demoPassword, base);

    // Les notes de version ne sont peut-être pas exigées en notarisation :
    // leur échec est signalé sans bloquer la soumission.
    try {
      const localizations = (await api('GET', `/v1/appStoreVersions/${version.id}/appStoreVersionLocalizations`)).data;
      for (const localization of localizations) {
        if (localization.attributes.whatsNew) continue;
        const whatsNew = localization.attributes.locale?.startsWith('fr') ? WHATS_NEW.fr : WHATS_NEW.en;
        await api('PATCH', `/v1/appStoreVersionLocalizations/${localization.id}`, {
          data: { type: 'appStoreVersionLocalizations', id: localization.id, attributes: { whatsNew } },
        });
      }
    } catch (error) {
      if (error instanceof DryRunStop) throw error;
      log(`Notes de version non renseignées : ${error.message}`);
    }

    const submissions = (await api('GET', `/v1/reviewSubmissions?filter[app]=${appId}&filter[platform]=IOS&limit=10`)).data;
    const submission = submissions.find((s) => s.attributes.state === 'READY_FOR_REVIEW')
      ?? (await api('POST', '/v1/reviewSubmissions', {
        data: {
          type: 'reviewSubmissions',
          attributes: { platform: 'IOS' },
          relationships: { app: { data: { type: 'apps', id: appId } } },
        },
      })).data;
    // Une version déjà ajoutée à la soumission passe en READY_FOR_REVIEW.
    if (stateOf(version) !== 'READY_FOR_REVIEW') {
      await api('POST', '/v1/reviewSubmissionItems', {
        data: {
          type: 'reviewSubmissionItems',
          relationships: {
            reviewSubmission: { data: { type: 'reviewSubmissions', id: submission.id } },
            appStoreVersion: { data: { type: 'appStoreVersions', id: version.id } },
          },
        },
      });
    }
    await api('PATCH', `/v1/reviewSubmissions/${submission.id}`, {
      data: { type: 'reviewSubmissions', id: submission.id, attributes: { submitted: true } },
    });
    return waiting(`version ${target.version} (${target.build}) soumise en notarisation`);
  }

  const versions = (await api('GET', `/v1/apps/${appId}/appStoreVersions?filter[platform]=IOS&limit=20`)).data
    .sort((x, y) => String(y.attributes.createdDate).localeCompare(String(x.attributes.createdDate)));
  const previous = versions.find((v) => DONE.has(stateOf(v)));
  let version = versions.find((v) => nameOf(v) === target.version);

  if (version && stateOf(version) === 'READY_FOR_DISTRIBUTION') return publish(version);
  if (version && !TO_SUBMIT.has(stateOf(version))) return blocked(version);
  // Une seule version peut être en cours chez Apple : une version plus
  // ancienne encore en examen passe d'abord ; modifiable, elle est reprise
  // pour la nouvelle.
  const pending = version ? null : versions.find((v) => !DONE.has(stateOf(v)));
  if (pending && !TO_SUBMIT.has(stateOf(pending))) return blocked(pending);

  const build = await findBuild();
  if (!build) {
    if (afterUpload) throw new Error(`Build ${target.version} (${target.build}) introuvable chez Apple après l'envoi`);
    return { action: 'upload', reason: `aucun build ${target.version} (${target.build}) chez Apple` };
  }
  const processing = build.attributes.processingState;
  if (processing === 'PROCESSING') return waiting(`build ${target.build} en traitement chez Apple`);
  if (processing !== 'VALID') throw new Error(`Build ${target.version} (${target.build}) refusé par Apple : ${processing}`);

  const attributes = { versionString: target.version, reviewType: 'NOTARIZATION', releaseType: 'AFTER_APPROVAL' };
  if (pending) {
    log(`Version ${nameOf(pending)} (${stateOf(pending)}) reprise pour ${target.version}`);
    await api('PATCH', `/v1/appStoreVersions/${pending.id}`, {
      data: { type: 'appStoreVersions', id: pending.id, attributes },
    });
    version = pending;
  } else if (!version) {
    if (previous?.attributes.copyright) attributes.copyright = previous.attributes.copyright;
    version = (await api('POST', '/v1/appStoreVersions', {
      data: {
        type: 'appStoreVersions',
        attributes: { platform: 'IOS', ...attributes },
        relationships: { app: { data: { type: 'apps', id: appId } } },
      },
    })).data;
    log(`Version ${target.version} créée en notarisation`);
  }
  return submit(version, build, previous);
}

const execFileAsync = promisify(execFile);
async function gh(...args) {
  return (await execFileAsync('gh', args, { maxBuffer: 16 * 1024 * 1024 })).stdout;
}

const altstoreClient = {
  async status(adpId) {
    const response = await fetch(`https://api.altstore.io/adps/${adpId}`);
    if (response.status === 404) return null;
    if (!response.ok) throw new Error(`AltStore GET /adps/${adpId} → HTTP ${response.status}`);
    return response.json();
  },
  async request(adpId) {
    const response = await fetch('https://api.altstore.io/adps', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ adpID: adpId }),
    });
    if (!response.ok) throw new Error(`AltStore POST /adps → HTTP ${response.status} ${await response.text()}`);
  },
};

// Même règle que la page OTA (.github/ios-ota/publish.py) : la plus haute
// release ios-vX.Y.Z du créateur, hors brouillons et préversions.
async function upstreamTarget() {
  const tags = await gh('api', '--paginate', `repos/${UPSTREAM}/releases?per_page=100`,
    '--jq', '.[] | select((.draft or .prerelease) | not) | .tag_name');
  const version = latestTag(tags);
  if (!version) throw new Error(`Aucune release ios-v* publiée dans ${UPSTREAM}`);
  const tag = `ios-v${version}`;
  const response = await fetch(`https://raw.githubusercontent.com/${UPSTREAM}/${tag}/app/app.json`);
  if (!response.ok) throw new Error(`app/app.json du tag ${tag} illisible : HTTP ${response.status}`);
  const app = await response.json();
  const build = String(app.buildNumber);
  if (app.version !== version || !/^\d+$/.test(build)) {
    throw new Error(`app.json du tag ${tag} : version ${app.version}, build ${app.buildNumber}`);
  }
  return { version, build, tag };
}

// Issues ouvertes par le workflow lui-même : n'importe qui peut en ouvrir.
async function openWorkflowIssues(repo) {
  const lines = await gh('api', '--paginate', `repos/${repo}/issues?state=open&per_page=100`,
    '--jq', '.[] | select(.pull_request == null and .user.login == "github-actions[bot]") | "\\(.number)\\t\\(.title)"');
  return lines.split('\n').filter(Boolean).map((line) => {
    const [number, ...title] = line.split('\t');
    return { number, title: title.join('\t') };
  });
}

// Une issue par version bloquée chez Apple, fermée dès que l'examen reprend.
async function syncAppleIssue(issues, appleIssue, { repo, appId, ghWrite }) {
  const title = appleIssue && `${APPLE_ISSUE_PREFIX} ${appleIssue.version}`;
  for (const issue of issues) {
    if (!issue.title.startsWith(APPLE_ISSUE_PREFIX) || issue.title === title) continue;
    await ghWrite('issue', 'close', issue.number, '--repo', repo, '--comment', 'Apple a repris l’examen : rien à faire ici.');
  }
  if (!title || issues.some((issue) => issue.title === title)) return;
  const body = [
    `La version ${appleIssue.version} est dans l'état \`${appleIssue.state}\` chez Apple : l'examinateur pose une question ou refuse la notarisation.`,
    '',
    `1. Ouvrir [App Store Connect](https://appstoreconnect.apple.com/apps/${appId}/distribution), puis le message d'App Review de la version.`,
    '2. Répondre, et si Apple le propose, cliquer sur « Update Review » (ou « Resubmit to App Review »).',
    '',
    'La mise à jour automatique reprend seule dès qu’Apple relance l’examen, et ferme cette issue.',
  ].join('\n');
  await ghWrite('issue', 'create', '--repo', repo, '--title', title, '--body', body);
}

async function main() {
  const dryRun = process.env.DRY_RUN === 'true';
  const afterUpload = process.env.MODE === 'after-upload';
  const repo = requireEnv('GITHUB_REPOSITORY');
  const appId = requireEnv('ASC_APP_ID');
  // Toutes les écritures passent par ces trois clients : un essai n'écrit rien.
  const api = dryRun ? readOnly(ascClientFromEnv()) : ascClientFromEnv();
  const altstore = dryRun
    ? { ...altstoreClient, request: (id) => { throw new DryRunStop(`demande de traitement de l'ADP ${id} à AltStore`); } }
    : altstoreClient;
  const ghWrite = dryRun ? async (...args) => console.log(`Essai : gh ${args.join(' ')}`) : gh;

  let issues = [];
  if (!afterUpload) {
    const pauseTitle = requireEnv('PAUSE_ISSUE_TITLE');
    issues = await openWorkflowIssues(repo);
    if (issues.some((issue) => issue.title === pauseTitle)) {
      console.log(`En pause tant que l'issue « ${pauseTitle} » est ouverte.`);
      return;
    }
  }

  const target = afterUpload
    ? { version: requireEnv('TARGET_VERSION'), build: requireEnv('TARGET_BUILD') }
    : await upstreamTarget();
  const source = JSON.parse(await readFile(requireEnv('PAL_SOURCE_PATH'), 'utf8'));
  const latest = source.apps?.[0]?.versions?.[0];
  const published = { version: latest?.version || '0.0.0', build: String(latest?.buildVersion || '') };
  console.log(`Créateur : ${target.version} (${target.build}) ; AltStore PAL : ${published.version} (${published.build})`);

  let result;
  if (compareVersions(published.version, target.version) > 0
    || (published.version === target.version && published.build === target.build)) {
    result = { action: 'wait', reason: 'source PAL à jour' };
  } else {
    try {
      result = await nextStep({
        api,
        appId,
        target,
        demoPassword: requireEnv('ASC_DEMO_ACCOUNT_PASSWORD'),
        altstore,
        afterUpload,
      });
    } catch (error) {
      if (!(error instanceof DryRunStop)) throw error;
      result = { action: 'wait', reason: `essai : s'arrêterait avant ${error.message}` };
    }
  }
  const line = `${target.version} (${target.build}) : ${result.action}, ${result.reason}`;
  console.log(line);
  if (process.env.GITHUB_STEP_SUMMARY) await appendFile(process.env.GITHUB_STEP_SUMMARY, `${line}\n`);
  if (afterUpload) return;

  await syncAppleIssue(issues, result.appleIssue, { repo, appId, ghWrite });
  if (process.env.GITHUB_OUTPUT) {
    const outputs = {
      // Un essai annonce l'étape sans lancer de build ni de publication.
      action: dryRun ? 'wait' : result.action,
      repository: UPSTREAM,
      tag: target.tag,
      version: target.version,
      build_number: target.build,
      adp_id: result.adpId || '',
    };
    await appendFile(process.env.GITHUB_OUTPUT, Object.entries(outputs).map(([k, v]) => `${k}=${v}\n`).join(''));
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) await main();
