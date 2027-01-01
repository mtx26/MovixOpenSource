import { useEffect, useState } from 'react';
import { AppRegistry, Settings } from 'react-native';
import AsyncStorage from '@react-native-async-storage/async-storage';
import App from './src/App';
import { name as appName } from './app.json';

// Capture : aucune adresse du vrai service, seulement une version inventée.
global.fetch = async (url) => {
  if (!String(url).includes('version.json')) throw new Error('hors ligne');
  return {
    ok: true, status: 200,
    json: async () => ({
      version: '2.7.0', buildNumber: 70, apkUrl: 'https://exemple.invalid/movix.apk', apkSizeBytes: 48000000,
      apkSha256: '0'.repeat(64), mandatory: false, releasedAt: '2027-01-01T00:00:00.000Z',
      releaseNotes: { fr: 'Les sous-titres se chargent plus vite.', en: 'Subtitles load faster.' },
    }),
  };
};
const maj = Settings.get('ecran') === 'maj';
function Racine() {
  const [pret, setPret] = useState(false);
  useEffect(() => {
    (maj ? AsyncStorage.setItem('dns_enabled', 'false') : AsyncStorage.removeItem('dns_enabled')).finally(() => setPret(true));
  }, []);
  return pret ? <App /> : null;
}
AppRegistry.registerComponent(appName, () => Racine);
