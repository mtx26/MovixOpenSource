// App Store Connect autour de l'envoi TestFlight (.github/workflows/ios-native-testflight.yml).
//
//   prepare : enregistre l'identifiant de l'appli et dit si sa fiche existe.
//             Apple ne laisse créer la fiche que sur son site.
//   testers : attend que le build soit traité, puis le donne au seul titulaire
//             du compte, dans un groupe interne.
//
// Les journaux d'Actions d'un dépôt public sont lisibles par tous : aucun nom
// ni adresse n'y est écrit.
import { appendFileSync } from 'node:fs';
import { setTimeout as sleep } from 'node:timers/promises';
import { pathToFileURL } from 'node:url';

const GROUP = 'Movix';

export async function prepare(api, bundleId, name) {
  const ids = (await api('GET', `/v1/bundleIds?filter[identifier]=${bundleId}&limit=200`)).data;
  // Le filtre d'Apple rend aussi les identifiants qui commencent pareil.
  if (!ids.some((one) => one.attributes.identifier === bundleId)) {
    await api('POST', '/v1/bundleIds', {
      data: { type: 'bundleIds', attributes: { identifier: bundleId, name, platform: 'IOS' } },
    });
  }
  return findApp(api, bundleId);
}

async function findApp(api, bundleId) {
  const apps = (await api('GET', `/v1/apps?filter[bundleId]=${bundleId}`)).data;
  return apps.find((app) => app.attributes.bundleId === bundleId) ?? null;
}

export async function testers(api, bundleId, number, { wait = sleep, tries = 45 } = {}) {
  const app = await findApp(api, bundleId);
  if (!app) throw new Error('Fiche introuvable dans App Store Connect');

  let build;
  for (let i = 0; i < tries; i += 1) {
    build = (await api('GET', `/v1/builds?filter[app]=${app.id}&filter[version]=${number}&limit=1`)).data[0];
    if (build && build.attributes.processingState !== 'PROCESSING') break;
    await wait(60_000);
  }
  const state = build?.attributes.processingState ?? 'absent';
  if (state !== 'VALID') throw new Error(`Build ${number} : ${state}`);

  const groups = (await api('GET', `/v1/betaGroups?filter[app]=${app.id}&limit=200`)).data;
  let group = groups.find((one) => one.attributes.isInternalGroup && one.attributes.name === GROUP);
  group ??= (await api('POST', '/v1/betaGroups', {
    data: {
      type: 'betaGroups',
      attributes: { name: GROUP, isInternalGroup: true, hasAccessToAllBuilds: true },
      relationships: { app: { data: { type: 'apps', id: app.id } } },
    },
  })).data;

  const owner = (await api('GET', '/v1/users?filter[roles]=ACCOUNT_HOLDER&limit=1')).data[0]?.attributes;
  if (!owner) throw new Error('Titulaire du compte introuvable');
  const members = (await api('GET', `/v1/betaGroups/${group.id}/betaTesters?limit=200`)).data;
  if (members.some((one) => one.attributes.email?.toLowerCase() === owner.username.toLowerCase())) return;
  await api('POST', '/v1/betaTesters', {
    data: {
      type: 'betaTesters',
      attributes: { email: owner.username, firstName: owner.firstName, lastName: owner.lastName },
      relationships: { betaGroups: { data: [{ type: 'betaGroups', id: group.id }] } },
    },
  });
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  const { ascClientFromEnv, requireEnv } = await import('../../app/scripts/asc-api.mjs');
  const api = ascClientFromEnv();
  const bundleId = requireEnv('BUNDLE_ID');
  if (process.argv[2] === 'prepare') {
    const found = Boolean(await prepare(api, bundleId, 'Movix iPhone'));
    appendFileSync(requireEnv('GITHUB_OUTPUT'), `ready=${found}\n`);
    console.log(found ? 'Fiche trouvée' : `::warning::Crée la fiche de ${bundleId} sur appstoreconnect.apple.com, puis relance.`);
  } else {
    await testers(api, bundleId, requireEnv('BUILD_NUMBER'));
    console.log('Build prêt dans TestFlight');
  }
}
