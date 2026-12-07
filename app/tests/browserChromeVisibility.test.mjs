import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import vm from 'node:vm';
import ts from 'typescript';

function load(relativePath, dependencies) {
  const source = readFileSync(new URL(relativePath, import.meta.url), 'utf8');
  const output = ts.transpileModule(source, {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2022,
      jsx: ts.JsxEmit.React,
      esModuleInterop: true,
    },
  }).outputText;
  const module = { exports: {} };
  vm.runInNewContext(output, {
    module,
    exports: module.exports,
    require(id) {
      assert.ok(id in dependencies, `Unexpected dependency: ${id}`);
      return dependencies[id];
    },
  });
  return module.exports;
}

function MiniPill() {}

/**
 * Rend BrowserScreen et renvoie ce que l'app pose autour de la page : la marge
 * du haut, la barre du bas (barres affichées) et le pill (barres masquées).
 */
function renderChrome({
  os = 'ios',
  isPad = false,
  immersive = false,
  bars = false,
  url = 'https://movix.tax/',
  topInset = 47,
} = {}) {
  const react = {
    createElement: (type, props, ...children) => ({ type, props, children }),
    useCallback: callback => callback,
    useEffect() {},
    useMemo: factory => factory(),
    useRef: value => ({ current: value }),
    // Le seul état initialisé à '' est l'adresse de la page affichée.
    useState: initial => [
      initial === '' ? url : typeof initial === 'function' ? initial() : initial,
      () => {},
    ],
  };
  const { default: BrowserScreen } = load('../src/screens/BrowserScreen.tsx', {
    react,
    'react-native': {
      Platform: { OS: os, isPad },
      StyleSheet: { create: styles => styles },
      StatusBar: { setHidden() {} },
      BackHandler: { addEventListener: () => ({ remove() {} }) },
      PlatformColor: name => name,
    },
    'react-native-safe-area-context': {
      useSafeAreaInsets: () => ({ top: topInset, bottom: 34, left: 0, right: 0 }),
    },
    '@react-native-async-storage/async-storage': { getItem: async () => null },
    '../components/WebViewBrowser': 'WebViewBrowser',
    '../components/BrowserToolbar': 'BrowserToolbar',
    '../components/ios/IOSBrowserToolbar': 'IOSBrowserToolbar',
    '../components/AppButton': 'AppButton',
    '../components/MiniPill': MiniPill,
    '../components/MirrorErrorScreen': 'MirrorErrorScreen',
    '../services/playbackAwake': { setLocalPlaybackAwake() {} },
    '../services/pictureInPicture': { setPictureInPicturePlaybackActive() {} },
    '../hooks/useBrowserUIPrefs': {
      useBrowserUIPrefs: () => ({ prefs: { showUrlBar: bars, showNavBar: bars } }),
    },
    '../services/appChrome': {
      getAppChromeState: () => ({ immersive, statusBarHidden: false }),
      resetAppChromeState() {},
      subscribeAppChrome: () => () => {},
    },
    '../services/systemBars': { setSystemBarsImmersive() {} },
    '../injection/app-chrome-shim': { APP_EXIT_FULLSCREEN_EVENT: 'movix-app-exit-fullscreen' },
    '../context/AddressContext': {
      useAddress: () => ({
        config: { primaryUrl: 'https://movix.tax', mirrors: [], telegramUrl: '' },
        isLoading: false,
        refresh: async () => {},
      }),
    },
    './SettingsScreen': 'SettingsScreen',
  });

  const contains = (node, type) => {
    if (Array.isArray(node)) return node.some(child => contains(child, type));
    if (!node || typeof node !== 'object') return false;
    return node.type === type || contains(node.children, type);
  };
  const tree = BrowserScreen();
  const style = Object.assign({}, ...[tree.props.style].flat());
  return {
    topMargin: style.paddingTop,
    pill: contains(tree, MiniPill),
    toolbar: contains(tree, 'IOSBrowserToolbar') || contains(tree, 'BrowserToolbar'),
  };
}

const moviePlayer = 'https://movix.tax/watch/movie/771';
const episodePlayer = 'https://movix.tax/watch/tv/1399/s/1/e/1';
const animePlayer = 'https://movix.tax/watch/anime/21/season/1/episode/1';

// Plein écran du lecteur : la barre d'état de l'iPhone revient avec les
// contrôles et couvrirait le bouton « Back » de la page sans la marge.

test('iPhone keeps the top margin during the player fullscreen', () => {
  assert.equal(renderChrome({ immersive: true }).topMargin, 47);
});

test('iPad gives the top margin to the player during its fullscreen', () => {
  assert.equal(renderChrome({ isPad: true, topInset: 24, immersive: true }).topMargin, 0);
});

test('Android gives the top margin to the player during its fullscreen', () => {
  assert.equal(renderChrome({ os: 'android', topInset: 24, immersive: true }).topMargin, 0);
});

test('the top margin stays outside the player fullscreen', () => {
  assert.equal(renderChrome().topMargin, 47);
});

// Pill (barres masquées) : sur le lecteur, il tomberait sur la barre de
// progression.

test('the pill does not cover the controls of the movie player', () => {
  assert.equal(renderChrome({ url: moviePlayer }).pill, false);
});

test('the pill does not cover the controls of the episode player', () => {
  assert.equal(renderChrome({ url: episodePlayer }).pill, false);
});

test('the pill does not cover the controls of the anime player', () => {
  assert.equal(renderChrome({ url: animePlayer }).pill, false);
});

test('the pill stays reachable outside the player', () => {
  assert.equal(renderChrome({ url: 'https://movix.tax/movie/771' }).pill, true);
});

test('a watch party page is not taken for the player', () => {
  assert.equal(renderChrome({ url: 'https://movix.tax/watchparty/list' }).pill, true);
});

test('the pill hides during the player fullscreen', () => {
  assert.equal(renderChrome({ isPad: true, immersive: true }).pill, false);
});

test('the bottom bar stays on the player when the bars are shown', () => {
  assert.equal(renderChrome({ url: moviePlayer, bars: true }).toolbar, true);
});
