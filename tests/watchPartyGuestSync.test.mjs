import assert from 'node:assert/strict';
import test from 'node:test';
import { sourceEffect, sourceFunction, sourceSocketHandler } from './helpers/sourceFunction.mjs';

const SYNC = 'src/utils/watchpartySync.ts';
const ROOM = 'src/pages/WatchPartyRoom.tsx';
const isTimelineJump = sourceFunction(SYNC, 'isTimelineJump');
const classicSyncThreshold = sourceFunction(SYNC, 'classicSyncThreshold', {
  PAUSED_SYNC_THRESHOLD_SECONDS: sourceFunction(SYNC, 'PAUSED_SYNC_THRESHOLD_SECONDS'),
});
// Mesure du temps de reprise, sur une horloge du test.
const clock = { now: 0 };
const measureSeekLoad = sourceFunction(SYNC, 'measureSeekLoad', {
  MAX_SEEK_LOAD_SECONDS: sourceFunction(SYNC, 'MAX_SEEK_LOAD_SECONDS'),
  performance: { now: () => clock.now },
});
const bufferedRangeStart = sourceFunction(SYNC, 'bufferedRangeStart');

const identity = (value) => value;

// Élément vidéo réduit à ce que lisent le lecteur et le salon.
function fakeVideo({ currentTime = 0, readyState = 1, paused = true } = {}) {
  const video = new EventTarget();
  Object.assign(video, { currentTime, readyState, paused, seeking: false, duration: 120, buffered: timeRanges([]) });
  return video;
}

// `TimeRanges` à partir de paires [début, fin].
function timeRanges(pairs) {
  return { length: pairs.length, start: (i) => pairs[i][0], end: (i) => pairs[i][1] };
}

test('invité : le premier chargement ne ramène pas la vidéo à la position d\'arrivée dans le salon', () => {
  const video = fakeVideo();
  const seeks = [];
  const loadProgress = sourceFunction('src/components/HLSPlayer.tsx', 'loadProgress', {
    useCallback: identity,
    videoRef: { current: video },
    getProgressKey: () => 'progress_1001',
    setHasLoadedProgress: () => {},
    readLocalStorage: () => null,
    seekVideoSafely: (target, time) => { target.currentTime = time; seeks.push(time); },
    initialTime: 5,
    isWatchPartyGuest: true,
  });

  loadProgress();
  // Réseau lent : le salon a déjà recalé l'invité sur l'hôte avant que la vidéo puisse jouer.
  video.currentTime = 8.6;
  video.readyState = 3;
  video.dispatchEvent(new Event('canplay'));

  assert.deepEqual(seeks, []);
  assert.equal(video.currentTime, 8.6);
});

test('hors watch party, le premier chargement reprend toujours à la position demandée', () => {
  const video = fakeVideo();
  const seeks = [];
  const loadProgress = sourceFunction('src/components/HLSPlayer.tsx', 'loadProgress', {
    useCallback: identity,
    videoRef: { current: video },
    getProgressKey: () => 'progress_1001',
    setHasLoadedProgress: () => {},
    readLocalStorage: () => null,
    seekVideoSafely: (target, time) => { target.currentTime = time; seeks.push(time); },
    initialTime: 5,
    isWatchPartyGuest: undefined,
  });

  loadProgress();
  video.readyState = 3;
  video.dispatchEvent(new Event('canplay'));

  assert.deepEqual(seeks, [5]);
});

// Vrai `syncSeek` du salon, branché sur un faux lecteur.
function realSyncSeek(playerRef, syncSeekTargetRef) {
  return sourceFunction(ROOM, 'syncSeek', {
    useCallback: identity,
    playerRef,
    syncSeekTargetRef,
    syncSeekLoadSecondsRef: { current: 0 },
    stopSyncSeekMeasureRef: { current: null },
    measureSeekLoad,
    bufferedRangeStart,
    HTMLMediaElement: { HAVE_FUTURE_DATA: 3 },
  });
}

