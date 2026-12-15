// Invité automatique : rejoint un salon comme le site (code, puis Socket.IO) et
// affiche ce qu'un invité reçoit : contenu, hôte, participants, lecture et
// pause, messages. Sert de second participant pour tester une watch party seul,
// sur ce serveur de test comme sur un site Movix.
//   node tools/mock/watchparty-bot.mjs <lien d'invitation | code> [adresse du site]
//     [--api <adresse de l'API watch party>] [--pseudo Bot] [--minutes 30]
import { io } from 'socket.io-client';

const args = process.argv.slice(2);
const option = (name, fallback) => {
  const index = args.indexOf(`--${name}`);
  return index === -1 ? fallback : args.splice(index, 2)[1];
};
const nickname = option('pseudo', 'Bot');
const minutes = Number(option('minutes', '30'));
const apiOption = option('api', null);
const [target, address = 'http://localhost:3000'] = args;
if (!target) {
  console.error('Usage : node tools/mock/watchparty-bot.mjs <lien d\'invitation | code> [adresse du site] [--api <adresse>] [--pseudo Bot] [--minutes 30]');
  process.exit(2);
}
const link = /^https?:\/\//.test(target) ? new URL(target) : null;
const code = (link ? link.pathname.split('/').filter(Boolean).pop() : target).toUpperCase();
// Le serveur de test relaie l'API sur l'adresse du site ; ailleurs, la donner avec --api.
const api = (apiOption || (link ? link.origin : address)).replace(/\/$/, '');
const log = (...parts) => console.log(new Date().toLocaleTimeString('fr-FR'), ...parts);

const response = await fetch(`${api}/api/watchparty/join`, {
  method: 'POST',
  headers: { 'Content-Type': 'application/json' },
  body: JSON.stringify({ roomCode: code, nickname }),
}).catch((error) => ({ ok: false, statusText: error.message, json: async () => ({}) }));
const joined = await response.json().catch(() => ({}));
if (!response.ok || !joined.token) {
  console.error(`Impossible de rejoindre ${code} sur ${api} : ${joined.message || response.statusText}`);
  process.exit(1);
}

const socket = io(`${api}/watchparty`, {
  query: { roomId: joined.roomId, token: joined.token, nickname: joined.nickname },
});
const joinedAt = Date.now();
let content = '';
let isHost = null;
let participants = null;
let playing = null;
let expected = null;

const describe = (media) => {
  if (!media) return 'aucun';
  const episode = media.mediaType === 'tv' && media.episodeNumber ? ` S${media.seasonNumber}E${media.episodeNumber}` : '';
  return `${media.title}${episode}`;
};
const showContent = (media, prefix) => {
  const text = describe(media);
  if (text !== content) log(`${prefix} : ${text}`);
  content = text;
};

socket.on('connect', () => log(`« ${joined.nickname} » connecté au salon ${code} (${api}) pour ${minutes} min ; Ctrl+C pour quitter.`));
socket.on('disconnect', (reason) => log('déconnecté :', reason));
socket.on('connect_error', (error) => log('connexion refusée :', error.message));
socket.on('error', (error) => log('erreur du salon :', error?.message || error));
socket.on('room:info', (info) => {
  showContent(info.media, 'contenu');
  const host = info.hostId === socket.id;
  if (host !== isHost) log(host ? 'le bot est hôte' : 'le bot est invité');
  isHost = host;
});
socket.on('media:updated', (media) => showContent(media, 'nouveau contenu'));
socket.on('room:participants', (list) => {
  if (list.length !== participants) log(`participants : ${list.map((p) => p.nickname + (p.isHost ? ' (hôte)' : '')).join(', ')}`);
  participants = list.length;
});
// L'historique renvoyé à l'arrivée répète les messages déjà diffusés.
const seenMessages = new Set();
socket.on('room:chat', (message) => {
  if (!message?.text || seenMessages.has(message.id)) return;
  seenMessages.add(message.id);
  log(`${message.timestamp < joinedAt ? '(avant) ' : ''}chat ${message.senderNickname} : ${message.text}`);
});
// Lecture : chaque lecture ou pause, et les sauts de plus de 3 s par rapport
// à la position attendue (la position de l'hôte arrive en continu).
socket.on('playback:state', (state) => {
  if (!state || typeof state.position !== 'number') return;
  const now = Date.now();
  const predicted = expected && (expected.playing ? expected.position + (now - expected.at) / 1000 : expected.position);
  if (state.isPlaying !== playing) log(`${state.isPlaying ? 'lecture' : 'pause'} à ${state.position.toFixed(1)} s`);
  else if (predicted !== null && Math.abs(state.position - predicted) > 3) log(`saut à ${state.position.toFixed(1)} s (attendu ${predicted.toFixed(1)} s)`);
  playing = state.isPlaying;
  expected = { position: state.position, playing: state.isPlaying, at: now };
});

const stop = () => {
  socket.disconnect();
  process.exit(0);
};
process.on('SIGINT', stop);
process.on('SIGTERM', stop);
setTimeout(stop, minutes * 60_000);
