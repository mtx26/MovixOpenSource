#!/usr/bin/env node
// Génère la source AltStore PAL de Movix (movix-ios-pal-source.json).
//
// Contrairement à la source AltStore Classic/SideStore, qui sert une IPA non
// signée, celle-ci décrit le paquet de distribution alternative (ADP)
// qu'Apple produit après notarisation. Les fichiers de l'ADP sont publiés
// tels quels comme assets d'une release GitHub : GitHub les sert à plat, sans
// l'arborescence d'origine, d'où le champ `assetURLs` qui donne l'URL de
// chaque fichier (clé = nom du fichier sans extension).
//
// Version, bundle ID, entitlements et permissions ne sont jamais des
// constantes : AltStore PAL refuse d'installer une app dont les permissions
// ne correspondent pas à celles annoncées. L'app de l'ADP étant chiffrée, le
// workflow les tire du manifest d'Apple et des fichiers du tag de la version.

import { readdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { basename, extname, join } from 'node:path';
import {
  fail,
  required,
  requiredHttps,
  sourceDate,
  subtitle,
  tintColor,
  website,
} from './ios-source-common.mjs';

function readJson(name) {
  const path = required(name);
  try {
    return JSON.parse(readFileSync(path, 'utf8'));
  } catch (error) {
    fail(`${name} is not a readable JSON file: ${path} (${error.message})`);
  }
}

function listFiles(dir) {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const path = join(dir, entry.name);
    return entry.isDirectory() ? listFiles(path) : [path];
  });
}

function requiredMatch(label, value, pattern) {
  if (typeof value !== 'string' || !pattern.test(value)) {
    fail(`${label} is missing or malformed: ${value}`);
  }
  return value;
}

const adpDir = required('IOS_PAL_ADP_DIR');
const info = readJson('IOS_PAL_INFO_PATH');
const entitlements = readJson('IOS_PAL_ENTITLEMENTS_PATH');
const iconURL = requiredHttps('IOS_SOURCE_ICON_URL');
const notesURL = requiredHttps('IOS_SOURCE_NOTES_URL');
const outputPath = required('IOS_PAL_OUTPUT');

// « Apple ID » numérique de la fiche App Store Connect (App Information).
const marketplaceID = requiredMatch(
  'IOS_PAL_MARKETPLACE_ID', required('IOS_PAL_MARKETPLACE_ID'), /^\d+$/,
);

const assetBaseURL = requiredHttps('IOS_PAL_ASSET_BASE_URL');
if (!assetBaseURL.endsWith('/')) {
  fail(`IOS_PAL_ASSET_BASE_URL must end with a slash: ${assetBaseURL}`);
}

const bundleIdentifier = requiredMatch('CFBundleIdentifier', info.CFBundleIdentifier, /^[A-Za-z0-9.-]+$/);
const version = requiredMatch('CFBundleShortVersionString', info.CFBundleShortVersionString, /^\d+\.\d+\.\d+$/);
const buildVersion = requiredMatch('CFBundleVersion', info.CFBundleVersion, /^\d+(\.\d+)*$/);
const minOSVersion = requiredMatch('MinimumOSVersion', info.MinimumOSVersion, /^\d+(\.\d+)*$/);

if (entitlements === null || typeof entitlements !== 'object' || Array.isArray(entitlements)) {
  fail('IOS_PAL_ENTITLEMENTS_PATH must contain the entitlements dictionary of the app');
}
// Les docs AltStore dispensent de déclarer ces deux-là : ils sont propres à
// l'équipe de signature et présents dans toute app signée.
const implicitEntitlements = new Set([
  'application-identifier',
  'com.apple.developer.team-identifier',
]);
const declaredEntitlements = Object.keys(entitlements)
  .filter((key) => !implicitEntitlements.has(key))
  .sort();

const privacy = Object.fromEntries(
  Object.entries(info)
    .filter(([key, value]) => key.endsWith('UsageDescription') && typeof value === 'string')
    .sort(([a], [b]) => a.localeCompare(b)),
);

let files = [];
try {
  files = listFiles(adpDir);
} catch {
  fail(`IOS_PAL_ADP_DIR is not a readable directory: ${adpDir}`);
}

