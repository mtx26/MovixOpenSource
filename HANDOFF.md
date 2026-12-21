# Passation — 21 décembre 2026

Dépôt : fork `mtx26/MovixOpenSource` (remote `origin`). Le vrai Movix est `movixstream/MovixOpenSource` (remote `upstream`) : ses mainteneurs fusionnent les PR, pas nous.

## État

### PR ouvertes sur movixstream

| PR | Branche du fork | Tête | Contenu | Issue |
|---|---|---|---|---|
| #32 | `fix/watchparty-bad-network` | `1660203` | Invité synchronisé sur un réseau lent et à la pause (2 commits) | #30 |
| #36 | `feat/watchparty-sans-perte` | `3c43fc7` | Changement de contenu, mode démocratique, modes Fluide et Synchro, correctifs du lecteur. **Découpage en cours** (voir « Reste à faire ») ; part encore des anciens commits de #32 | #28, #29, #33, #49 |
| #25 | `ci/ios-builds-test` | `b0bcb53` | Builds de test iPhone par une page OTA, **en brouillon** (proposition non demandée) | — |
| #45 | `fix/reprise-multi-appareil` | `01b5cea` | Reprise d'une série par l'appareil le plus récent | #39 |
| #46 | `fix/tv-pause-en-quittant` | `b8f06b5` | Appli TV : pause en quittant l'appli ou en veille | #35 (partie 1) |
| #50 | `fix/test-cast-ismp4` | `067a65d` | Test Cast réparé (échouait sur `main`) | #48 |
| #51 | `fix/qualite-auto` | `e81fac8` | Lecteur en qualité « Auto » par défaut | #47 |
| #52 | `feat/series-nouvel-episode` | `b9118f2` | Séries terminées de retour dans « Reprendre » (réglage, désactivé par défaut) | #43 |

Aucun retour des mainteneurs au 21 décembre ; `upstream/main` n'a pas bougé (`9eb5b80`). #36 dépend de #32 : fusionner #32 d'abord.

