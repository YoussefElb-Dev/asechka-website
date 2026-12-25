import test from 'node:test';
import assert from 'node:assert/strict';
import { createHash, generateKeyPairSync, randomBytes, randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { authorize, sessionToken, maybeRenewSessionCookie, currentWidgetToken, verifyWidgetRequest, privateHeaders } from '../server/auth.js';
import { createTogetherAPI } from '../server/together-api.js';
import { GitHubTogetherStore } from '../server/together-store.js';
import { cameraKey, cameraKeys, sealFilm, openFilm } from '../server/camera-store.js';
import { RedisLocationStore } from '../server/location-store.js';
import { createTranslationAPI } from '../server/translation-api.js';
import { createHealthAPI, APP_VERSION } from '../server/health-api.js';
import { createBackupAPI } from '../server/backup-api.js';
import { PushService, signVapidJwt, encryptWebPushPayload, validateSubscription } from '../server/push-service.js';
import { createPushAPI } from '../server/push-api.js';
import { SqliteKvEngine } from '../cloudflare/kv-engine.js';
import { DoKvClient } from '../cloudflare/do-kv-client.js';
import { readReleaseNotes } from '../scripts/read-release-notes.mjs';

function makeFakeSql() {
  const rows = new Map();
  return {
    exec(query, ...params) {
      const q = query.trim().toUpperCase();
      if (q.startsWith('CREATE ')) return [];
      if (q.startsWith('SELECT V, EXPIRES_AT FROM KV WHERE K = ?')) {
        const row = rows.get(params[0]);
        return row ? [{ v: row.v, expires_at: row.expires_at }] : [];
      }
      if (q.startsWith('SELECT K, V, EXPIRES_AT FROM KV WHERE K LIKE ?')) {
        const prefix = String(params[0]).replace(/%$/, '');
        const out = [];
        for (const [k, row] of rows) {
          if (k.startsWith(prefix)) out.push({ k, v: row.v, expires_at: row.expires_at });
        }
        return out;
      }
      if (q.startsWith('INSERT INTO KV (K, V, EXPIRES_AT) VALUES (?, ?, NULL)')) {
        rows.set(params[0], { v: params[1], expires_at: null });
        return [];
      }
      if (q.startsWith('INSERT INTO KV (K, V, EXPIRES_AT) VALUES (?, ?, ?)')) {
        rows.set(params[0], { v: params[1], expires_at: params[2] });
        return [];
      }
      if (q.startsWith('DELETE FROM KV WHERE K = ?')) {
        rows.delete(params[0]);
        return [];
      }
      if (q.startsWith('DELETE FROM KV WHERE EXPIRES_AT IS NOT NULL AND EXPIRES_AT <= ?')) {
        const cutoff = Number(params[0]);
        for (const [k, row] of rows) {
          if (row.expires_at !== null && Number(row.expires_at) <= cutoff) rows.delete(k);
        }
        return [];
      }
      throw new Error(`Unexpected SQL: ${query}`);
    },
  };
}

function makeDoClient(nowRef, broadcasts = []) {
  const engine = new SqliteKvEngine(makeFakeSql(), { now: () => nowRef.now });
  const stub = {
    kvGet: async k => engine.get(k),
    kvMGet: async ks => engine.mGet(ks),
    kvSet: async (k, v, o) => {
      const res = engine.set(k, v, o);
      if (res === 'OK' && (k.endsWith(':hot') || k.startsWith('asechka:snapshot:'))) broadcasts.push(k);
      return res;
    },
    kvDel: async ks => engine.del(ks),
    kvCas: async (k, e, v, ex) => {
      const res = engine.cas(k, e, v, ex);
      if (res === 1 && (k.endsWith(':hot') || k.startsWith('asechka:snapshot:'))) broadcasts.push(k);
      return res;
    },
    kvIncrWindow: async (k, w, l) => engine.incrWindow(k, w, l),
    kvListPrefix: async p => engine.listByPrefix(p),
    kvLocationStart: async (ok, pk, ov) => engine.locationStart(ok, pk, ov),
    kvLocationCas: async (ok, pk, eo, np, ex, cat) => engine.locationCas(ok, pk, eo, np, ex, cat),
  };
  return { engine, client: new DoKvClient(stub) };
}

function makeCookie(now = Date.now()) {
  const key = createHash('sha256').update(process.env.SESSION_SECRET + '\0' + process.env.SITE_PASSWORD).digest();
  return 'asechka_session=' + sessionToken(key, now);
}

test('P0: widget endpoint rejects static header, accepts signed widgetToken, and scopes POST to sendHeart', async t => {
  const saved = { SITE_PASSWORD: process.env.SITE_PASSWORD, SESSION_SECRET: process.env.SESSION_SECRET, ALLOW_LEGACY_WIDGET_KEY: process.env.ALLOW_LEGACY_WIDGET_KEY };
  try {
    process.env.SITE_PASSWORD = 'prod-pass';
    process.env.SESSION_SECRET = randomBytes(48).toString('hex');
    delete process.env.ALLOW_LEGACY_WIDGET_KEY;

    const clock = { now: Date.parse('2026-12-05T18:00:00Z') };
    t.mock.timers.enable({ apis: ['Date'], now: clock.now });
    const broadcasts = [];
    const { client } = makeDoClient(clock, broadcasts);
    const base = { version: 1, bucketList: [], hearts: { me: null, asechka: null }, heartDays: {}, messages: [] };
    const store = new GitHubTogetherStore({
      token: () => '',
      secret: () => process.env.SESSION_SECRET,
      now: () => clock.now,
      fallback: async () => JSON.stringify(base),
      redisClient: client,
      redisUrl: () => null,
    });
    const api = createTogetherAPI({ favorites: store, now: () => new Date(clock.now) });

    // Static legacy key is rejected by default
    const legacyRes = await api(new Request('https://asechka.example/api/together?actor=asnat', {
      headers: { 'x-asechka-widget-key': 'asechka-ios-widget-v1', accept: 'application/json' },
    }));
    assert.equal(legacyRes.status, 401);

    // Authenticated session receives signed widgetToken
    const cookie = makeCookie(clock.now);
    const authedRes = await api(new Request('https://asechka.example/api/together?actor=asnat', {
      headers: { cookie, accept: 'application/json' },
    }));
    assert.equal(authedRes.status, 200);
    const authedBody = await authedRes.json();
    assert.ok(authedBody.widgetToken, 'Expected signed widgetToken on authenticated together read');

    // Signed token works for widget snapshot GET
    const widgetGet = await api(new Request('https://asechka.example/api/together?actor=asnat&actorKnown=1', {
      headers: { 'x-asechka-widget-token': authedBody.widgetToken, accept: 'application/json' },
    }));
    assert.equal(widgetGet.status, 200);
    const snap = await widgetGet.json();
    assert.equal(snap.actor, 'asnat');

    // Signed token allows interactive quick-heart POST and triggers kvCas sync broadcast
    const widgetHeart = await api(new Request('https://asechka.example/api/together', {
      method: 'POST',
      headers: {
        'x-asechka-widget-token': authedBody.widgetToken,
        'x-asechka-together': '1',
        'content-type': 'application/json',
        accept: 'application/json',
      },
      body: JSON.stringify({ action: 'sendHeart', count: 1, operationId: randomUUID() }),
    }));
    assert.equal(widgetHeart.status, 200);
    assert.ok(broadcasts.some(k => k.endsWith(':hot')), 'kvCas write must broadcast live WebSocket sync');

    // Signed token cannot perform arbitrary non-heart writes
    const widgetForbidden = await api(new Request('https://asechka.example/api/together', {
      method: 'POST',
      headers: {
        'x-asechka-widget-token': authedBody.widgetToken,
        'x-asechka-together': '1',
        'content-type': 'application/json',
        accept: 'application/json',
      },
      body: JSON.stringify({ action: 'removeItem', id: randomUUID(), expectedRevision: null, operationId: randomUUID() }),
    }));
    assert.equal(widgetForbidden.status, 403);
    assert.ok(verifyWidgetRequest(new Request('https://asechka.example/', { headers: { 'x-asechka-widget-token': currentWidgetToken('youssef', clock.now) } }), clock.now));
  } finally {
    for (const [k, v] of Object.entries(saved)) {
      if (v === undefined) delete process.env[k];
      else process.env[k] = v;
    }
  }
});

test('P0: security headers, sliding session renewal, per-person passwords, and distributed DO rate limiting', async () => {
  const saved = {
    SITE_PASSWORD: process.env.SITE_PASSWORD,
    SITE_PASSWORD_ASNAT: process.env.SITE_PASSWORD_ASNAT,
    SITE_PASSWORD_YOUSSEF: process.env.SITE_PASSWORD_YOUSSEF,
    SESSION_SECRET: process.env.SESSION_SECRET,
  };
  try {
    process.env.SITE_PASSWORD = 'shared-code';
    process.env.SITE_PASSWORD_ASNAT = 'asnat-secret-code';
    process.env.SESSION_SECRET = randomBytes(48).toString('hex');

    assert.ok(privateHeaders['Content-Security-Policy']);
    assert.ok(privateHeaders['Strict-Transport-Security']);
    assert.ok(privateHeaders['Permissions-Policy']);

    const clock = { now: 1_750_000_000_000 };
    const { client } = makeDoClient(clock);
    const rateLimiter = async (bucket, win, limit) => (await client.incrWindow(`rl:${bucket}`, win, limit)).allowed;

    // Dedicated Asnat password unlocks and returns actor hint
    const loginReq = new Request('https://asechka.example/api/session', {
      method: 'POST',
      headers: { origin: 'https://asechka.example', accept: 'application/json', 'content-type': 'application/x-www-form-urlencoded', 'cf-connecting-ip': '203.0.113.5' },
      body: new URLSearchParams({ password: 'asnat-secret-code' }),
    });
    const loginRes = await authorize(loginReq, { rateLimiter });
    assert.equal(loginRes.status, 200);
    const loginData = await loginRes.json();
    assert.equal(loginData.actor, 'asnat');
    const cookie = loginRes.headers.get('set-cookie').split(';')[0];

    // Fresh cookie does not renew yet; cookie past half lifetime renews automatically
    const freshRenew = maybeRenewSessionCookie(new Request('https://asechka.example/', { headers: { cookie } }), Date.now());
    assert.equal(freshRenew, null);
    const oldRenew = maybeRenewSessionCookie(new Request('https://asechka.example/', { headers: { cookie } }), Date.now() + 4 * 24 * 60 * 60 * 1000);
    assert.match(oldRenew || '', /^asechka_session=/);

    // Distributed DO rate limit enforces 10/min cap
    for (let i = 0; i < 9; i++) {
      const r = await authorize(new Request('https://asechka.example/api/session', {
        method: 'POST',
        headers: { origin: 'https://asechka.example', accept: 'application/json', 'content-type': 'application/x-www-form-urlencoded', 'cf-connecting-ip': '203.0.113.5' },
        body: new URLSearchParams({ password: 'shared-code' }),
      }), { rateLimiter });
      assert.equal(r.status, 200);
    }
    const blocked = await authorize(new Request('https://asechka.example/api/session', {
      method: 'POST',
      headers: { origin: 'https://asechka.example', accept: 'application/json', 'content-type': 'application/x-www-form-urlencoded', 'cf-connecting-ip': '203.0.113.5' },
      body: new URLSearchParams({ password: 'shared-code' }),
    }), { rateLimiter });
    assert.equal(blocked.status, 429);
  } finally {
    for (const [k, v] of Object.entries(saved)) {
      if (v === undefined) delete process.env[k];
      else process.env[k] = v;
    }
  }
});

test('P0: DATA_ENCRYPTION_KEY splits data crypto from SESSION_SECRET with zero-downtime rotation', () => {
  const saved = {
    SESSION_SECRET: process.env.SESSION_SECRET,
    DATA_ENCRYPTION_KEY: process.env.DATA_ENCRYPTION_KEY,
    DATA_ENCRYPTION_KEY_PREVIOUS: process.env.DATA_ENCRYPTION_KEY_PREVIOUS,
  };
  try {
    const legacySecret = randomBytes(48).toString('hex');
    const newKey = randomBytes(48).toString('hex');
    const rotatedKey = randomBytes(48).toString('hex');

    // Encrypt under legacy SESSION_SECRET
    process.env.SESSION_SECRET = legacySecret;
    delete process.env.DATA_ENCRYPTION_KEY;
    delete process.env.DATA_ENCRYPTION_KEY_PREVIOUS;
    const sealedLegacy = sealFilm(Buffer.from('hello film'), cameraKey(legacySecret));

    // Introduce dedicated DATA_ENCRYPTION_KEY — legacy data still decrypts seamlessly
    process.env.DATA_ENCRYPTION_KEY = newKey;
    assert.equal(openFilm(sealedLegacy, cameraKeys(process.env.SESSION_SECRET)).toString('utf8'), 'hello film');

    // Seal new data under newKey, then rotate DATA_ENCRYPTION_KEY -> rotatedKey with PREVIOUS = newKey
    const sealedNew = sealFilm(Buffer.from('new frame'), cameraKeys(process.env.SESSION_SECRET)[0]);
    process.env.DATA_ENCRYPTION_KEY_PREVIOUS = newKey;
    process.env.DATA_ENCRYPTION_KEY = rotatedKey;
    assert.equal(openFilm(sealedNew, cameraKeys(process.env.SESSION_SECRET)).toString('utf8'), 'new frame');
    assert.equal(openFilm(sealedLegacy, cameraKeys(process.env.SESSION_SECRET)).toString('utf8'), 'hello film');

    // RedisLocationStore also survives rotation
    const loc = new RedisLocationStore({ secret: () => process.env.SESSION_SECRET });
    const cipher = loc.seal({ ok: true });
    assert.deepEqual(loc.open(cipher), { ok: true });
  } finally {
    for (const [k, v] of Object.entries(saved)) {
      if (v === undefined) delete process.env[k];
      else process.env[k] = v;
    }
  }
});

test('P1: /api/health, /api/backup, configurable GEMINI_MODELS, and RFC 8291/8292 Web Push', async t => {
  const saved = { SITE_PASSWORD: process.env.SITE_PASSWORD, SESSION_SECRET: process.env.SESSION_SECRET };
  try {
    process.env.SITE_PASSWORD = 'health-pass';
    process.env.SESSION_SECRET = randomBytes(48).toString('hex');
    const clock = { now: Date.parse('2026-12-05T18:00:00Z') };
    t.mock.timers.enable({ apis: ['Date'], now: clock.now });
    const { client } = makeDoClient(clock);
    const cookie = makeCookie(clock.now);

    // Health endpoint: unauthenticated minimal vs authenticated full checks
    const health = createHealthAPI({ kv: client, env: () => ({ SITE_PASSWORD: 'x', SESSION_SECRET: process.env.SESSION_SECRET, CLOUDFLARE_WORKERS: '1' }), now: () => clock.now });
    const anonHealth = await health(new Request('https://asechka.example/api/health'));
    assert.equal(anonHealth.status, 200);
    const anonJson = await anonHealth.json();
    assert.equal(anonJson.version, APP_VERSION);
    assert.equal(anonJson.checks, undefined);

    const authHealth = await health(new Request('https://asechka.example/api/health', { headers: { cookie } }));
    assert.equal(authHealth.status, 200);
    const authJson = await authHealth.json();
    assert.equal(authJson.checks.stateStore, 'ok');
    const expired = await health(new Request('https://asechka.example/api/health', {
      headers: { cookie: makeCookie(clock.now - 8 * 24 * 60 * 60 * 1000) },
    }));
    assert.equal((await expired.json()).checks, undefined, 'Expired sessions must not receive detailed health');
    assert.equal(authJson.runtime, 'cloudflare-workers');

    // Backup endpoint
    const backup = createBackupAPI({
      together: { read: async () => ({ version: 1, bucketList: [], hearts: { me: null, asechka: null }, heartDays: {} }) },
      memories: { read: async () => ({ version: 1, quotes: [{ text: 'Always' }], photos: [] }) },
      music: { read: async () => ({ version: 1, tracks: [] }) },
      keepsakes: { read: async () => ({ version: 1, letters: [], littleThings: [] }) },
      journal: { read: async () => ({ version: 1, jokes: [] }) },
      camera: { read: async () => ({ version: 1, rolls: [] }) },
      now: () => new Date(clock.now),
    });
    assert.equal((await backup(new Request('https://asechka.example/api/backup'))).status, 401);
    const backupRes = await backup(new Request('https://asechka.example/api/backup', { headers: { cookie } }));
    assert.equal(backupRes.status, 200);
    assert.match(backupRes.headers.get('content-disposition') || '', /asechka-keepsake-backup-2026-12-05\.json/);
    const archive = await backupRes.json();
    assert.equal(archive.format, 'asechka-keepsake-backup-v1');
    assert.equal(archive.memories.quotes[0].text, 'Always');

    // Configurable GEMINI_MODELS override
    const trans = createTranslationAPI({
      key: () => 'fake-key',
      models: () => 'gemini-custom-flash,gemini-2.5-flash',
      fetcher: async () => Response.json({ models: [{ name: 'models/gemini-custom-flash', supportedGenerationMethods: ['generateContent'] }] }),
    });
    const transRes = await trans(new Request('https://asechka.example/api/translation', { headers: { cookie, accept: 'application/json' } }));
    const transJson = await transRes.json();
    assert.equal(transJson.ready, true);
    assert.equal(transJson.model, 'gemini-custom-flash');

    // Self-hosted Web Push VAPID JWT + RFC 8291 encryption + /api/push subscribe/dispatch
    const vapidPair = generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
    const vapidPubJwk = vapidPair.publicKey.export({ format: 'jwk' });
    const vapidPrivJwk = vapidPair.privateKey.export({ format: 'jwk' });
    const vapidPub = Buffer.concat([Buffer.from([0x04]), Buffer.from(vapidPubJwk.x, 'base64url'), Buffer.from(vapidPubJwk.y, 'base64url')]).toString('base64url');
    const vapidPriv = Buffer.from(vapidPrivJwk.d, 'base64url').toString('base64url');

    const userPair = generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
    const userPubJwk = userPair.publicKey.export({ format: 'jwk' });
    const p256dh = Buffer.concat([Buffer.from([0x04]), Buffer.from(userPubJwk.x, 'base64url'), Buffer.from(userPubJwk.y, 'base64url')]).toString('base64url');
    const authSecret = randomBytes(16).toString('base64url');
    const sub = { endpoint: 'https://push.example/sub/123', keys: { p256dh, auth: authSecret } };
    assert.ok(validateSubscription(sub));

    const jwt = await signVapidJwt({ audience: 'https://push.example', subject: 'mailto:love@asechka.app', publicKey: vapidPub, privateKey: vapidPriv, now: clock.now });
    assert.equal(jwt.split('.').length, 3);
    const encrypted = await encryptWebPushPayload(JSON.stringify({ title: 'Hi' }), p256dh, authSecret);
    assert.ok(encrypted.length > 86);

    let pushedUrl = '';
    const pushService = new PushService({
      kv: client,
      secret: () => process.env.SESSION_SECRET,
      vapidPublicKey: () => vapidPub,
      vapidPrivateKey: () => vapidPriv,
      fetcher: async (url, opts) => {
        pushedUrl = url;
        assert.match(opts.headers.Authorization, /^vapid t=/);
        assert.equal(opts.headers['Content-Encoding'], 'aes128gcm');
        return new Response('', { status: 201 });
      },
      now: () => clock.now,
    });
    const pushApi = createPushAPI({ service: pushService });
    const subRes = await pushApi(new Request('https://asechka.example/api/push', {
      method: 'POST',
      headers: { cookie, origin: 'https://asechka.example', 'content-type': 'application/json', 'x-asechka-push': '1' },
      body: JSON.stringify({ action: 'subscribe', actor: 'asnat', subscription: sub }),
    }));
    assert.equal(subRes.status, 200);
    const notifyRes = await pushService.notifyPartner({ fromActor: 'youssef', title: 'Heart', body: 'Thinking of you' });
    assert.equal(notifyRes.sent, 1);
    assert.equal(pushedUrl, 'https://push.example/sub/123');
  } finally {
    for (const [k, v] of Object.entries(saved)) {
      if (v === undefined) delete process.env[k];
      else process.env[k] = v;
    }
  }
});

test('P2/P3/P4: PWA assets, web shell, Web Games, mobile hardening, and CHANGELOG release notes', async () => {
  const manifest = JSON.parse(await readFile(new URL('../dist/manifest.webmanifest', import.meta.url), 'utf8'));
  assert.equal(manifest.display, 'standalone');
  const sw = await readFile(new URL('../dist/sw.js', import.meta.url), 'utf8');
  assert.match(sw, /addEventListener\('push'/);
  const gamesHtml = await readFile(new URL('../dist/games.html', import.meta.url), 'utf8');
  assert.match(gamesHtml, /games\.js/);
  const iosPlist = await readFile(new URL('../mobile/ios/Info.plist', import.meta.url), 'utf8');
  assert.ok(!iosPlist.includes('UIFileSharingEnabled'), 'UIFileSharingEnabled must be removed from iOS Info.plist');
  const iosApp = await readFile(new URL('../mobile/ios/Sources/AsechkaApp.swift', import.meta.url), 'utf8');
  assert.ok(!iosApp.includes('"appearance"') && iosApp.includes('preferredColorScheme(.light)'), 'iOS app is light-only: no appearance setting, always the light palette');
  const iosWidgets = await readFile(new URL('../mobile/ios/Widgets/AsechkaWidgets.swift', import.meta.url), 'utf8');
  assert.ok(!iosWidgets.includes('asechka-ios-widget-v1'), 'Static widget key must be replaced with signed widget token');
  assert.ok(iosWidgets.includes('SendQuickHeartIntent'), 'Interactive widget heart intent present');
  const proguard = await readFile(new URL('../mobile/android/app/proguard-rules.pro', import.meta.url), 'utf8');
  assert.match(proguard, /UniverseWidgets/);
  const notes = await readReleaseNotes('3.2.0');
  assert.match(notes, /^Asechka 3\.2\.0:/);
});