import test from 'node:test';
import assert from 'node:assert/strict';
import { createHash, randomBytes, randomUUID } from 'node:crypto';
import { SqliteKvEngine } from '../cloudflare/kv-engine.js';
import { DoKvClient } from '../cloudflare/do-kv-client.js';
import { GitHubTogetherStore } from '../server/together-store.js';
import { RedisLocationStore } from '../server/location-store.js';
import { VaultPresence } from '../server/vault-presence.js';
import { handleGamesSession } from '../server/games-session-api.js';
import { sessionToken } from '../server/auth.js';

/** Minimal in-memory SQLite-compatible table matching SqliteKvEngine queries. */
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
      if (q.startsWith('SELECT MIN(EXPIRES_AT) AS NEXT_AT')) {
        let min = null;
        for (const row of rows.values()) {
          if (row.expires_at !== null) min = min === null ? row.expires_at : Math.min(min, row.expires_at);
        }
        return [{ next_at: min }];
      }
      throw new Error(`Unexpected SQL: ${query}`);
    },
  };
}

function makeDoClient(nowRef) {
  const engine = new SqliteKvEngine(makeFakeSql(), { now: () => nowRef.now });
  const stub = {
    kvGet: async k => engine.get(k),
    kvMGet: async ks => engine.mGet(ks),
    kvSet: async (k, v, o) => engine.set(k, v, o),
    kvDel: async ks => engine.del(ks),
    kvCas: async (k, e, v, ex) => engine.cas(k, e, v, ex),
    kvLocationStart: async (ok, pk, ov) => engine.locationStart(ok, pk, ov),
    kvLocationCas: async (ok, pk, eo, np, ex, cat) => engine.locationCas(ok, pk, eo, np, ex, cat),
  };
  return { engine, client: new DoKvClient(stub) };
}

test('SqliteKvEngine + DoKvClient supports TTL, NX, CAS, purgeExpired, and watch/multi retry', async () => {
  const clock = { now: 1_700_000_000_000 };
  const { engine, client } = makeDoClient(clock);

  assert.equal(await client.set('k1', 'v1', { EX: 10, NX: true }), 'OK');
  assert.equal(await client.set('k1', 'v2', { EX: 10, NX: true }), null);
  assert.equal(await client.get('k1'), 'v1');

  clock.now += 11_000;
  assert.equal(await client.get('k1'), null);
  assert.equal(await client.set('k1', 'v3', { EX: 60, NX: true }), 'OK');
  assert.equal(await client.get('k1'), 'v3');

  // Watch + multi CAS conflict detection
  await client.watch('k1');
  assert.equal(await client.get('k1'), 'v3');
  await client.set('k1', 'v4'); // concurrent write
  const conflict = await client.multi().set('k1', 'v5').exec();
  assert.equal(conflict, null);
  assert.equal(await client.get('k1'), 'v4');

  // Clean watch + multi succeeds
  await client.watch('k1');
  assert.equal(await client.get('k1'), 'v4');
  const ok = await client.multi().set('k1', 'v5').exec();
  assert.deepEqual(ok, ['OK']);
  assert.equal(await client.get('k1'), 'v5');

  await client.set('expiring', 'bye', { EX: 5 });
  clock.now += 6_000;
  assert.equal(engine.purgeExpired(), null);
  assert.equal(await client.get('expiring'), null);
});

test('GitHubTogetherStore hot actions work natively on DoKvClient without Redis or GitHub token', async () => {
  const clock = { now: Date.parse('2026-11-01T15:00:00Z') };
  const { client } = makeDoClient(clock);
  const secret = randomBytes(48).toString('hex');
  const base = {
    version: 1,
    hearts: { me: null, asechka: null },
    heartDays: {},
    heartOperations: {},
    heartVibes: {},
    messages: [],
    dailyPrompts: {},
    bucketList: [],
  };
  const store = new GitHubTogetherStore({
    token: () => '',
    secret: () => secret,
    now: () => clock.now,
    fallback: async () => JSON.stringify(base),
    redisClient: client,
    redisUrl: () => null,
  });

  assert.equal(store.writable, true);
  const heartOpId = randomUUID();
  const afterHeart = await store.change({
    action: 'sendHeart',
    from: 'me',
    operationId: heartOpId,
    vibe: 'thinking',
  });
  assert.equal(afterHeart.hearts.me.id, heartOpId);

  const msgId = randomUUID();
  const afterMsg = await store.change({
    action: 'sendMessage',
    actor: 'asnat',
    operationId: msgId,
    text: 'Hello from Cloudflare Durable Objects!',
  });
  assert.equal(afterMsg.messages.length, 1);
  assert.equal(afterMsg.messages[0].text, 'Hello from Cloudflare Durable Objects!');

  // Fresh read merges hot state from Durable Object
  const reread = await store.read({ fresh: true });
  assert.equal(reread.hearts.me.id, heartOpId);
  assert.equal(reread.messages.length, 1);
});

