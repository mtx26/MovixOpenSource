import assert from 'node:assert/strict';
import test from 'node:test';
import { buildSocialPreviewResponse } from '../functions/_lib/socialPreview.js';

// Aperçu social d'un lien d'invitation : le mode de synchro du salon porte le
// nom affiché par l'appli.
async function preview(t, syncMode, lang) {
  const fetchMock = t.mock.method(globalThis, 'fetch', async () => Response.json({
    room: { syncMode, media: { title: 'Film', mediaType: 'movie' } },
  }));
  const response = await buildSocialPreviewResponse({
    request: new Request(`https://movix.test/watchparty/join/abc123?lang=${lang}`),
    env: { WATCHPARTY_API: 'https://watchparty.test' },
    next: async () => new Response('<html><head></head><body></body></html>'),
  });
  fetchMock.mock.restore();
  return response.text();
}

test('l’aperçu d’un salon donne le nom de son mode de synchro', async (t) => {
  assert.match(await preview(t, 'pro', 'fr'), /• Sync : Fluide/);
  assert.match(await preview(t, 'lossless', 'fr'), /• Sync : Synchro/);
  assert.match(await preview(t, 'pro', 'en'), /• Sync : Smooth/);
  assert.match(await preview(t, 'lossless', 'en'), /• Sync : In sync/);
});