// Chaque fichier de l'ADP devient un asset de release servi à plat sous son
// nom : deux fichiers de même clé (nom sans extension) rendraient la source
// ambiguë.
const assetURLs = {};
let size = 0;
for (const file of files) {
  const name = basename(file);
  // GitHub renomme les assets aux caractères exotiques : l'URL calculée ici
  // ne correspondrait plus au fichier servi.
  if (!/^[A-Za-z0-9._-]+$/.test(name)) {
    fail(`ADP file name cannot be served as-is by GitHub releases: ${name}`);
  }
  const key = name.slice(0, name.length - extname(name).length);
  if (Object.hasOwn(assetURLs, key)) {
    fail(`Two ADP files share the asset key "${key}": ${file}`);
  }
  assetURLs[key] = `${assetBaseURL}${name}`;
  // La taille annoncée est celle d'une variante : la plus lourde, pour ne
  // jamais sous-estimer le téléchargement.
  if (name.endsWith('.ipa')) {
    size = Math.max(size, statSync(file).size);
  }
}
if (assetURLs.manifest !== `${assetBaseURL}manifest.json`) {
  fail(`The ADP has no manifest.json: ${adpDir}`);
}
if (!assetURLs.signature) {
  fail(`The ADP has no signature file: ${adpDir}`);
}
if (size <= 0) {
  fail(`The ADP has no .ipa variant: ${adpDir}`);
}

const versionDescription =
  `Version ${version} (build ${buildVersion}). Notes de version : ${notesURL}`;

// AltStore PAL retrouve la version installée dans `versions` ; absente, il la
// croit égale à la plus récente et ne propose jamais la mise à jour. Les
// versions déjà publiées restent donc, après la nouvelle.
let previousVersions = [];
try {
  previousVersions = JSON.parse(readFileSync(outputPath, 'utf8')).apps?.[0]?.versions ?? [];
} catch (error) {
  if (error.code !== 'ENOENT') {
    fail(`IOS_PAL_OUTPUT is not a readable PAL source: ${outputPath} (${error.message})`);
  }
}
previousVersions = previousVersions.filter(
  (entry) => entry.version !== version || entry.buildVersion !== buildVersion,
);

// Cette source n'est pas publiée par les créateurs de Movix : elle doit le
// dire et les créditer en premier (licence CC BY-NC 4.0, crédits conservés).
const creatorRepoURL = 'https://github.com/movixstream/MovixOpenSource';
const publisher = 'mtx26';

// L'identifiant de source diffère de celui de la source Classic
// (com.movix.source) : les deux décrivent des binaires différents et ne
// doivent jamais se confondre chez un utilisateur qui ajouterait les deux.
// Comme pour l'autre source, il ne doit plus jamais changer.
const source = {
  name: 'Movix',
  identifier: 'com.movix.source.pal',
  subtitle,
  description:
    `Source non officielle de Movix pour AltStore PAL (Union européenne), publiée par ${publisher}. ` +
    `Movix est créé et développé par l'équipe Movix : ${creatorRepoURL}. ` +
    `${publisher} n'en est pas le créateur et publie seulement cette version notarisée par Apple. ` +
    "Ajoutez la source pour installer l'application iOS et recevoir ses mises à jour.",
  iconURL,
  website,
  tintColor,
  apps: [
    {
      name: 'Movix',
      bundleIdentifier,
      marketplaceID,
      developerName: 'Movix',
      subtitle,
      localizedDescription:
        "Movix est créé et développé par l'équipe Movix, à qui revient tout le " +
        `mérite du projet : ${creatorRepoURL}\n\n` +
        "Application iOS de Movix : navigation intégrée, lecture vidéo native, " +
        "image dans l'image, Chromecast et DNS sécurisé.\n\n" +
        "Cette version, notarisée par Apple, installée et mise à jour par AltStore PAL, " +
        `est publiée par ${publisher}, qui n'est pas le créateur de Movix.`,
      iconURL,
      tintColor,
      appPermissions: { entitlements: declaredEntitlements, privacy },
      versions: [
        {
          version,
          buildVersion,
          date: sourceDate(),
          localizedDescription: versionDescription,
          downloadURL: assetURLs.manifest,
          assetURLs,
          size,
          minOSVersion,
        },
        ...previousVersions,
      ],
    },
  ],
  news: [],
};

writeFileSync(outputPath, `${JSON.stringify(source, null, 2)}\n`);
console.log(
  `Source PAL écrite dans ${outputPath} (${Object.keys(assetURLs).length} fichiers ADP, ` +
    `version ${version}, build ${buildVersion}, ${declaredEntitlements.length} entitlements)`,
);