// Recalage du salon et réaction de l'invité à la fin d'un déplacement de la vidéo.
function guestRoom({ video, master, controlMode = 'host' }) {
  const seeks = [];
  const emitted = [];
  const playerRef = {
    current: {
      getVideoElement: () => video,
      getCurrentTime: () => video.currentTime,
      isPaused: () => video.paused,
      seek: (time) => { video.currentTime = time; seeks.push(time); },
    },
  };
  const syncSeekTargetRef = { current: null };
  const syncSeek = realSyncSeek(playerRef, syncSeekTargetRef);
  const handlePlayerSeeked = sourceFunction(ROOM, 'handlePlayerSeeked', {
    useCallback: identity,
    isSyncingRef: { current: false },
    syncSeekTargetRef,
    lastPlaybackEventTimeRef: { current: 0 },
    lastPlaybackEventTypeRef: { current: null },
    lastSeekSourceTimeRef: { current: 0 },
    playerRef,
    syncSeek,
    isCurrentUserHost: false,
    coHosts: [],
    userId: 'invite',
    controlMode,
    masterPlaybackState: master,
    socketRef: { current: { emit: (event, data) => emitted.push([event, data]) } },
    setLocalPlayerVisualState: () => {},
    commitLocalMasterPlaybackState: () => {},
  });
  return { seeks, emitted, syncSeek, handlePlayerSeeked };
}

test('invité : la fin tardive d\'un recalage n\'est pas prise pour un déplacement de l\'invité', () => {
  const video = fakeVideo({ currentTime: 8, paused: false, readyState: 4 });
  const master = { isPlaying: true, position: 10.6, updatedAt: 0, updatedBy: 'hote' };
  const { seeks, syncSeek, handlePlayerSeeked } = guestRoom({ video, master });

  syncSeek(10.6);
  // Réseau lent : le saut se termine 1,8 s plus tard, l'hôte a mis en pause à 12 s entre-temps.
  master.isPlaying = false;
  master.position = 12;
  handlePlayerSeeked();

  assert.deepEqual(seeks, [10.6]);
});

test('invité : pas de nouveau recalage tant que la vidéo charge encore le précédent', () => {
  const video = fakeVideo({ currentTime: 10, paused: false, readyState: 4 });
  const { seeks, syncSeek } = guestRoom({ video, master: null });

  syncSeek(10);
  video.seeking = true;
  syncSeek(12);
  video.seeking = false;
  video.readyState = 2; // lecture bloquée en attente de données
  syncSeek(14);
  video.readyState = 4;
  syncSeek(16);

  assert.deepEqual(seeks, [10, 16]);
});

test('invité : un vrai déplacement de l\'invité est toujours annulé', () => {
  const video = fakeVideo({ currentTime: 40, paused: false, readyState: 4 });
  const master = { isPlaying: true, position: 12, updatedAt: 0, updatedBy: 'hote' };
  const { seeks, handlePlayerSeeked } = guestRoom({ video, master });

  handlePlayerSeeked();

  assert.deepEqual(seeks, [12]);
});

test('un recalage resté sans fin n\'empêche pas de diffuser le déplacement suivant', () => {
  const video = fakeVideo({ currentTime: 8, paused: false, readyState: 4 });
  const master = { isPlaying: true, position: 10, updatedAt: 0, updatedBy: 'autre' };
  const { emitted, syncSeek, handlePlayerSeeked } = guestRoom({ video, master, controlMode: 'democratic' });

  syncSeek(10); // la source change pendant ce saut : son `seeked` n'arrivera jamais
  video.currentTime = 40; // puis le participant se déplace lui-même
  handlePlayerSeeked();

  assert.deepEqual(emitted, [['playback:update', { isPlaying: true, position: 40, reason: 'seek' }]]);
});

test('discontinuité : un saut de l\'hôte se distingue de sa lecture normale', () => {
  const playing = { isPlaying: true, position: 10, updatedAt: 100_000, updatedBy: 'hote' };
  const paused = { ...playing, isPlaying: false };

  assert.equal(isTimelineJump(playing, { ...playing, position: 13, updatedAt: 103_000 }), false, 'lecture continue');
  assert.equal(isTimelineJump(playing, { ...playing, position: 60, updatedAt: 101_000 }), true, 'saut en avant');
  assert.equal(isTimelineJump(playing, { ...playing, position: 5, updatedAt: 101_000 }), true, 'saut en arrière');
  assert.equal(isTimelineJump(paused, { ...paused, updatedAt: 105_000 }), false, 'pause qui dure');
  assert.equal(isTimelineJump(paused, { ...paused, position: 40, updatedAt: 105_000 }), true, 'saut pendant la pause');
  assert.equal(isTimelineJump(null, playing), true, 'premier état reçu');
});