test('RedisLocationStore and VaultPresence run end-to-end on DoKvClient', async () => {
  const clock = { now: 1_700_000_000_000 };
  const { client } = makeDoClient(clock);
  const secret = randomBytes(48).toString('hex');
  const location = new RedisLocationStore({ client, url: null, secret: () => secret, now: () => clock.now });

  const started = await location.change({ action: 'start', actor: 'youssef' }, 'sess-y');
  assert.ok(started.token);
  assert.equal(started.people.find(p => p.actor === 'youssef').sharing, true);

  const updated = await location.change({
    action: 'update',
    actor: 'youssef',
    token: started.token,
    position: { latitude: 40.7128, longitude: -74.006, accuracy: 12, capturedAt: clock.now - 2000 },
  });
  const youssef = updated.people.find(p => p.actor === 'youssef');
  assert.equal(youssef.live, true);
  assert.equal(youssef.position.latitude, 40.7128);

  // Stale older location rejected with 409
  await assert.rejects(
    () => location.change({
      action: 'update',
      actor: 'youssef',
      token: started.token,
      position: { latitude: 40.7129, longitude: -74.006, accuracy: 12, capturedAt: clock.now - 5000 },
    }),
    err => err.status === 409
  );

  // VaultPresence challenge + join + authorize + leave
  const presence = new VaultPresence({ storage: location, now: () => clock.now });
  const vaultId = randomUUID();
  const pos = { latitude: 40.7128, longitude: -74.006, accuracy: 10, capturedAt: clock.now - 1000 };
  const created = await presence.create({ vaultId, actor: 'youssef', deviceId: 'device-youssef-000001', position: pos }, 'sess-y');
  const joined = await presence.change({
    action: 'join',
    actor: 'asnat',
    deviceId: 'device-asnat-00000002',
    challenge: created.challenge,
    secret: created.secret,
    position: pos,
  }, 'sess-a');
  assert.equal(joined.open, true);
  assert.equal(await presence.authorize(created.challenge, 'sess-a', vaultId), true);
  const left = await presence.change({
    action: 'leave',
    actor: 'asnat',
    deviceId: 'device-asnat-00000002',
    challenge: created.challenge,
    position: pos,
  }, 'sess-a');
  assert.equal(left.open, false);

  // Stop location sharing
  const stopped = await location.change({ action: 'stop', actor: 'youssef', token: started.token });
  assert.equal(stopped.people.find(p => p.actor === 'youssef').sharing, false);
});

test('handleGamesSession issues Cloudflare Workers wss:// socket URL when CLOUDFLARE_WORKERS=1', async () => {
  const saved = {
    SITE_PASSWORD: process.env.SITE_PASSWORD,
    SESSION_SECRET: process.env.SESSION_SECRET,
    GAMES_TOKEN_SECRET: process.env.GAMES_TOKEN_SECRET,
    CLOUDFLARE_WORKERS: process.env.CLOUDFLARE_WORKERS,
    GAMES_WS_URL: process.env.GAMES_WS_URL,
    REDIS_URL: process.env.REDIS_URL,
  };
  try {
    process.env.SITE_PASSWORD = 'cf-test-pass';
    process.env.SESSION_SECRET = randomBytes(48).toString('hex');
    process.env.GAMES_TOKEN_SECRET = randomBytes(48).toString('hex');
    process.env.CLOUDFLARE_WORKERS = '1';
    delete process.env.GAMES_WS_URL;
    delete process.env.REDIS_URL;

    const origin = 'https://asechka-website.youssef-elboraei-2010.workers.dev';
    const key = createHash('sha256').update(process.env.SESSION_SECRET + '\0' + process.env.SITE_PASSWORD).digest();
    const cookie = 'asechka_session=' + sessionToken(key);
    const req = new Request(`${origin}/api/games-session`, {
      method: 'POST',
      headers: {
        cookie,
        origin,
        'content-type': 'application/json',
        'x-asechka-games': '1',
      },
      body: JSON.stringify({ actor: 'youssef' }),
    });
    const res = await handleGamesSession(req);
    assert.equal(res.status, 200);
    const data = await res.json();
    assert.equal(data.url, 'wss://asechka-website.youssef-elboraei-2010.workers.dev/api/games-socket');
    assert.ok(data.ticket);
  } finally {
    for (const [k, v] of Object.entries(saved)) {
      if (v === undefined) delete process.env[k];
      else process.env[k] = v;
    }
  }
});
