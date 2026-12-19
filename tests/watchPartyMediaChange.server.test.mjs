import assert from 'node:assert/strict';
import test from 'node:test';
import { io } from 'socket.io-client';
import { FILM, connect, openRoom, post, skip, sleep, startServer, waitFor } from './helpers/watchpartyServer.mjs';

// Vrai serveur watch party, données fictives, un hôte et un invité simulés.

const GRACE_MS = 400;
const GRACE_ENV = { WATCHPARTY_HOST_AWAY_GRACE_MS: String(GRACE_MS) };
const EPISODE_2 = {
  src: 'https://cdn.test/serie-s1e2.m3u8',
  title: 'Série - S01E02',
  mediaType: 'tv',
  mediaId: '200',
  seasonNumber: 1,
  episodeNumber: 2,
  nightflixSources: [{ src: 'https://cdn.test/serie-s1e2.m3u8', label: 'VF' }],
};

// Participant de plus dans une room ouverte.
async function joinAnother(t, { base, roomId, roomCode }, nickname) {
  const { token } = await post(base, 'join', { roomCode, nickname });
  return { token, socket: await connect(t, base, roomId, token, nickname) };
}

test('un nouveau contenu envoyé avec ses sources arrive chez l’invité', { skip }, async (t) => {
  const { host, guest } = await openRoom(t, { env: GRACE_ENV });

  const updated = waitFor(guest, 'media:updated');
  const playback = waitFor(guest, 'playback:state');
  host.emit('media:change', EPISODE_2);

  const media = await updated;
  assert.equal(media.title, 'Série - S01E02');
  assert.equal(media.src, EPISODE_2.src);
  assert.equal(media.seasonNumber, 1);
  assert.equal(media.episodeNumber, 2);
  assert.equal(media.nightflixSources[0].src, EPISODE_2.src);
  assert.deepEqual(await playback.then(({ isPlaying, position }) => ({ isPlaying, position })), { isPlaying: false, position: 0 });
  assert.equal(media.isAnime, false);

  // Le drapeau anime passe, mais seulement s'il vaut vraiment `true`.
  for (const [isAnime, expected] of [[true, true], ['oui', false]]) {
    const next = waitFor(guest, 'media:updated');
    host.emit('media:change', { ...EPISODE_2, isAnime });
    assert.equal((await next).isAnime, expected);
  }
});

test('l’hôte parti choisir le contenu garde sa place, puis l’envoie à son retour', { skip }, async (t) => {
  const { base, roomId, hostToken, host, guest } = await openRoom(t, { env: GRACE_ENV });
  const promotions = [];
  guest.on('room:info', (info) => { if (info.hostId === guest.id) promotions.push(info); });
  const chat = [];
  guest.on('room:chat', (message) => chat.push(message.text));

  await host.timeout(2000).emitWithAck('media:preparing');
  host.disconnect();
  await sleep(GRACE_MS / 2);
  assert.equal(promotions.length, 0, 'l’invité ne doit pas devenir hôte pendant le délai');

  const roster = waitFor(guest, 'room:participants', (list) => list.length === 2);
  const back = await connect(t, base, roomId, hostToken, 'Hôte');
  assert.deepEqual((await roster).filter((p) => p.isHost).map((p) => p.id), [back.id]);
  await sleep(GRACE_MS);
  assert.equal(promotions.length, 0, 'le délai écoulé ne doit pas promouvoir l’invité une fois l’hôte revenu');

  const updated = waitFor(guest, 'media:updated');
  back.emit('media:change', EPISODE_2);
  assert.equal((await updated).title, 'Série - S01E02');
  // Sa place était gardée : le salon voit le choix en cours, pas un départ suivi d'une arrivée.
  const choosing = 'L\'hôte choisit le prochain contenu…';
  assert.deepEqual(chat.slice(chat.indexOf(choosing)), [choosing]);
});

test('sans retour de l’hôte, la place revient à l’invité après le délai', { skip }, async (t) => {
  const { base, roomId, hostToken, host, guest } = await openRoom(t, { env: GRACE_ENV });

  // Mesuré avant l'envoi : le serveur fixe l'échéance après l'avoir reçu.
  const askedAt = Date.now();
  await host.timeout(2000).emitWithAck('media:preparing');
  host.disconnect();
  await waitFor(guest, 'room:info', (info) => info.hostId === guest.id, GRACE_MS + 2000);
  assert.ok(Date.now() - askedAt >= GRACE_MS, 'promotion avant la fin du délai');

  // L'hôte qui revient reprend la main : un seul participant reste marqué hôte.
  const roster = waitFor(guest, 'room:participants', (list) => list.length === 2);
  const back = await connect(t, base, roomId, hostToken, 'Hôte');
  const list = await roster;
  assert.deepEqual(list.filter((p) => p.isHost).map((p) => p.id), [back.id]);
});

test('une fois le contenu envoyé, un départ de l’hôte promeut l’invité sans attendre', { skip }, async (t) => {
  const { host, guest } = await openRoom(t, { env: GRACE_ENV });

  await host.timeout(2000).emitWithAck('media:preparing');
  const updated = waitFor(guest, 'media:updated');
  host.emit('media:change', EPISODE_2);
  await updated;
  host.disconnect();
  await waitFor(guest, 'room:info', (info) => info.hostId === guest.id, GRACE_MS / 2);
});

