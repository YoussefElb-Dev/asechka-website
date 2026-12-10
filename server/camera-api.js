import { authorize, privateHeaders } from './auth.js';
import { GitHubCameraStore, cameraView } from './camera-store.js';
import { TogetherError } from './together-store.js';

const store = new GitHubCameraStore();

export function createCameraAPI({ collection = store, now = () => new Date(), onNotify = null } = {}) {
  return async request => {
    // Rewrites share the journal function, but keep camera authorization separate.
    const url = new URL(request.url); url.pathname = '/api/camera'; url.searchParams.delete('__camera');
    request = new Request(url, request);
    const denied = await authorize(request); if (denied) return denied;
    const json = (body, status = 200) => Response.json(body, { status, headers: privateHeaders });
    try {
      if (request.method === 'GET') {
        if (url.searchParams.has('photo')) return new Response(await collection.photo(url.searchParams.get('photo')), { headers: { ...privateHeaders, 'Cache-Control': 'private, max-age=86400, immutable', 'Content-Type': 'image/jpeg' } });
        const data = typeof collection.readWithAutoDevelop === 'function' ? await collection.readWithAutoDevelop() : await collection.read();
        return json({ ...cameraView(data, now()), writable: collection.writable });
      }
      if (request.method !== 'POST') return json({ error: 'Method not allowed.' }, 405);
      if (Number(request.headers.get('content-length') || 0) > 450000) return json({ error: 'Choose a smaller frame.' }, 413);
      const raw = await request.text(); if (Buffer.byteLength(raw) > 450000) return json({ error: 'Choose a smaller frame.' }, 413);
      let input; try { input = JSON.parse(raw); } catch { return json({ error: 'Try that shot again.' }, 400); }
      const updated = await collection.change(input);
      if (typeof onNotify === 'function' && ['shoot', 'addShot', 'develop'].includes(input?.action)) {
        try { onNotify({ action: input.action, actor: input.actor || 'youssef', input }); } catch {}
      }
      return json({ ...cameraView(updated, now()), writable: true });
    } catch (error) { return json({ error: error instanceof TogetherError ? error.message : 'Our camera needs a moment. Try again with the same shot.' }, error instanceof TogetherError ? error.status : 503); }
  };
}

export const handleCamera = createCameraAPI();
