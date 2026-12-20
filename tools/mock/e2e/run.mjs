// Lance les scénarios de bout en bout sur les données fictives : site Vite, deux
// réseaux lents, préchauffage du lecteur, puis chaque scénario dans son propre
// navigateur, l'un après l'autre. Mode d'emploi : tools/mock/e2e/README.md.
import { spawn } from 'node:child_process';
import { appendFileSync, closeSync, existsSync, mkdirSync, mkdtempSync, openSync, readFileSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { parseArgs } from 'node:util';
import { findWatchpartyDeps } from '../watchparty.mjs';
import { formatWorker, freePort, launchBrowser, loadPlaywright, loadScenarios, openParticipant, REPO, sleep, tracker } from './lib.mjs';
import { startSlowNet } from './slownet.mjs';

const USAGE = 'node tools/mock/e2e/run.mjs [filtre…] [--site <url>] [--port <n>] [--list] [--verbose] [--trace] [--diag] [--console <regex>]';
const INSTALL = 'npm install --no-save express socket.io cors dotenv playwright-core (voir tools/mock/README.md)';
// Latence de chaque trajet (plus une gigue de 0 à `jitter`) et débit par réponse.
const NETS = {
  slow: { latency: 300, jitter: 200, kbps: 400 },
  slower: { latency: 200, jitter: 150, kbps: 100 },
};
const DEFAULT_TIMEOUT = 8 * 60_000;

const duration = (ms) => {
  const seconds = Math.round(ms / 1000);
  return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`;
};
const describeNet = ({ latency, jitter, kbps }) => `${latency}–${latency + jitter} ms, ${kbps} kbit/s`;

let opts;
let filters;
try {
  ({ values: opts, positionals: filters } = parseArgs({
    allowPositionals: true,
    options: {
      site: { type: 'string' },
      port: { type: 'string' },
      list: { type: 'boolean' },
      verbose: { type: 'boolean' },
      trace: { type: 'boolean' },
      diag: { type: 'boolean' },
      console: { type: 'string' },
      help: { type: 'boolean', short: 'h' },
    },
  }));
  if (opts.port !== undefined && !/^\d+$/.test(opts.port)) throw new Error(`--port ${opts.port} : nombre attendu`);
  if (opts.console !== undefined) opts.console = new RegExp(opts.console);
} catch (error) {
  console.error(`${error.message}\n${USAGE}`);
  process.exit(2);
}
if (opts.help) {
  console.log(`${USAGE}\nMode d'emploi : tools/mock/e2e/README.md`);
  process.exit(0);
}

let scenarios;
try {
  scenarios = await loadScenarios();
} catch (error) {
  console.error(`Scénario invalide : ${error.message}`);
  process.exit(2);
}
const chosen = filters.length ? scenarios.filter((s) => filters.some((word) => s.name.includes(word))) : scenarios;
if (opts.list) {
  const width = Math.max(0, ...chosen.map((s) => s.name.length));
  for (const s of chosen) console.log(`${s.name.padEnd(width)}  ${s.description}`);
  process.exit(0);
}
if (!chosen.length) {
  console.error(`Aucun scénario ne correspond à « ${filters.join(' ')} » (liste : --list).`);
  process.exit(2);
}

// ——— Vérifications préalables ———
const viteJs = path.join(REPO, 'node_modules/vite/bin/vite.js');
const missing = [
  !loadPlaywright() && `Playwright introuvable : ${INSTALL}.`,
  !opts.site && !existsSync(viteJs) && 'Vite introuvable : npm install à la racine du dépôt.',
  !opts.site && !findWatchpartyDeps() && `Dépendances du serveur watch party introuvables : ${INSTALL}, ou WATCHPARTY_NODE_MODULES.`,
].filter(Boolean);
if (missing.length) {
  console.error(missing.join('\n'));
  process.exit(2);
}
const out = process.env.E2E_OUT ? path.resolve(process.env.E2E_OUT) : mkdtempSync(path.join(os.tmpdir(), 'movix-e2e-'));
mkdirSync(out, { recursive: true });
const basePort = opts.port ? Number(opts.port) : 0;

// ——— Arrêt : scénario en cours, navigateur, proxys, puis Vite, toujours par leurs poignées ———
let vite = null;
let browser = null;
const proxies = [];
let scenarioController = null;
let stopping = null;
const viteRunning = () => vite && vite.exitCode === null && vite.signalCode === null;

function stop() {
  stopping ??= (async () => {
    scenarioController?.abort();
    await browser?.close().catch(() => {});
    await Promise.all(proxies.map((proxy) => proxy.close()));
    if (!viteRunning()) return;
    const exited = new Promise((resolve) => vite.once('exit', resolve));
    // Sur SIGTERM, Vite ferme le site et la watch party ; SIGKILL s'il traîne.
    vite.kill('SIGTERM');
    const kill = setTimeout(() => vite.kill('SIGKILL'), 10_000);
    await exited;
    clearTimeout(kill);
  })();
  return stopping;
}
async function abort(message) {
  console.error(message);
  await stop();
  process.exit(2);
}
for (const signal of ['SIGINT', 'SIGTERM', 'SIGHUP']) {
  process.on(signal, () => {
    console.error(`\n${signal} : arrêt…`);
    stop().finally(() => process.exit(130));
  });
}
// Dernier recours (exception du lanceur) : SIGTERM laisse Vite arrêter la watch party.
process.on('exit', () => { if (viteRunning()) vite.kill('SIGTERM'); });

// ——— Site ———
async function startSite() {
  const port = basePort || await freePort();
  const watchpartyPort = await freePort();
  const log = path.join(out, 'vite.log');
  const fd = openSync(log, 'a');
  // Vite s'arrête quand son entrée se ferme (sauf CI=true), à condition de la lire :
  // --import la lui fait lire. Le tube se ferme aussi quand le lanceur meurt sans
  // rien arrêter (kill -9, mémoire épuisée) : Vite ne garde pas le port.
  vite = spawn(process.execPath, ['--import', 'data:text/javascript,process.stdin.resume()', viteJs, '--config', 'tools/mock/vite.config.ts', '--port', String(port), '--strictPort'], {
    cwd: REPO,
    env: { ...process.env, PORT: String(port), MOCK_WATCHPARTY_PORT: String(watchpartyPort) },
    stdio: ['pipe', fd, fd],
    // Groupe à part : Ctrl-C n'atteint que le lanceur, qui arrête Vite proprement.
    detached: process.platform !== 'win32',
  });
  closeSync(fd);
  const site = `http://localhost:${port}`;
  console.log(`site : ${site} (watch party sur le port ${watchpartyPort}, journal ${log})`);
  const answers = async (route) => (await fetch(site + route, { signal: AbortSignal.timeout(10_000) }).catch(() => null))?.status === 200;
  const deadline = Date.now() + 120_000;
  while (!(await answers('/') && await answers('/api/watchparty/public'))) {
    if (!viteRunning() || Date.now() > deadline) {
      const tail = readFileSync(log, 'utf8').trim().split('\n').slice(-15).join('\n');
      await abort(`Le site ne répond pas${viteRunning() ? ' après 120 s' : ` (Vite arrêté, code ${vite.exitCode})`} :\n${tail}`);
    }
    await sleep(500);
  }
  return site;
}

// La première compilation du lecteur dure plus d'une minute : sans préchauffage,
// elle mangerait les délais du premier scénario.
async function warmUp(site) {
  const started = Date.now();
  process.stdout.write('préchauffage du lecteur… ');
  try {
    browser = await launchBrowser();
    const page = await browser.newPage();
    await page.goto(`${site}/watch/movie/1002`, { timeout: 120_000 });
    await page.waitForFunction(() => (document.querySelector('video')?.readyState ?? 0) >= 2, null, { timeout: 120_000 });
  } catch (error) {
    await abort(`\nPréchauffage impossible : ${error.message.split('\n')[0]}`);
  }
  await browser.close();
  browser = null;
  console.log(`${Math.round((Date.now() - started) / 1000)} s`);
}

// ——— Scénario ———
async function runScenario(scenario, urls, verbose) {
  const started = Date.now();
  const logFile = path.join(out, `${scenario.name}.log`);
  const result = { name: scenario.name, checks: 0, passed: 0, failures: [], notes: [], error: null };
  const people = [];
  const controller = new AbortController();
  scenarioController = controller;
  const ctx = {
    urls,
    site: urls.fast,
    out,
    options: { trace: Boolean(opts.trace), diag: Boolean(opts.diag), console: opts.console },
    signal: controller.signal,
    log(who, text, at = Date.now()) {
      const line = `${((at - started) / 1000).toFixed(1).padStart(6)}s [${who}] ${text}`;
      appendFileSync(logFile, `${line}\n`);
      if (verbose) console.log(line);
    },
    check(ok, label) {
      result.checks += 1;
      if (ok) result.passed += 1;
      else result.failures.push(label);
      ctx.log(ok ? 'OK' : 'ÉCHEC', label);
      return Boolean(ok);
    },
    note(text) {
      result.notes.push(text);
      ctx.log('note', text);
    },
    async participant(name, options) {
      const p = await openParticipant(ctx, browser, name, options);
      people.push(p);
      return p;
    },
  };
  if (verbose) console.log(`▶ ${scenario.name}`);
  else process.stdout.write(`▶ ${scenario.name} … `);
  const limit = scenario.timeout ?? DEFAULT_TIMEOUT;
  let timer;
  try {
    browser = await launchBrowser();
    const run = Promise.resolve().then(() => scenario.run(ctx));
    // Après un dépassement, le scénario finit d'échouer en arrière-plan à la fermeture du navigateur.
    run.catch(() => {});
    await Promise.race([run, new Promise((_, reject) => {
      timer = setTimeout(() => reject(new Error(`délai dépassé (${duration(limit)})`)), limit);
    })]);
  } catch (error) {
    result.error = String(error?.message ?? error).split('\n')[0];
    ctx.log('ÉCHEC', `exception : ${error?.stack ?? error}`);
  } finally {
    clearTimeout(timer);
    controller.abort();
  }
  if (opts.trace) {
    for (const p of people) {
      const data = await tracker(p).catch(() => null);
      for (const entry of data?.worker ?? []) ctx.log(p.name, `${entry.in ? '→' : '←'} ${formatWorker(entry)}`, entry.at);
      for (const set of data?.sets ?? []) ctx.log(p.name, `${set.from} → ${set.to} : ${set.stack}`, set.at);
    }
  }
  result.ok = !result.error && result.failures.length === 0;
  if (!result.ok) {
    for (const p of people) await p.page.screenshot({ path: path.join(out, `${scenario.name}-${p.name}.png`) }).catch(() => {});
  }
  await browser?.close().catch(() => {});
  browser = null;
  result.ms = Date.now() - started;
  console.log(`${verbose ? `▶ ${scenario.name} … ` : ''}${result.ok ? 'OK' : 'ÉCHEC'} ${duration(result.ms)}`);
  return result;
}

function printTable(results) {
  const rows = [
    ['Scénario', 'Résultat', 'Durée', 'Contrôles', 'Note / premier échec'],
    ...results.map((r) => [r.name, r.ok ? 'OK' : 'ÉCHEC', duration(r.ms), `${r.passed}/${r.checks}`, r.ok ? r.notes.join(' · ') : (r.failures[0] ?? r.error)]),
  ];
  const widths = rows[0].map((_, column) => Math.max(...rows.map((row) => row[column].length)));
  console.log(`\n${rows.map((row) => row.map((cell, column) => (column === row.length - 1 ? cell : cell.padEnd(widths[column]))).join('  ')).join('\n')}`);
}

// ——— Déroulé ———
const site = opts.site ? opts.site.replace(/\/$/, '') : await startSite();
if (opts.site) console.log(`site : ${site} (déjà lancé)`);
const nets = {};
for (const [index, name] of ['slow', 'slower'].entries()) {
  const proxy = await startSlowNet({ port: basePort ? basePort + 2 + index : 0, target: site, ...NETS[name] })
    .catch((error) => abort(`Réseau lent impossible : ${error.message}`));
  proxies.push(proxy);
  nets[name] = proxy.url;
}
console.log(`réseaux lents : ${nets.slow} (${describeNet(NETS.slow)}) · ${nets.slower} (${describeNet(NETS.slower)})`);
await warmUp(site);

const urls = { fast: site, ...nets };
const verbose = Boolean(opts.verbose) || chosen.length === 1;
const results = [];
// L'un après l'autre : la machine est souvent chargée, les mesures en dépendent.
for (const scenario of chosen) {
  if (stopping) break;
  results.push(await runScenario(scenario, urls, verbose));
}
printTable(results);
console.log(`\nJournaux et captures : ${out}`);
await stop();
process.exit(results.every((r) => r.ok) ? 0 : 1);
