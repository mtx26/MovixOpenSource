# Passation — 20 décembre 2026

Dépôt : fork `mtx26/MovixOpenSource` (remote `origin`). Le vrai Movix est `movixstream/MovixOpenSource` (remote `upstream`) : ses mainteneurs fusionnent les PR, pas nous.

## Fait

### PR ouvertes sur movixstream

| PR | Branche du fork | Contenu | Issue fermée |
|---|---|---|---|
| #32 | `fix/watchparty-bad-network` | Invité synchronisé sur un mauvais réseau (3 commits) | #30 |
| #36 | `feat/watchparty-sans-perte` | Changement de contenu, mode démocratique, modes Fluide et Synchro, correctifs du lecteur. Part des 3 commits de #32, plus 1 commit | #28, #29, #33, #49 |
| #25 | `ci/ios-builds-test` | Builds de test iPhone installés par une page OTA (build iOS GitHub réussi) | — |
| #45 | `fix/reprise-multi-appareil` | Reprise d'une série par l'appareil le plus récent | #39 |
| #46 | `fix/tv-pause-en-quittant` | Appli TV : pause en quittant l'appli ou en veille | #35 (partie 1) |
| #50 | `fix/test-cast-ismp4` | Test Cast réparé (échouait sur `main`) | #48 |
| #51 | `fix/qualite-auto` | Lecteur en qualité « Auto » par défaut | #47 |
| #52 | `feat/series-nouvel-episode` | Réglage pour faire revenir les séries terminées dans « Reprendre » (désactivé par défaut) | #43 |

Toutes sont poussées, et GitHub donne #32 et #36 fusionnables sans conflit. #36 dépend de #32 : fusionner #32 d'abord.

### Vérifications de #36 (dernière version, `ef75e1d`)

- `node --test tests/watchParty*.test.*` : 172 tests réussissent. Tests du lecteur : tous réussissent sauf le test Cast, déjà en échec sur `main` (corrigé par #50).
- `cargo test` passe ; `tsc` et ESLint : rien de nouveau par rapport à `main`.
- Dans le navigateur, sur données fictives : Synchro et Fluide passent en MP4 et en HLS ; un nouveau décodeur chez l'hôte n'envoie plus aucun ordre au salon ; l'hôte est ramené à son ancienne position 1 fois sur 88 sauts (4 sur 16 avant) ; les 8 scénarios de gestes passent.

### Issues

- Créées : #42, #43, #44, #47, #48, #49 ; textes raccourcis (avec #35).
- #35 : rangée « Reprendre » sur l'accueil de la télé abandonnée (Amazon a arrêté les recommandations d'applis sur Fire TV en mai 2025), commentaire dans l'issue.
- L'utilisateur ne veut plus de nouvelles issues sans demande de sa part.

### Outil de tests sur données fictives

Sur `test/donnees-fictives` (fork seulement, jamais en PR) : `tools/mock/e2e/`. `node tools/mock/e2e/run.mjs [filtre]` démarre le site fictif, deux réseaux lents et les navigateurs, lance les scénarios (21, environ 20 min en tout), affiche un tableau et arrête tout. Mode d'emploi et ajout d'un scénario : `tools/mock/e2e/README.md`.

## Reste à faire, dans l'ordre

1. **Suivre les retours des mainteneurs** sur #32, #36, #25, #45, #46, #50, #51, #52, et corriger sur la même branche.
2. **#42 (logique du « vu »)** : attend une décision de l'utilisateur — qui marque un titre « Vu » en fin de lecture, le lecteur ou le serveur ? Ensuite seulement, une PR.
3. **#35 partie 2** : rien à faire (abandonnée). Fermer l'issue quand #46 est fusionnée.
4. **Scénario « geste croisé »** : il reste juste sous la limite de 1 s documentée dans #36 sur une machine chargée (une fois sur huit à 1,03 s). S'il échoue souvent, choisir entre 1 s et environ 1,1 s.
5. **#44 (SensCritique, Simkl, Trakt)** : bloquée. SensCritique n'a pas d'API publique ; Trakt et Simkl demandent une clé d'application liée à un compte.
6. **Émulateur Android** : KVM inaccessible tant que l'utilisateur n'est pas dans le groupe `kvm` (`sudo usermod -aG kvm mtx26`, puis se reconnecter).
7. **#25** : le secret `IOS_OTA_CERT` ne sert plus et peut être supprimé ; pas d'environnement GitHub protégé (décision de l'utilisateur).

## Branches

| Branche | Encore utile ? |
|---|---|
| `fix/watchparty-bad-network`, `feat/watchparty-sans-perte`, `ci/ios-builds-test`, `fix/reprise-multi-appareil`, `fix/tv-pause-en-quittant`, `fix/test-cast-ismp4`, `fix/qualite-auto`, `feat/series-nouvel-episode` | Oui : têtes des PR ouvertes. Les garder jusqu'à leur fusion |
| `test/donnees-fictives` | Oui : banc d'essai (site fictif et tests de bout en bout), contient #36. Fork seulement |
| `wip/handoff-watchparty` | Ce fichier, et les scripts d'essais écrits hors du dépôt avant l'outil (`tools/mock/e2e/anciens/`), gardés pour mémoire. Rien à fusionner |
| `wip/stash-correctif-32` | Ancien stash du 16 décembre (premier correctif de #32 appliqué sur la branche de test), dépassé par #32. Gardé pour ne rien perdre |
| `bak/pr36-4commits`, `bak/pr36-precleanup`, `bak/pr36-squashed` et les tags `bak/pr25`, `bak/pr32`, `bak/pr36`, `bak/test` | Non : sauvegardes locales d'avant le nettoyage des PR, jamais poussées. Peuvent être supprimées |
| `main` | Branche principale du fork, non modifiée par ce travail |

Aucun worktree : le travail s'est fait dans ce dossier et dans des clones jetables de `/tmp`, tous poussés puis supprimés, sauf `/tmp/claude-i35` (même commit que `fix/tv-pause-en-quittant`, avec l'APK de test compilé) qui peut être supprimé.
