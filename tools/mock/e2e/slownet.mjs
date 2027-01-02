// Réseau lent devant le site fictif : seuls la vidéo et le salon (Socket.IO, en
// HTTP comme en WebSocket) sont ralentis ; le code du site passe vite.
// À la main, par exemple pour un téléphone sur un mauvais réseau :
//   node tools/mock/e2e/slownet.mjs <port> <port ou adresse du site> <latence ms> <gigue ms> <kbit/s>
import http from 'node:http';
import net from 'node:net';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const isSlow = (url) => url.includes('/tools/mock/media/') || url.startsWith('/__mock/hls/') || url.startsWith('/socket.io');
const later = (fn, at) => setTimeout(fn, Math.max(0, at - Date.now()));

export function startSlowNet({ port = 0, target, latency = 0, jitter = 0, kbps = 0 }) {
  const upstreamUrl = new URL(target);
  const host = upstreamUrl.hostname;
  const upstreamPort = Number(upstreamUrl.port) || 80;
  const bytesPerMs = kbps ? kbps / 8 : Infinity;
  const delay = () => latency + Math.random() * jitter;
  const tunnels = new Set();

  // Remet les morceaux dans l'ordre, chacun après la latence (et la gigue) du trajet.
  function delayedWriter(to) {
    let lastAt = 0;
    return (chunk) => {
      lastAt = Math.max(lastAt, Date.now() + delay());
      later(() => { if (!to.destroyed) to.write(chunk); }, lastAt);
    };
  }

  const server = http.createServer((req, res) => {
    const slow = isSlow(req.url);
    const respond = (answer) => {
      res.writeHead(answer.statusCode, answer.headers);
      if (!slow || bytesPerMs === Infinity) return answer.pipe(res);
      // Débit limité par réponse ; une requête abandonnée (saut dans la vidéo) libère tout de suite le lien.
      let freeAt = Date.now();
      const timers = new Set();
      res.on('close', () => { timers.forEach(clearTimeout); answer.destroy(); });
      answer.on('data', (chunk) => {
        freeAt = Math.max(freeAt, Date.now()) + chunk.length / bytesPerMs;
        const timer = later(() => { timers.delete(timer); res.write(chunk); }, freeAt);
        timers.add(timer);
      });
      answer.on('end', () => timers.add(later(() => res.end(), freeAt)));
      answer.resume();
    };
    const forward = () => {
      const upstream = http.request({ host, port: upstreamPort, path: req.url, method: req.method, headers: req.headers }, (answer) => {
        answer.on('error', () => res.destroy());
        // Trajet retour : la réponse attend elle aussi la latence (aller et retour symétriques).
        if (slow) { answer.pause(); setTimeout(() => respond(answer), delay()); } else respond(answer);
      });
      upstream.on('error', () => res.destroy());
      req.on('error', () => upstream.destroy());
      req.pipe(upstream);
    };
    // Trajet aller.
    if (slow) setTimeout(forward, delay()); else forward();
  });

  server.on('upgrade', (req, socket, head) => {
    const upstream = net.connect(upstreamPort, host, () => {
      upstream.write(`${req.method} ${req.url} HTTP/1.1\r\n${Object.entries(req.headers).map(([k, v]) => `${k}: ${v}`).join('\r\n')}\r\n\r\n`);
      if (head.length) upstream.write(head);
      if (isSlow(req.url)) {
        socket.on('data', delayedWriter(upstream));
        upstream.on('data', delayedWriter(socket));
      } else {
        socket.pipe(upstream);
        upstream.pipe(socket);
      }
    });
    const close = () => {
      socket.destroy();
      upstream.destroy();
      tunnels.delete(socket);
      tunnels.delete(upstream);
    };
    for (const end of [socket, upstream]) {
      tunnels.add(end);
      end.on('error', close);
      end.on('close', close);
    }
  });

  const close = () => new Promise((resolve) => {
    // Les WebSocket ne sont plus suivies par le serveur HTTP : on les coupe à part.
    for (const end of tunnels) end.destroy();
    server.closeAllConnections();
    server.close(() => resolve());
  });
  return new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(port, () => {
      const { port: listening } = server.address();
      resolve({ url: `http://localhost:${listening}`, port: listening, close });
    });
  });
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [port, target, latency, jitter, kbps] = process.argv.slice(2);
  const { url } = await startSlowNet({ port: Number(port), target: /^\d+$/.test(target) ? `http://127.0.0.1:${target}` : target, latency: Number(latency), jitter: Number(jitter), kbps: Number(kbps) });
  console.log(`réseau lent sur ${url} -> ${target} (${latency}–${Number(latency) + Number(jitter)} ms par trajet, ${Number(kbps) || '∞'} kbit/s)`);
}
