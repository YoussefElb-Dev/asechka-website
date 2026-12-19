import { authorize, privateHeaders, maybeRenewSessionCookie } from '../server/auth.js';
import { headersForNext } from '../server/edge-auth.js';
import { createTogetherAPI } from '../server/together-api.js';
import { GitHubTogetherStore } from '../server/together-store.js';
import { createMemoriesAPI } from '../server/memories-api.js';
import { GitHubMemoriesStore } from '../server/memories-store.js';
import { createMusicAPI } from '../server/music-api.js';
import { MusicCatalog } from '../server/music-catalog.js';
import { GitHubMusicStore } from '../server/music-store.js';
import { createJournalAPI } from '../server/journal-api.js';
import { GitHubJournalStore } from '../server/journal-store.js';
import { createKeepsakesAPI } from '../server/keepsakes-api.js';
import { GitHubKeepsakesStore } from '../server/keepsakes-store.js';
import { createCameraAPI } from '../server/camera-api.js';
import { GitHubCameraStore } from '../server/camera-store.js';
import { createLocationAPI } from '../server/location-api.js';
import { RedisLocationStore } from '../server/location-store.js';
import { createVaultAPI } from '../server/vault-api.js';
import { GitHubVaultStore } from '../server/vault-store.js';
import { VaultPresence } from '../server/vault-presence.js';
import { createTranslationAPI } from '../server/translation-api.js';
import { createShakespeareAPI } from '../server/shakespeare-api.js';
import { handleGamesSession } from '../server/games-session-api.js';
import { createHealthAPI } from '../server/health-api.js';
import { createBackupAPI } from '../server/backup-api.js';
import { PushService, notificationForUniverseEvent } from '../server/push-service.js';
import { createPushAPI } from '../server/push-api.js';
import { logError } from '../server/logger.js';
import { DoKvClient } from './do-kv-client.js';
import { cfFetch } from './cf-fetch.js';

export { StateStoreDO } from './state-store-do.js';
export { GamesHubDO } from './games-hub-do.js';

const PUBLIC_UNAUTH = new Set(['/gate.css', '/gate.js', '/assets/favicon.svg', '/manifest.webmanifest', '/sw.js']);
const PUBLIC_CACHE_HEADERS = {
  'Cache-Control': 'public, max-age=86400, s-maxage=86400, stale-while-revalidate=604800',
  'X-Robots-Tag': 'noindex, nofollow, noarchive',
  'Referrer-Policy': 'same-origin',
  'X-Content-Type-Options': 'nosniff',
  'X-Frame-Options': 'DENY',
  'Strict-Transport-Security': 'max-age=63072000; includeSubDomains',
};

