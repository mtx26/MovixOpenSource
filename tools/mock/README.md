# Données fictives

Lance le site en local avec un catalogue inventé : ni clé TMDB ni API nécessaires. Sert à tester la navigation, y compris depuis un téléphone sur le même Wi-Fi. Le build de production et `npm run dev` ne changent pas.

## Lancer

```bash
npx vite --config tools/mock/vite.config.ts
```

Sur le téléphone, ouvrir l'adresse « Network » du réseau Wi-Fi affichée par Vite (`http://<IP du PC>:3000`). Windows demande une fois d'autoriser Node.js dans le pare-feu (réseau privé). Autre port : variable `PORT`.

Le serveur est visible de tout le réseau : ne le lancer que sur un Wi-Fi de confiance. Il ne sert que le site ; `.env`, les clés, `app/` et `API/` sont refusés.

Un bandeau « Données fictives » reste affiché en bas à gauche.

## Vrais films et séries

Avec une clé TMDB (v3) dans un fichier hors du dépôt, les fiches et les images viennent de TMDB ; le reste ne change pas :

```bash
MOCK_TMDB_KEY_FILE=~/.config/cles/tmdb npx vite --config tools/mock/vite.config.ts
```

La clé reste sur le serveur, jamais dans la page. Chaque réponse est gardée dans `node_modules/.cache/movix-mock-tmdb` (`MOCK_TMDB_CACHE` pour un autre dossier) : des appareils qui partagent ce dossier montrent les mêmes données. Le vider pour les actualiser ; TMDB demande de ne pas les garder plus de six mois.

This product uses the TMDB API but is not endorsed or certified by TMDB.

## Applis des télés

```bash
node tools/mock/server.mjs 8098
```

Mêmes données sans Vite, aux chemins d'origine : `/3/…` et `/t/p/…` comme TMDB, `/api/…` comme l'API principale. Il n'écoute que sur cette machine ; l'émulateur Android le joint à `http://10.0.2.2:8098`. `HOST=0.0.0.0` l'ouvre au réseau.

## Ce qui est simulé

| Simulé | Non simulé (404) |
|---|---|
| Accueil, catalogues, fiches film, série, personne et collection, saisons, recherche | Compte, profils, historique, synchronisation |
| Affiches et images (SVG générés) | Autres sources du lecteur et extraction |
| Lecteur des films et des épisodes : la vidéo de test, en MP4 direct ou en HLS | Lecteur des animes |
| Watch party : le vrai serveur, salons en mémoire | |

Les routes non simulées répondent 404 et sont notées une fois dans le terminal (`[mock] non simulé : …`). Les quelques identifiants TMDB réels écrits en dur dans l'accueil (sélection de l'équipe, sagas) reçoivent un élément inventé.

## Watch party

Le vrai serveur (`API/watchpartyAPI`) démarre avec Vite, qui lui relaie le salon : même adresse depuis le PC et le téléphone. Ses dépendances manquent au `package.json` racine ; les ajouter sans le modifier :

```bash
npm install --no-save express socket.io cors dotenv playwright-core
```

`playwright-core` ne sert qu'aux tests de bout en bout ci-dessous. Tout installer en une commande : un second `npm install --no-save` retire les paquets du premier. Ou indiquer un autre `node_modules` qui contient les dépendances du serveur dans `WATCHPARTY_NODE_MODULES`. Sans elles, le site démarre sans watch party. Port interne : `MOCK_WATCHPARTY_PORT` (25599).

Tests de bout en bout : une commande démarre le site, deux réseaux lents et les navigateurs, puis vérifie la watch party (changement de contenu, Synchro et Fluide, gestes, lecteur) et le tour des pages. Scénarios, options et ajout d'un scénario : [`e2e/README.md`](e2e/README.md).

```bash
node tools/mock/e2e/run.mjs changement
```

Invité automatique, pour tester seul : il rejoint un salon et affiche ce qu'il reçoit (contenu, hôte, lecture et pause, messages). Sur un autre site Movix, donner l'adresse de son API watch party avec `--api`.

```bash
node tools/mock/watchparty-bot.mjs <lien d'invitation ou code> http://localhost:3000
```

## Vidéo de test

Tous les films et épisodes lisent `media/big-buck-bunny-360p-2min.mp4` : 2 min de *Big Buck Bunny* (le même extrait en boucle), H.264 en 360p, sans son, lisible sur iPhone.

Les films d'identifiant pair (1002, 1004…) lisent le même extrait en HLS (`media/hls/`, source « Ibdov ») : 360p et 240p, segments MPEG-TS de 4 s. La commande qui les produit est en tête de `master.m3u8`.

Big Buck Bunny, (c) copyright 2008, Blender Foundation | www.bigbuckbunny.org. Licence [Creative Commons Attribution 3.0](https://creativecommons.org/licenses/by/3.0/). Extrait de [test-videos.co.uk](https://test-videos.co.uk/bigbuckbunny/mp4-h264).

## Tester une branche

Fusionner la branche dans une branche locale qui contient cet outil, puis lancer la commande :

```bash
git switch -c test/ma-branche main
git merge ma-branche
```

## Vérifier sans téléphone

Serveur lancé, un Chrome ou Edge sans fenêtre, réglé comme un iPhone, parcourt l'accueil, les catalogues, une fiche film, une fiche série, la recherche, puis le lecteur d'un film en MP4, d'un film en HLS et d'un épisode :

```bash
node tools/mock/smoke.browser.mjs http://localhost:3000
```

Il échoue sur une exception, une page sans image, une route TMDB non simulée, une vidéo qui n'avance pas ou un contrôle du lecteur sans effet (lecture, pause, progression). Le plein écran n'y est qu'indicatif : Chrome sans fenêtre le refuse toujours. `SMOKE_SHOTS=<dossier>` garde une capture par page. C'est aussi le scénario `pages` des tests de bout en bout.

## Code

| Fichier | Rôle |
|---|---|
| `vite.config.ts` | Config du dépôt plus le plugin |
| `plugin.mjs` | Variables fictives, réécriture des hôtes TMDB, réponses et flux HLS sous `/__mock/`, bandeau |
| `catalog.mjs` | Catalogue inventé (graine fixe) |
| `tmdb.mjs` | Réponses au format TMDB v3 |
| `images.mjs` | Images SVG |
| `realTmdb.mjs` | Vraies fiches et images TMDB, avec une clé |
| `server.mjs` | Mêmes données sans Vite, pour les télés |
| `mainApi.mjs` | API principale et proxy : liens vers la vidéo de test (MP4 ou HLS) |
| `watchparty.mjs` | Serveur watch party et routes relayées par Vite |
| `watchparty-bot.mjs` | Invité automatique |
| `media/` | Vidéo de test, en MP4 et en HLS |
| `smoke.browser.mjs` | Vérification sans fenêtre |
| `e2e/run.mjs` | Lanceur des tests de bout en bout |
| `e2e/lib.mjs` | Outils des scénarios : participants, salon, mesures |
| `e2e/slownet.mjs` | Réseau lent devant le site |
| `e2e/scenarios/` | Scénarios, un fichier par sujet |

Tests : `node --test "tools/mock/**/*.test.mjs"` (Node 21 ou plus).
