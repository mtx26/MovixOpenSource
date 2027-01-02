# Tests de bout en bout

Vérifient la watch party et le lecteur dans de vrais navigateurs, sur les données fictives : un hôte et des invités, dont certains derrière un réseau lent. Une seule commande démarre le site, les réseaux lents et les navigateurs, lance les scénarios l'un après l'autre, affiche un tableau et arrête tout.

## Lancer

Dépendances : celles de la watch party et `playwright-core` (voir [`../README.md`](../README.md#watch-party)), plus un Chrome ou Edge installé (`BROWSER` sinon).

```bash
node tools/mock/e2e/run.mjs                 # tous les scénarios (une vingtaine de minutes)
node tools/mock/e2e/run.mjs synchro         # ceux dont le nom contient « synchro »
node tools/mock/e2e/run.mjs pause-perso-hls # un seul : son journal s'affiche en direct
node tools/mock/e2e/run.mjs --list          # liste, sans rien démarrer
```

Filtres utiles : `changement`, `synchro`, `fluide`, `hls`, `mp4`, `pause`, `democratie`, `decodeur`, `sauts`, `pages`.

Chaque lancement écrit ses journaux (`<scénario>.log`, `vite.log`) et ses captures dans un dossier temporaire `movix-e2e-…`, affiché à la fin. Code de sortie : 0 si tout passe, 1 si un scénario échoue, 2 si rien n'a pu tourner (Playwright, navigateur, dépendances, Vite).

| Option | Effet |
|---|---|
| `filtre…` | Scénarios dont le nom contient l'un des mots. Tous par défaut |
| `--list` | Nom et description de chaque scénario, sans rien démarrer |
| `--site <url>` | Site fictif déjà lancé : Vite n'est pas démarré. Plus rapide si son lecteur est déjà compilé |
| `--port <n>` | Site sur `n`, réseaux lents sur `n+2` et `n+3`. Sinon des ports libres |
| `--verbose` | Journal des scénarios dans le terminal (d'office pour un seul scénario) |
| `--trace` | Échanges avec le worker de synchro et écritures de `currentTime`, avec leur pile d'appels |
| `--diag` | `readyState` et secondes en mémoire dans chaque mesure |
| `--console <regex>` | Lignes de la console des pages qui correspondent, dans le journal |

Variables : `BROWSER` (chemin du navigateur), `WATCHPARTY_NODE_MODULES`, `E2E_OUT` (dossier de sortie imposé).

## Scénarios

`run.mjs --list` donne le nom et ce que vérifie chaque scénario. Ils sont rangés par fichier dans [`scenarios/`](scenarios) :

| Fichier | Sujet |
|---|---|
| `content-change.mjs` | Changement de contenu : épisode suivant (MP4) puis film HLS, hôte sur ordinateur ou iPhone |
| `gestures.mjs` | Pause perso et « Rejoindre », démocratie (arrivée, gestes signés, geste croisé), tableau des écarts |
| `modes.mjs` | Synchro et Fluide avec deux invités sur réseau lent |
| `player.mjs` | Lecteur HLS sous contrainte : nouveau décodeur, sauts répétés |
| `pages.mjs` | Tour des pages au format iPhone ([`smoke.browser.mjs`](../smoke.browser.mjs)) |

## Réseaux

| Réseau | Participant | Latence par trajet | Débit par réponse |
|---|---|---|---|
| `fast` | Hôte | aucune | illimité |
| `slow` | Paul | 300 à 500 ms | 400 kbit/s |
| `slower` | Marie | 200 à 350 ms | 100 kbit/s |

Seules la vidéo et la watch party (Socket.IO, HTTP et WebSocket) sont ralenties ; le code du site passe vite. Le même proxy sert à la main, par exemple pour un téléphone sur un mauvais réseau :

```bash
node tools/mock/e2e/slownet.mjs 3002 3000 300 200 400   # port, site, latence, gigue (ms), kbit/s
```

## Ajouter un scénario

Un fichier dans `scenarios/`, qui exporte par défaut un scénario ou un tableau de scénarios (variantes MP4 et HLS avec `bothFormats()`).

| Champ | Rôle |
|---|---|
| `name` | Unique, minuscules, chiffres et tirets : c'est la clé des filtres |
| `description` | Une ligne : ce qui est vérifié |
| `run(ctx)` | Asynchrone. Échoue par `ctx.check(false, …)`, une exception, ou une exception JS dans une page |
| `timeout` | Facultatif, en ms (8 min par défaut) |

| `ctx` | Rôle |
|---|---|
| `participant(name, { net, device, init })` | Navigateur à part : `net` `fast`, `slow` ou `slower`, `device` `desktop` ou `iphone`, `init` script posé avant la page |
| `check(ok, label)` | Note OK ou ÉCHEC, rend `ok` ; le scénario continue |
| `note(text)` | Mesure affichée dans le tableau |
| `log(who, text, at?)` | Ligne du journal, datée de `at` si donné |
| `urls`, `site` | `{ fast, slow, slower }` ; `site` vaut `urls.fast` |
| `options` | `{ trace, diag, console }` |
| `out` | Dossier des journaux et captures |
| `signal` | Annulé à la fin du scénario, délai dépassé compris |

Le reste vient de [`lib.mjs`](lib.mjs) : `createRoom`, `joinRoom`, `hostAndGuest`, `setMode`, `setControl`, `openSettings`, `positions`, `settled`, `sampler`, `until`, `tracker`, `analyse`, `chat`, `socketFrames`, `runNode`.

- Un participant a `name`, `page` (la page Playwright, pour tout le reste), `play()`, `pause()`, `seek(s)`, `position()`, `ready()`, `text()`, `log(text)`, `press(locator)`, `pressControl(locator)` et `showControls()`.
- `createRoom(host, options)` : `movie` (`1001` MP4, `1002` HLS), `path` (page de départ, à la place de `movie`), `mode` (`'fluide'` ou `'synchro'`), `control` (`'host'` ou `'democratic'`), `paused` (`true` par défaut), `toStart` (revenir à 0). `hostAndGuest(host, guest, options)` y ajoute l'arrivée de l'invité, vidéo prête et horloge calée.

```js
// scenarios/host-pause.mjs
import { hostAndGuest, settled, sleep } from '../lib.mjs';

// Vidéos en pause : aucun décalage de mesure, la même image est attendue.
const SAME_FRAME = 0.1;

export default {
  name: 'pause-hote-synchro',
  description: 'Synchro : la pause de l’hôte arrête Paul (réseau lent) sur la même image',
  async run(ctx) {
    const host = await ctx.participant('Hôte');
    const paul = await ctx.participant('Paul', { net: 'slow' });
    await hostAndGuest(host, paul, { movie: 1002, mode: 'synchro' });
    await host.play();
    await sleep(8000); // fenêtre de lecture voulue
    await host.pause();
    const stopped = ([h, p]) => h && p && h.paused && p.paused && Math.abs(h.t - p.t) < SAME_FRAME;
    const all = await settled([host, paul], stopped);
    ctx.check(stopped(all), `même image (hôte ${all[0]?.t} s, Paul ${all[1]?.t} s)`);
  },
};
```

Règles :

- Attendre une condition (`until`, `settled`) plutôt qu'un délai fixe ; garder `sleep` pour les fenêtres d'observation voulues.
- Chaque tolérance est une constante, avec un commentaire qui la relie au comportement documenté.
- Un outil va dans `lib.mjs` seulement quand deux scénarios s'en servent.
- `node --test "tools/mock/**/*.test.mjs"` vérifie le contrat de chaque scénario.