function assetFallback(env) {
  return async path => {
    if (!env.ASSETS) throw new Error(`Asset fallback unavailable for ${path}`);
    const clean = '/' + String(path).replace(/^dist\//, '').replace(/^\/+/, '');
    const res = await env.ASSETS.fetch(new Request(`https://assets.local${clean}`));
    if (!res.ok) throw new Error(`Asset ${clean} not found (${res.status})`);
    return res.text();
  };
}

// Cache stateless API helpers (in-memory rate/model caches), while always
// obtaining fresh Durable Object stubs and ASSETS bindings per request
// (Cloudflare Workers forbids reusing I/O stubs across different requests).
const sharedMusicCatalog = new MusicCatalog({ fetcher: cfFetch });
const sharedJsonCache = new Map();
const sharedPhotoCache = new Map();
const sharedHotCacheRef = { value: null };
const sharedMusicCacheRef = { value: null };
const sharedBackupReadStatus = { lastSuccessAt: new Map() };

function attachSlidingRenewal(request, response) {
  if (!response || response.status >= 400 || response.headers.has('set-cookie')) return response;
  const renewed = maybeRenewSessionCookie(request);
  if (!renewed) return response;
  const headers = new Headers(response.headers);
  headers.append('Set-Cookie', renewed);
  return new Response(response.body, {
    status: response.status,
    statusText: response.statusText,
    headers,
  });
}

function buildHandlers(env, ctx) {
  const kvClient = new DoKvClient(() => env.STATE_STORE.get(env.STATE_STORE.idFromName('global')));
  const fallback = assetFallback(env);
  const secret = () => env.DATA_ENCRYPTION_KEY || env.SESSION_SECRET || process.env.DATA_ENCRYPTION_KEY || process.env.SESSION_SECRET;
  const token = () => env.MUSIC_GITHUB_TOKEN || process.env.MUSIC_GITHUB_TOKEN;
  const geminiKey = () => env.GEMINI_API_KEY || process.env.GEMINI_API_KEY;
  const geminiModels = () => env.GEMINI_MODELS || process.env.GEMINI_MODELS || '';

  const rateLimiter = async (bucket, windowSeconds, limit) => {
    try {
      const res = await kvClient.incrWindow(`asechka:rl:${bucket}`, windowSeconds, limit);
      return Boolean(res?.allowed);
    } catch {
      return true;
    }
  };

  const pushService = new PushService({
    kv: kvClient,
    secret,
    vapidPublicKey: () => env.VAPID_PUBLIC_KEY || process.env.VAPID_PUBLIC_KEY || '',
    vapidPrivateKey: () => env.VAPID_PRIVATE_KEY || process.env.VAPID_PRIVATE_KEY || '',
    vapidSubject: () => env.VAPID_SUBJECT || process.env.VAPID_SUBJECT || 'mailto:love@asechka.app',
    fetcher: cfFetch,
  });

  const togetherStore = new GitHubTogetherStore({
    token,
    secret,
    fetcher: cfFetch,
    fallback,
    redisClient: kvClient,
    redisUrl: () => null,
    redisPrefix: 'asechka:together:v1',
    cache: sharedJsonCache,
    photos: sharedPhotoCache,
    hotCacheRef: sharedHotCacheRef,
    preferFallbackBase: true,
  });
  const memoriesStore = new GitHubMemoriesStore({ token, secret, fetcher: cfFetch, fallback, redisClient: kvClient, redisUrl: () => null, cache: sharedJsonCache, photos: sharedPhotoCache, preferFallbackBase: true });
  const musicStore = new GitHubMusicStore({ token, fetcher: cfFetch, fallback: () => fallback('dist/music.json'), cacheRef: sharedMusicCacheRef, redisClient: kvClient, preferFallbackBase: true });
  const journalStore = new GitHubJournalStore({ token, secret, fetcher: cfFetch, fallback, redisClient: kvClient, redisUrl: () => null, cache: sharedJsonCache, photos: sharedPhotoCache, preferFallbackBase: true });
  const keepsakesStore = new GitHubKeepsakesStore({ token, secret, fetcher: cfFetch, fallback, redisClient: kvClient, redisUrl: () => null, cache: sharedJsonCache, photos: sharedPhotoCache, preferFallbackBase: true });
  const cameraStore = new GitHubCameraStore({ token, secret, fetcher: cfFetch, fallback, redisUrl: () => null, cache: sharedJsonCache, photos: sharedPhotoCache });
  const locationStore = new RedisLocationStore({
    client: kvClient,
    url: null,
    prefix: 'asechka:location:v1',
    secret,
  });
  const vaultStore = new GitHubVaultStore({ token, secret, fetcher: cfFetch, fallback, redisUrl: () => null, cache: sharedJsonCache, photos: sharedPhotoCache });
  const vaultPresence = new VaultPresence({ storage: locationStore });

  const health = createHealthAPI({ kv: kvClient, env: () => ({ ...process.env, ...env }) });
  const push = createPushAPI({ service: pushService });
  const backup = createBackupAPI({
    together: togetherStore,
    memories: memoriesStore,
    music: musicStore,
    keepsakes: keepsakesStore,
    journal: journalStore,
    camera: cameraStore,
    readStatusRef: sharedBackupReadStatus,
  });

  const onNotify = evt => {
    const note = notificationForUniverseEvent(evt);
    if (!note || !pushService.configured) return;
    const work = pushService.notifyPartner({ fromActor: evt.actor, ...note }).catch(() => {});
    if (ctx && typeof ctx.waitUntil === 'function') ctx.waitUntil(work);
  };

  return {
    rateLimiter,
    health,
    push,
    backup,
    together: createTogetherAPI({ favorites: togetherStore, onNotify, routes: { health, push, backup } }),
    memories: createMemoriesAPI({ collection: memoriesStore, onNotify }),
    music: createMusicAPI({ catalog: sharedMusicCatalog, store: musicStore, onNotify }),
    journal: createJournalAPI({ collection: journalStore }),
    keepsakes: createKeepsakesAPI({ collection: keepsakesStore }),
    camera: createCameraAPI({ collection: cameraStore, onNotify }),
    location: createLocationAPI({ store: locationStore }),
    vault: createVaultAPI({ collection: vaultStore, storage: locationStore, presence: vaultPresence, onNotify }),
    translation: createTranslationAPI({ key: geminiKey, models: geminiModels, rateLimiter, fetcher: cfFetch }),
    shakespeare: createShakespeareAPI({ collection: memoriesStore }),
  };
}

function allowedSocketOrigin(request, env) {
  const origin = request.headers.get('origin');
  if (!origin) return true;
  const selfOrigin = new URL(request.url).origin;
  if (origin === selfOrigin) return true;
  const configured = (env.GAMES_ALLOWED_ORIGINS || process.env.GAMES_ALLOWED_ORIGINS || '')
    .split(',')
    .map(value => value.trim())
    .filter(Boolean);
  return configured.includes(origin);
}

export default {
  async fetch(request, env, ctx) {
    let pathname;
    try {
      pathname = decodeURIComponent(new URL(request.url).pathname);
    } catch {
      return new Response('Bad request', { status: 400, headers: privateHeaders });
    }

    try {
      // 1. Real-time WebSocket multiplayer hub & live couple sync hub (Durable Objects with Hibernation)
      if (pathname === '/api/games-socket') {
        if (request.method === 'GET' && request.headers.get('upgrade')?.toLowerCase() === 'websocket') {
          if (!allowedSocketOrigin(request, env)) {
            return new Response('Forbidden', { status: 403, headers: privateHeaders });
          }
          const hub = env.GAMES_HUB.get(env.GAMES_HUB.idFromName('global'));
          return hub.fetch(request);
        }
        return Response.json({ error: 'WebSocket upgrade required.' }, { status: 426, headers: privateHeaders });
      }
      if (pathname === '/api/together' && request.method === 'GET' && request.headers.get('upgrade')?.toLowerCase() === 'websocket') {
        const denied = await authorize(request);
        if (denied) return denied;
        if (!allowedSocketOrigin(request, env)) {
          return new Response('Forbidden', { status: 403, headers: privateHeaders });
        }
        const stateStore = env.STATE_STORE.get(env.STATE_STORE.idFromName('global'));
        return stateStore.fetch(request);
      }

      // 2. Games session ticket endpoint
      if (pathname === '/api/games-session') {
        return attachSlidingRenewal(request, await handleGamesSession(request));
      }

      // 3. Authenticated API endpoints
      if (pathname.startsWith('/api/')) {
        const h = buildHandlers(env, ctx);
        if (pathname === '/api/session' || pathname === '/api/logout') {
          const authRes = await authorize(request, { rateLimiter: h.rateLimiter });
          if (authRes) return authRes;
        }
        if (pathname === '/api/health') return h.health(request);
        if (pathname === '/api/push') return attachSlidingRenewal(request, await h.push(request));
        if (pathname === '/api/backup') return attachSlidingRenewal(request, await h.backup(request));
        if (pathname === '/api/together' || pathname === '/api/together-photo' || pathname === '/api/daily-memory') {
          return attachSlidingRenewal(request, await h.together(request));
        }
        if (pathname === '/api/memories') return attachSlidingRenewal(request, await h.memories(request));
        if (pathname === '/api/music' || pathname === '/api/music-search') return attachSlidingRenewal(request, await h.music(request));
        if (pathname === '/api/journal') return attachSlidingRenewal(request, await h.journal(request));
        if (pathname === '/api/keepsakes') return attachSlidingRenewal(request, await h.keepsakes(request));
        if (pathname === '/api/camera') return attachSlidingRenewal(request, await h.camera(request));
        if (pathname === '/api/location') return attachSlidingRenewal(request, await h.location(request));
        if (pathname === '/api/vault') return attachSlidingRenewal(request, await h.vault(request));
        if (pathname === '/api/translation') return attachSlidingRenewal(request, await h.translation(request));
        if (pathname === '/api/shakespeare') return attachSlidingRenewal(request, await h.shakespeare(request));

        const denied = await authorize(request);
        if (denied) return denied;
        return Response.json({ error: 'Not found.' }, { status: 404, headers: privateHeaders });
      }

      // 4. Auth gate, /login, /welcome, /robots.txt, PWA shell assets, and static assets
      if (!PUBLIC_UNAUTH.has(pathname)) {
        const denied = await authorize(request);
        if (denied) return denied;
      }

      if (!env.ASSETS) {
        return new Response('Static assets binding unavailable', { status: 503, headers: privateHeaders });
      }

      const assetResponse = await env.ASSETS.fetch(request);
      const headers = new Headers(assetResponse.headers);
      const policy = PUBLIC_UNAUTH.has(pathname) ? PUBLIC_CACHE_HEADERS : headersForNext(request);
      for (const [key, value] of Object.entries(policy)) {
        headers.set(key, value);
      }
      if (pathname === '/sw.js') {
        headers.set('Cache-Control', 'no-cache, no-store, must-revalidate');
        headers.set('Service-Worker-Allowed', '/');
      }
      const out = new Response(assetResponse.body, {
        status: assetResponse.status,
        statusText: assetResponse.statusText,
        headers,
      });
      return PUBLIC_UNAUTH.has(pathname) ? out : attachSlidingRenewal(request, out);
    } catch (error) {
      logError('worker.unhandled', { path: pathname, name: error?.name || 'Error' });
      return Response.json({ error: 'Our little universe hit a snag. Please try again.' }, { status: 500, headers: privateHeaders });
    }
  },
};
