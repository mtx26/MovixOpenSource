#!/usr/bin/env node
// Génère la source AltStore/SideStore de Movix (movix-ios-source.json).
//
// Toutes les entrées viennent de l'environnement : le job de release du
// workflow ios-unsigned est le seul appelant légitime, et une valeur hors
// format doit faire échouer la publication plutôt que servir une source
// invalide aux utilisateurs qui l'ont ajoutée dans leur store.

import { statSync, writeFileSync } from 'node:fs';
import {
  appDescription,
  fail,
  required,
  requiredHttps,
  sourceDate,
  subtitle,
  tintColor,
  website,
} from './ios-source-common.mjs';

const version = required('IOS_SOURCE_VERSION');
if (!/^\d+\.\d+\.\d+$/.test(version)) {
  fail(`IOS_SOURCE_VERSION is not a bare semantic version: ${version}`);
}

const buildNumber = required('IOS_SOURCE_BUILD_NUMBER');
if (!/^\d+$/.test(buildNumber)) {
  fail(`IOS_SOURCE_BUILD_NUMBER is not a bare integer: ${buildNumber}`);
}

const minOSVersion = required('IOS_SOURCE_MIN_OS');
if (!/^\d+(\.\d+)*$/.test(minOSVersion)) {
  fail(`IOS_SOURCE_MIN_OS is not a dotted version: ${minOSVersion}`);
}

const ipaPath = required('IOS_SOURCE_IPA_PATH');
let size = 0;
try {
  size = statSync(ipaPath).size;
} catch {
  fail(`IOS_SOURCE_IPA_PATH is not readable: ${ipaPath}`);
}
if (size <= 0) {
  fail(`IOS_SOURCE_IPA_PATH points to an empty file: ${ipaPath}`);
}

const downloadURL = requiredHttps('IOS_SOURCE_DOWNLOAD_URL');
const iconURL = requiredHttps('IOS_SOURCE_ICON_URL');
const notesURL = requiredHttps('IOS_SOURCE_NOTES_URL');
const outputPath = required('IOS_SOURCE_OUTPUT');
const scarletOutputPath = required('IOS_SCARLET_OUTPUT');

const date = sourceDate();
const versionDescription =
  `Version ${version} (build ${buildNumber}). Notes de version : ${notesURL}`;

// « identifier » (source) et « bundleIdentifier » (app) ne doivent JAMAIS
// changer : AltStore et SideStore s'en servent comme clés primaires ; les
// modifier ferait disparaître Movix chez tous les utilisateurs qui ont déjà
// ajouté la source.
const source = {
  name: 'Movix',
  identifier: 'com.movix.source',
  subtitle,
  description:
    "Source officielle de Movix pour AltStore et SideStore. " +
    "Ajoutez-la pour installer l'application iOS et recevoir ses mises à jour.",
  iconURL,
  website,
  tintColor,
  apps: [
    {
      name: 'Movix',
      bundleIdentifier: 'com.movix.app',
      developerName: 'Movix',
      subtitle,
      localizedDescription:
        `${appDescription} L'IPA distribuée ici n'est pas signée : AltStore ` +
        "ou SideStore la signe automatiquement avec votre identifiant Apple " +
        "au moment de l'installation.",
      iconURL,
      tintColor,
      // L'IPA est compilée sans entitlements ni signature : la liste vide est
      // exacte, pas un oubli.
      appPermissions: { entitlements: [], privacy: {} },
      versions: [
        {
          version,
          buildVersion: buildNumber,
          date,
          localizedDescription: versionDescription,
          downloadURL,
          size,
          minOSVersion,
        },
      ],
      // Champs hérités du premier format de source : les anciens AltStore les
      // lisent à la place de « versions ». Duplication exacte de la dernière
      // version, jamais d'autres valeurs.
      version,
      versionDate: date,
      versionDescription,
      downloadURL,
      size,
      beta: false,
    },
  ],
  news: [],
};

// Scarlet lit un format à lui : un bloc META, puis des seaux par catégorie
// (« Tweaked », « Jailbreaks », « Emulators », « Other »). Movix n'est ni un
// tweak ni un émulateur, donc « Other ».
//
// Scarlet signe avec un certificat d'entreprise partagé, pas avec le compte
// Apple de l'utilisateur : rien à payer ni à faire signer côté Movix, mais
// quand Apple révoque ce certificat, toutes les apps installées par Scarlet
// cessent de s'ouvrir d'un coup. C'est pourquoi la source AltStore/SideStore
// reste la voie recommandée, celle-ci n'étant qu'un confort supplémentaire
// pour qui n'a pas d'ordinateur sous la main.
const scarletSource = {
  META: {
    repoName: 'Movix',
    repoIcon: iconURL,
  },
  Other: [
    {
      name: 'Movix',
      version,
      // `down` est l'équivalent Scarlet de `downloadURL` : même IPA, même
      // fichier que celui publié dans la release.
      down: downloadURL,
      category: 'Other',
      description:
        `${appDescription} L'IPA distribuée ici n'est pas signée : Scarlet ` +
        "la signe au moment de l'installation. " +
        versionDescription,
      bundleID: 'com.movix.app',
      icon: iconURL,
      dev: 'Movix',
      contact: { web: website },
    },
  ],
};

writeFileSync(outputPath, `${JSON.stringify(source, null, 2)}\n`);
writeFileSync(scarletOutputPath, `${JSON.stringify(scarletSource, null, 2)}\n`);
console.log(
  `Sources écrites dans ${outputPath} et ${scarletOutputPath} ` +
    `(IPA de ${size} octets, version ${version}, build ${buildNumber})`,
);