// Salon d'un invité en mode classique : vrai `syncSeek` et vrai gestionnaire d'état.
function classicGuest(video, { previous = null, local = null } = {}) {
  const actions = [];
  const playerRef = {
    current: {
      getVideoElement: () => video,
      getCurrentTime: () => video.currentTime,
      isPaused: () => video.paused,
      seek: (time) => { video.currentTime = time; actions.push(['seek', +time.toFixed(2)]); },
      pause: () => { video.paused = true; actions.push(['pause']); },
      play: async () => { video.paused = false; actions.push(['play']); },
    },
  };
  const syncSeek = realSyncSeek(playerRef, { current: null });
  const onState = sourceSocketHandler(ROOM, 'playback:state', {
    mounted: true,
    playerRef,
    masterPlaybackStateRef: { current: local ?? previous },
    lastServerPlaybackStateRef: { current: previous },
    setMasterPlaybackState: () => {},
    setLocalPlayerVisualState: () => {},
    syncModeRef: { current: 'classic' },
    postSyncWorkerMessage: () => false,
    isCurrentUserHost: false,
    lastSeekSourceTimeRef: { current: 0 },
    userId: 'invite',
    isSyncingRef: { current: false },
    setTimeout: () => 0,
    isTimelineJump,
    classicSyncThreshold,
    syncSeek,
  });
  const quiet = (state) => {
    const { log, warn } = console;
    console.log = () => {};
    console.warn = () => {};
    try { onState(state); } finally { console.log = log; console.warn = warn; }
  };
  return { actions, onState: quiet };
}

const state = (position, isPlaying, updatedAt) => ({ isPlaying, position, updatedAt, updatedBy: 'hote' });

test('salon classique : seuil serré à la pause, large en lecture', () => {
  const playing = fakeVideo({ currentTime: 10, paused: false, readyState: 4 });
  const guest = classicGuest(playing, { previous: state(9, true, 0) });
  guest.onState(state(10.8, true, 1000)); // 0,8 s d'écart en lecture : l'âge du trajet, pas de saut
  assert.deepEqual(guest.actions, []);

  const paused = fakeVideo({ currentTime: 10, paused: true, readyState: 4 });
  const atPause = classicGuest(paused, { previous: state(10.8, false, 1000) });
  atPause.onState(state(10.8, false, 2000)); // même écart, hôte arrêté : on s'aligne
  assert.deepEqual(atPause.actions, [['seek', 10.8]]);
});

test('salon classique : un saut de l\'hôte est suivi même si l\'invité charge', () => {
  const video = fakeVideo({ currentTime: 100, paused: false, readyState: 2 });
  const guest = classicGuest(video, { previous: state(100, true, 0) });
  guest.onState(state(102, true, 1000)); // dérive pendant le chargement : reportée
  guest.onState(state(1800, true, 2000)); // l'hôte saute à 30 min
  assert.deepEqual(guest.actions, [['seek', 1800]]);
});

test('salon classique : à une pause reçue en plein chargement, l\'invité s\'arrête puis s\'aligne', () => {
  // Mode démocratique : aucune position ne suivra pour relancer un recalage reporté.
  const video = fakeVideo({ currentTime: 97, paused: false, readyState: 2 });
  const guest = classicGuest(video, { previous: state(99, true, 0) });
  guest.onState(state(100, false, 1000));
  assert.deepEqual(guest.actions, [['pause'], ['seek', 100]]);
});

test('recalage en lecture : on vise là où sera l\'hôte, d\'après la reprise précédente', () => {
  clock.now = 0;
  const video = fakeVideo({ currentTime: 8, paused: false, readyState: 4 });
  const { seeks, syncSeek } = guestRoom({ video, master: null });

  syncSeek(10);
  // La vidéo repart 3 s plus tard ; au premier `timeupdate`, elle a rejoué 0,25 s.
  clock.now = 3250;
  video.currentTime = 10.25;
  video.dispatchEvent(new Event('timeupdate'));
  syncSeek(20);
  // En pause, l'hôte ne bouge pas : pas de compensation.
  video.paused = true;
  syncSeek(30);

  assert.deepEqual(seeks, [10, 23, 30]);
});

test('recalage en lecture : un saut venu d\'ailleurs pendant la mesure ne fausse pas la compensation', () => {
  clock.now = 0;
  const video = fakeVideo({ currentTime: 8, paused: false, readyState: 4 });
  const { seeks, syncSeek } = guestRoom({ video, master: null });

  syncSeek(10);
  // Le saut du salon lui-même ne coupe pas la mesure.
  video.currentTime = 10;
  video.dispatchEvent(new Event('seeking'));
  // Puis le lecteur se place seul plus loin (restauration au chargement).
  clock.now = 1000;
  video.currentTime = 12;
  video.dispatchEvent(new Event('seeking'));
  clock.now = 6000;
  video.currentTime = 12.2;
  video.dispatchEvent(new Event('timeupdate'));
  syncSeek(20);

  assert.deepEqual(seeks, [10, 20]);
});