test('seul l’hôte réserve sa place ou change le contenu, et le serveur lui répond', { skip }, async (t) => {
  const { host, guest } = await openRoom(t, { env: GRACE_ENV });
  await assert.rejects(guest.timeout(300).emitWithAck('media:preparing'));
  assert.equal(await host.timeout(2000).emitWithAck('media:change', EPISODE_2), true);
  assert.equal(await guest.timeout(2000).emitWithAck('media:change', FILM), false);
  assert.equal(await host.timeout(2000).emitWithAck('media:change', { title: 'sans source' }), false);
});

test('un invité promu parti choisir garde sa place et envoie le contenu', { skip }, async (t) => {
  const room = await openRoom(t, { env: GRACE_ENV });
  const { base, roomId, guestToken, host, guest } = room;
  const witness = (await joinAnother(t, room, 'Témoin')).socket;
  const promoted = waitFor(witness, 'room:info', (info) => info.hostId === guest.id);
  host.disconnect();
  await promoted;

  const promotions = [];
  witness.on('room:info', (info) => { if (info.hostId === witness.id) promotions.push(info); });
  await guest.timeout(2000).emitWithAck('media:preparing');
  guest.disconnect();
  await sleep(GRACE_MS / 4);

  // De retour avec son propre token (pas celui de l'hôte d'origine) : sa place l'attendait.
  const roster = waitFor(witness, 'room:participants', (list) => list.length === 2);
  const back = await connect(t, base, roomId, guestToken, 'Invité');
  assert.deepEqual((await roster).filter((p) => p.isHost).map((p) => p.id), [back.id]);
  const updated = waitFor(witness, 'media:updated');
  assert.equal(await back.timeout(2000).emitWithAck('media:change', EPISODE_2), true);
  assert.equal((await updated).title, 'Série - S01E02');
  await sleep(GRACE_MS);
  assert.equal(promotions.length, 0, 'le témoin ne doit pas être promu');
});

test('la place gardée ne revient qu’au token qui l’a demandée', { skip }, async (t) => {
  const room = await openRoom(t, { env: GRACE_ENV });
  const other = await joinAnother(t, room, 'Autre');
  await room.host.timeout(2000).emitWithAck('media:preparing');
  room.host.disconnect();
  await sleep(GRACE_MS / 4);
  // Un autre invité qui se reconnecte pendant ce temps ne prend pas la place.
  other.socket.disconnect();
  const joined = waitFor(room.guest, 'room:info', (info) => info.participants.some((p) => p.nickname === 'Autre'));
  const again = await connect(t, room.base, room.roomId, other.token, 'Autre');
  assert.notEqual((await joined).hostId, again.id);
  assert.equal(await again.timeout(2000).emitWithAck('media:change', FILM), false);
});

test('la place gardée ne fait pas dépasser la limite de places à son porteur resté connecté', { skip }, async (t) => {
  const base = await startServer(t, GRACE_ENV);
  const created = await post(base, 'create', { nickname: 'Hôte', media: FILM, maxParticipants: 2 });
  const room = { base, roomId: created.roomId, roomCode: created.roomCode };
  const host = await connect(t, base, created.roomId, created.hostToken, 'Hôte');
  const { token, socket: guest } = await joinAnother(t, room, 'Invité');
  const promoted = waitFor(guest, 'room:info', (info) => info.hostId === guest.id);
  host.disconnect();
  await promoted;
  await joinAnother(t, room, 'Témoin'); // salon plein : 2 sur 2
  await guest.timeout(2000).emitWithAck('media:preparing');

  // Sans quitter le salon, l'invité promu ouvre un autre onglet avec son token.
  const extra = io(`${base}/watchparty`, {
    query: { roomId: created.roomId, token, nickname: 'Invité' },
    transports: ['websocket'],
    reconnection: false,
    forceNew: true,
  });
  t.after(() => extra.disconnect());
  const refused = waitFor(extra, 'error');
  assert.equal((await refused).message, 'This watch party is full.');
});

test('un salon resté sans hôte revient au premier arrivé', { skip }, async (t) => {
  const { base, roomId, guestToken, host, guest } = await openRoom(t, { env: GRACE_ENV });
  // L'hôte part choisir et ne revient pas ; l'invité est déconnecté avant l'échéance.
  await host.timeout(2000).emitWithAck('media:preparing');
  host.disconnect();
  await sleep(GRACE_MS / 4);
  guest.disconnect();
  await sleep(GRACE_MS * 1.5);

  const back = await connect(t, base, roomId, guestToken, 'Invité');
  assert.equal(await back.timeout(2000).emitWithAck('media:change', FILM), true, 'l’invité doit pouvoir piloter le salon');
});

test('l’annonce du choix en cours n’est faite qu’une fois', { skip }, async (t) => {
  const { host, guest } = await openRoom(t, { env: GRACE_ENV });
  const chat = [];
  guest.on('room:chat', (message) => chat.push(message.text));
  const choosing = 'L\'hôte choisit le prochain contenu…';
  for (let i = 0; i < 5; i++) await host.timeout(2000).emitWithAck('media:preparing');
  await sleep(100);
  assert.equal(chat.filter((text) => text === choosing).length, 1);
});
