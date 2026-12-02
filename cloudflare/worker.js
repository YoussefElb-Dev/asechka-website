import { authorize, privateHeaders } from '../server/auth.js';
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
import { DoKvClient } from './do-kv-client.js';
import { cfFetch } from './cf-fetch.js';

export { StateStoreDO } from './state-store-do.js';
export { GamesHubDO } from './games-hub-do.js';

const PUBLIC_UNAUTH = new Set(['/gate.css', '/gate.js', '/assets/favicon.svg']);
const PUBLIC_CACHE_HEADERS = {
  'Cache-Control': 'public, max-age=86400, s-maxage=86400, stale-while-revalidate=604800',
  'X-Robots-Tag': 'noindex, nofollow, noarchive',
  'Referrer-Policy': 'same-origin',
  'X-Content-Type-Options': 'nosniff',
  'X-Frame-Options': 'DENY',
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
let sharedTranslation = null;

function buildHandlers(env) {
  const kvClient = new DoKvClient(() => env.STATE_STORE.get(env.STATE_STORE.idFromName('global')));
  const fallback = assetFallback(env);
  const secret = () => env.SESSION_SECRET || process.env.SESSION_SECRET;
  const token = () => env.MUSIC_GITHUB_TOKEN || process.env.MUSIC_GITHUB_TOKEN;
  const geminiKey = () => env.GEMINI_API_KEY || process.env.GEMINI_API_KEY;

  if (!sharedTranslation) {
    sharedTranslation = createTranslationAPI({ key: () => process.env.GEMINI_API_KEY, fetcher: cfFetch });
  }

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

  return {
    together: createTogetherAPI({ favorites: togetherStore }),
    memories: createMemoriesAPI({ collection: memoriesStore }),
    music: createMusicAPI({ catalog: sharedMusicCatalog, store: musicStore }),
    journal: createJournalAPI({ collection: journalStore }),
    keepsakes: createKeepsakesAPI({ collection: keepsakesStore }),
    camera: createCameraAPI({ collection: cameraStore }),
    location: createLocationAPI({ store: locationStore }),
    vault: createVaultAPI({ collection: vaultStore, storage: locationStore, presence: vaultPresence }),
    translation: env.GEMINI_API_KEY && !process.env.GEMINI_API_KEY
      ? createTranslationAPI({ key: geminiKey, fetcher: cfFetch })
      : sharedTranslation,
    shakespeare: createShakespeareAPI({ collection: memoriesStore }),
  };
}

function getHandlers(env) {
  return buildHandlers(env);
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
  async fetch(request, env) {
    let pathname;
    try {
      pathname = decodeURIComponent(new URL(request.url).pathname);
    } catch {
      return new Response('Bad request', { status: 400, headers: privateHeaders });
    }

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
      return handleGamesSession(request);
    }

    // 3. Authenticated API endpoints
    if (pathname.startsWith('/api/')) {
      if (pathname === '/api/session' || pathname === '/api/logout') {
        const authRes = await authorize(request);
        if (authRes) return authRes;
      }
      const h = getHandlers(env);
      if (pathname === '/api/together' || pathname === '/api/together-photo' || pathname === '/api/daily-memory') {
        return h.together(request);
      }
      if (pathname === '/api/memories') return h.memories(request);
      if (pathname === '/api/music' || pathname === '/api/music-search') return h.music(request);
      if (pathname === '/api/journal') return h.journal(request);
      if (pathname === '/api/keepsakes') return h.keepsakes(request);
      if (pathname === '/api/camera') return h.camera(request);
      if (pathname === '/api/location') return h.location(request);
      if (pathname === '/api/vault') return h.vault(request);
      if (pathname === '/api/translation') return h.translation(request);
      if (pathname === '/api/shakespeare') return h.shakespeare(request);

      const denied = await authorize(request);
      if (denied) return denied;
      return Response.json({ error: 'Not found.' }, { status: 404, headers: privateHeaders });
    }

    // 4. Auth gate, /login, /welcome, /robots.txt, and static assets
    const denied = await authorize(request);
    if (denied) return denied;

    if (!env.ASSETS) {
      return new Response('Static assets binding unavailable', { status: 503, headers: privateHeaders });
    }

    const assetResponse = await env.ASSETS.fetch(request);
    const headers = new Headers(assetResponse.headers);
    const policy = PUBLIC_UNAUTH.has(pathname) ? PUBLIC_CACHE_HEADERS : headersForNext(request);
    for (const [key, value] of Object.entries(policy)) {
      headers.set(key, value);
    }
    return new Response(assetResponse.body, {
      status: assetResponse.status,
      statusText: assetResponse.statusText,
      headers,
    });
  },
};