Le 21 décembre, les PR ont été remises au format du mainteneur (titre à l'infinitif, description de 1,5 à 3 k caractères, commits propres, section « À valider » pour une règle produit) ; voir la mémoire `maintainer-pr-conventions`.

### Audit des tests du 21 décembre

Chaque correction a été vérifiée par mutation : le test renforcé échoue sur le code faussé, l'ancien passait.

- **#32** : un test sans effet retiré, le test de pause rendu sensible au seuil. 26 tests watch party.
- **#36** : seuils du moteur testés juste au-dessous et au niveau de chaque limite (Rust et JS). Ajouts côté serveur : pause voulue pendant une attente, arrivant pendant une attente. Ajouts côté client : la pause d'un invité sans contrôle en Synchro, l'intervalle des sondes d'horloge, une horloge figée pour un test sensible à la charge. Doublons retirés. 206 tests watch party et lecteur, `cargo test` vert. Les limites hors navigateur sont listées dans la PR.
- **#45** : bornes 95 % et 35 s, et « la plus récente l'emporte » ajoutées. 72 + 67 tests.
- **#52** : cas limites des saisons et des dates ajoutés. 164 tests ; migration jamais lancée sur un vrai MySQL (dit dans la PR).
- **#46** : 350 tests JVM verts ; scénarios manuels ajoutés à la PR. Aucun appareil ni émulateur disponible.
- **#51** : la PR dit maintenant que la baisse de qualité n'a pas été observée dans un navigateur.
- **#50** : rien à changer.
- **#25** : `IOS_OTA_CERT` est encore utilisé par le workflow OTA horaire de `origin/main`, **ne pas le supprimer**. `IOS_OTA_CODE`, inutilisé, a été supprimé.

## Reste à faire, dans l'ordre

1. **Retours des mainteneurs** sur les huit PR : corriger sur la même branche.
2. **#42 (logique du « vu »)**, règles décidées le 21 décembre, PR à écrire :
   - le serveur pose « Vu » pour les comptes, dès le début du générique de fin s'il est connu, sinon à 95 % (ou à la vraie fin de la vidéo) ;
   - 95 % partout, en valeur fixe ; rien de rétroactif ;
   - une série dont tous les épisodes sont vus devient « Vu ». Avec le réglage de #52, un nouvel épisode lui retire ce « Vu » (à ajouter dans #52) ;
   - le marquage de la page Profil reste pour les visiteurs sans compte.
3. **Découpage de #36** (décidé le 21 décembre ; plan réconcilié, exécution en cours) :
   - B `fix/lecteur-nouveau-decodeur` depuis main : position gardée après un nouveau décodeur hls.js (Refs #49) ;
   - C `fix/watchparty-changer-contenu` depuis main : changement de contenu et épisode suivant (#28, #29) ;
   - D `fix/watchparty-democratie` depuis #32 : mode démocratique et co-hôtes ;
   - E = #36 réduite aux modes Fluide et Synchro, empilée sur #32 → D → C → B, en brouillon jusqu'à l'accord du mainteneur ;
   - avant de réécrire #36 : tag `bak/pr36-3c43fc7`.
4. **Banc de bout en bout** (`test/donnees-fictives`, son code applicatif est celui de #36 ; seuls `tests/` diffèrent) :
   - geste croisé : la limite de 1 s égale l'aller-retour maximal du réseau lent, d'où des échecs aléatoires (1,03 s une fois sur huit). La lier au réseau (≈ 1,2 s) et dire « jusqu'à un aller-retour réseau » dans #36 ;
   - `modes.mjs` : resserrer les tolérances (Synchro 0,15 s au lieu de 0,5 s, écart de Paul borné en Fluide, vitesses contrôlées) ;
   - aucun scénario de coupure réseau.
   Chaque point se vérifie en relançant le banc, si la mémoire d'échange le permet.
5. **#45** : vérifier sur données fictives les deux fiches série (bouton « Continuer », saison ouverte), sans test aujourd'hui.
6. **Décidé le 21 décembre, rien à changer** : « Ne plus attendre » reste réservé à l'hôte (#36) ; l'écran de veille au-dessus d'une bande-annonce en pause reste tel quel (#46).
7. **#44 (SensCritique, Simkl, Trakt)** : bloquée (pas d'API publique ou clé liée à un compte).
8. **Émulateur Android** : KVM inaccessible tant que l'utilisateur n'est pas dans le groupe `kvm`.
9. **#35 partie 2** : abandonnée ; fermer l'issue quand #46 est fusionnée.

## Lancer les tests (pas de node sur l'hôte)

Un conteneur à la fois, mémoire bornée :

```bash
docker run --rm --memory 1g --memory-swap 1g --user $(id -u):$(id -g) -e HOME=/tmp \
  -e WATCHPARTY_NODE_MODULES=$HOME/.local/state/movix-e2e/node_modules \
  -v $HOME/.local/state/movix-e2e:$HOME/.local/state/movix-e2e:ro -v "$PWD":"$PWD" -w "$PWD" \
  node:22-bookworm node --test tests/watchParty*.test.*
```

- `~/.local/state/movix-e2e/node_modules` contient les dépendances serveur de la watch party et `playwright-core` 1.66 (banc : `NODE_PATH` vers ce dossier, `BROWSER=$HOME/.cache/ms-playwright/chromium-1234/chrome-linux64/chrome`).
- Le `npm ci` de Main API échoue (E404 sur `streamed-pk-hls-stream-resolver`, dépendance GitHub disparue). Contournement : retirer la ligne, `npm install --ignore-scripts`, puis `git checkout -- package.json package-lock.json`.
- Rust : `cargo test -j 2` dans `wasm/watchparty-sync`.

## Branches et sauvegardes

| Branche ou tag | Encore utile ? |
|---|---|
| Branches des huit PR | Oui, jusqu'à leur fusion |
| `test/donnees-fictives` | Oui : banc d'essai (site fictif et tests de bout en bout). Fork seulement |
| `wip/handoff-watchparty` | Ce fichier et les anciens scripts d'essais (`tools/mock/e2e/anciens/`). Rien à fusionner |
| `wip/stash-correctif-32` | Ancien stash du 16 décembre, dépassé par #32. Gardé pour ne rien perdre |
| Tags `bak/pr32-8780066`, `bak/pr36-ef75e1d`, `bak/pr45-5471178`, `bak/pr52-80ce3e7`, puis `bak/pr25-5f65253`, `bak/pr32-e8c39e8`, `bak/pr45-5314204`, `bak/pr46-61e32d2`, `bak/pr51-7afaf98`, `bak/pr52-7b18e99` | Têtes des PR avant chaque réécriture du 21 décembre. Locaux, jamais poussés |
| Branches locales `remise/pr25`, `remise/pr32`, `remise/pr45`, `remise/pr51`, `remise/pr52` | Brouillons de la remise en forme, déjà poussés sous les noms des PR. Suppression possible avec l'accord de l'utilisateur |

Aucun worktree en cours. Le 21 décembre, avec l'accord de l'utilisateur : `/tmp/claude-i35`, `/tmp/pw`, les anciennes sauvegardes `bak/*` et le secret `IOS_OTA_CODE` du fork ont été supprimés. Les dépendances de test sont dans `~/.local/state/movix-e2e`.

<!-- MTX26-REPRISE-START -->
Reprendre les PR existantes sur leurs branches.
Attendre #32 avant la fusion amont de #36.
Suivre les retours des mainteneurs et corriger seulement si nécessaire.
Pas de nouvelle issue sans demande du propriétaire.
#42 attend une décision ; #44 reste reportée.
Ne jamais fusionner à la place des mainteneurs.
<!-- MTX26-REPRISE-END -->