test('recalage en lecture : une position déjà chargée se rejoint sans compensation ni nouvelle mesure', () => {
  clock.now = 0;
  const video = fakeVideo({ currentTime: 8, paused: false, readyState: 4 });
  const { seeks, syncSeek } = guestRoom({ video, master: null });

  // Premier recalage hors tampon : reprise mesurée à 3 s.
  syncSeek(10);
  clock.now = 3250;
  video.currentTime = 10.25;
  video.dispatchEvent(new Event('timeupdate'));
  // L'hôte, bloqué, est revenu derrière l'invité : 60 s est déjà chargé.
  video.buffered = timeRanges([[50, 75]]);
  syncSeek(60);
  clock.now = 3400;
  video.currentTime = 60.1;
  video.dispatchEvent(new Event('timeupdate'));
  // Ce saut immédiat n'a pas remplacé la mesure : le suivant, hors tampon, reste compensé.
  syncSeek(90);

  assert.deepEqual(seeks, [10, 60, 93]);
});

test('recalage en lecture : une cible compensée déjà chargée se rejoint au début de la zone chargée', () => {
  clock.now = 0;
  const video = fakeVideo({ currentTime: 8, paused: false, readyState: 4 });
  const { seeks, syncSeek } = guestRoom({ video, master: null });

  syncSeek(10);
  clock.now = 3250;
  video.currentTime = 10.25;
  video.dispatchEvent(new Event('timeupdate'));
  // 60 s n'est pas chargé, mais 63 s (60 + 3) l'est, depuis 61 s.
  video.buffered = timeRanges([[61, 80]]);
  syncSeek(60);
  clock.now = 3300;
  video.currentTime = 61.05;
  video.dispatchEvent(new Event('timeupdate'));
  // Ce départ immédiat n'a pas remplacé les 3 s mesurées.
  syncSeek(100);

  assert.deepEqual(seeks, [10, 61, 103]);
});

test('nouvelle source : le temps de reprise mesuré repart de zéro', () => {
  const syncSeekLoadSecondsRef = { current: 3 };
  let stopped = 0;
  const stopSyncSeekMeasureRef = { current: () => { stopped++; } };
  const reset = sourceEffect(ROOM, 'syncSeekLoadSecondsRef.current = 0', { syncSeekLoadSecondsRef, stopSyncSeekMeasureRef });

  reset();

  assert.equal(syncSeekLoadSecondsRef.current, 0);
  assert.equal(stopped, 1);
  assert.equal(stopSyncSeekMeasureRef.current, null);
});

test('recalage en lecture près de la fin : la cible reste dans la vidéo', () => {
  clock.now = 0;
  const video = fakeVideo({ currentTime: 100, paused: false, readyState: 4 });
  const { seeks, syncSeek } = guestRoom({ video, master: null });

  syncSeek(105);
  clock.now = 3100;
  video.currentTime = 105.1;
  video.dispatchEvent(new Event('timeupdate'));
  // 118 + 3 s dépasserait les 120 s de la vidéo.
  syncSeek(118);

  assert.deepEqual(seeks, [105, 118]);
});

test('saut d\'un autre participant : jugé sur le dernier état du serveur, pas sur l\'action locale', () => {
  // Ce participant (mode démocratique) vient de sauter à 50 s ; son action
  // locale est datée par son horloge, en avance de 4 s sur celle du serveur.
  const video = fakeVideo({ currentTime: 50, paused: false, readyState: 2 });
  const guest = classicGuest(video, { previous: state(10, true, 0), local: state(50, true, 5000) });
  // Un autre participant ramène tout le monde à 46,5 s pendant que la vidéo charge.
  guest.onState(state(46.5, true, 1000));
  assert.deepEqual(guest.actions, [['seek', 46.5]]);
});

test('Sync Pro : un ordre de saut planifié est suivi même pendant un chargement', () => {
  const video = fakeVideo({ currentTime: 100, paused: false, readyState: 2 });
  const { seeks, syncSeek } = guestRoom({ video, master: null });
  const applySyncCommand = sourceFunction(ROOM, 'applySyncCommand', {
    useCallback: identity,
    playerRef: { current: { getVideoElement: () => video } },
    canControlPlayback: false,
    isSyncingRef: { current: false },
    syncSeek,
    setTimeout: () => 0,
  });

  applySyncCommand({ type: 'command', action: 'seek', value: 102 }); // dérive : reportée
  applySyncCommand({ type: 'command', action: 'seek', value: 1800, force: true }); // saut de l'hôte

  assert.deepEqual(seeks, [1800]);
});
