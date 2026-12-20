// Proxy « mauvais réseau » devant le serveur de test : seuls la vidéo et le salon
// (Socket.IO, en HTTP comme en WebSocket) sont ralentis ; le code du site passe vite.
//   node badnet.mjs <port d'écoute> <port cible> <latence aller ms> <gigue ms> <débit kbit/s>
import http from 'node:http';
import net from 'node:net';

const [PORT, TARGET, LAT, JITTER, KBPS] = process.argv.slice(2).map(Number);
const slow = (url) => url.includes('/tools/mock/media/') || url.startsWith('/__mock/hls/') || url.startsWith('/socket.io');
const bytesPerMs = KBPS ? (KBPS * 1000) / 8 / 1000 : Infinity;
const delay = () => LAT + Math.random() * JITTER;

// Remet les morceaux dans l'ordre, chacun après la latence (et la gigue) du trajet.
function delayedWriter(target) {
  let lastAt = 0;
  return (chunk) => {
    const at = Math.max(lastAt, Date.now() + delay());
    lastAt = at;
    setTimeout(() => { if (!target.destroyed) target.write(chunk); }, at - Date.now());
  };
}

const server = http.createServer((req, res) => {
  const isSlow = slow(req.url);
  const forward = () => {
    const upstream = http.request({ host: '127.0.0.1', port: TARGET, path: req.url, method: req.method, headers: req.headers }, (answer) => {
      // Trajet retour : la réponse attend elle aussi la latence (aller et retour symétriques).
      if (isSlow) { answer.pause(); setTimeout(() => respond(answer), delay()); } else respond(answer);
    });
    const respond = (answer) => {
      res.writeHead(answer.statusCode, answer.headers);
      if (!isSlow || bytesPerMs === Infinity) return answer.pipe(res);
      // Débit limité par réponse ; une requête abandonnée (saut dans la vidéo) libère tout de suite le lien.
      let freeAt = Date.now();
      const timers = new Set();
      res.on('close', () => { timers.forEach(clearTimeout); answer.destroy(); });
      answer.on('data', (chunk) => {
        freeAt = Math.max(freeAt, Date.now()) + chunk.length / bytesPerMs;
        const timer = setTimeout(() => { timers.delete(timer); res.write(chunk); }, freeAt - Date.now());
        timers.add(timer);
      });
      answer.on('end', () => { const timer = setTimeout(() => res.end(), Math.max(0, freeAt - Date.now())); timers.add(timer); });
      answer.resume();
    };
    upstream.on('error', () => res.destroy());
    req.pipe(upstream);
  };
  // Trajet aller.
  if (isSlow) setTimeout(forward, delay()); else forward();
});

server.on('upgrade', (req, socket, head) => {
  const upstream = net.connect(TARGET, '127.0.0.1', () => {
    upstream.write(`${req.method} ${req.url} HTTP/1.1\r\n${Object.entries(req.headers).map(([k, v]) => `${k}: ${v}`).join('\r\n')}\r\n\r\n`);
    if (head.length) upstream.write(head);
    if (slow(req.url)) {
      socket.on('data', delayedWriter(upstream));
      upstream.on('data', delayedWriter(socket));
    } else {
      socket.pipe(upstream);
      upstream.pipe(socket);
    }
  });
  const close = () => { socket.destroy(); upstream.destroy(); };
  socket.on('error', close); upstream.on('error', close); socket.on('close', close); upstream.on('close', close);
});

server.listen(PORT, () => console.log(`mauvais réseau sur :${PORT} -> :${TARGET} (latence ${LAT} ms, gigue ${JITTER} ms, ${KBPS || '∞'} kbit/s)`));
