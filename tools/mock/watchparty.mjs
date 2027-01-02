// Watch party en données fictives : le vrai serveur (API/watchpartyAPI), lancé à
// côté de Vite. Vite lui relaie les routes du salon (vite.config.ts) : le site,
// le téléphone et la watch party partagent ainsi une seule adresse. Les salons
// restent en mémoire et disparaissent à l'arrêt.
import { spawn } from 'node:child_process';
import { copyFileSync, existsSync, mkdtempSync, rmSync, symlinkSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const repo = fileURLToPath(new URL('../../', import.meta.url));

export const WATCHPARTY_PORT = Number(process.env.MOCK_WATCHPARTY_PORT) || 25599;

// Dépendances du serveur : il n'a pas de package.json et la racine ne les a pas.
export const WATCHPARTY_DEPS = ['express', 'socket.io', 'cors', 'dotenv', 'uuid'];

export function findWatchpartyDeps(candidates = [
  process.env.WATCHPARTY_NODE_MODULES,
  path.join(repo, 'node_modules'),
  path.join(repo, 'API/Mainapi/node_modules'),
]) {
  return candidates.find((dir) => dir && WATCHPARTY_DEPS.every((name) => existsSync(path.join(dir, name)))) ?? null;
}

// Le salon appelle `${WATCHPARTY_API}/api/watchparty/…` et ouvre le socket
// `/watchparty` (transport `/socket.io`).
export function watchpartyProxy(port = WATCHPARTY_PORT) {
  const target = `http://127.0.0.1:${port}`;
  return {
    '/api/watchparty': { target },
    '/socket.io': { target, ws: true },
  };
}

// Rend la fonction d'arrêt. Le fichier est copié dans un dossier temporaire avec
// un lien vers les dépendances : il les y trouve, et sa sauvegarde des salons à
// l'arrêt n'écrit rien dans le dépôt.
export function startWatchparty({ port = WATCHPARTY_PORT, deps = findWatchpartyDeps(), log = console } = {}) {
  if (!deps) {
    log.warn(`[mock] watch party désactivée : ${WATCHPARTY_DEPS.join(', ')} introuvables (voir tools/mock/README.md).`);
    return () => {};
  }
  const dir = mkdtempSync(path.join(os.tmpdir(), 'movix-mock-watchparty-'));
  copyFileSync(path.join(repo, 'API/watchpartyAPI/watchparty.js'), path.join(dir, 'watchparty.js'));
  symlinkSync(deps, path.join(dir, 'node_modules'), 'junction');
  const child = spawn(process.execPath, ['watchparty.js'], {
    cwd: dir,
    // Derrière le proxy de Vite, tous les participants ont l'adresse 127.0.0.1.
    env: { ...process.env, WATCHPARTY_PORT: String(port), WATCHPARTY_MAX_ROOMS_PER_IP: '50' },
    stdio: ['ignore', 'inherit', 'inherit'],
  });
  const stop = () => {
    process.off('exit', stop);
    // SIGKILL : sur SIGTERM, le serveur sauvegarderait ses salons fictifs dans
    // le dossier qu'on supprime.
    child.kill('SIGKILL');
    rmSync(dir, { recursive: true, force: true });
  };
  process.on('exit', stop);
  return stop;
}
