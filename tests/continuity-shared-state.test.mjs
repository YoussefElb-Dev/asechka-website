import test from 'node:test';
import assert from 'node:assert/strict';
import { createHash, randomUUID } from 'node:crypto';
import { sessionToken } from '../server/auth.js';
import { createTogetherAPI } from '../server/together-api.js';
import { GitHubMemoriesStore } from '../server/memories-store.js';
import { createMemoriesAPI } from '../server/memories-api.js';
import { DoKvClient } from '../cloudflare/do-kv-client.js';
import { GitHubTogetherStore, TogetherError, changeTogether, checkedTogetherChange } from '../server/together-store.js';

const secret = 'isolated-continuity-fixture-session-only';
Object.assign(process.env, { SESSION_SECRET: secret, SITE_PASSWORD: 'fixture', SITE_PASSWORD_ASNAT: '',
  SITE_PASSWORD_YOUSSEF: '', DATA_ENCRYPTION_KEY: '', DATA_ENCRYPTION_KEY_PREVIOUS: '', REDIS_URL: '' });
const key = createHash('sha256').update(secret + '\0fixture').digest();
const origin = 'https://fixture.invalid';
function request(route, body) {
  const cookie = ['asechka_session', sessionToken(key)].join('=');
  return new Request(origin + '/api/' + route, { method: 'POST', body: JSON.stringify(body),
    headers: { origin, cookie, 'content-type': 'application/json', [`x-asechka-${route}`]: '1' } });
}
const base = {
  version: 1, bucketList: [], hearts: { me: null, asechka: null }, heartDays: {},
  messages: [], dailyPrompts: {}, customPrompts: [], dateIdeas: [], voiceNotes: [],
};

test('hot actions require compare-and-set when Redis cannot provide WATCH/MULTI', async () => {
  let writes = 0;
  const client = { get: async () => null, set: async () => { writes++; return 'OK'; } };
  const store = new GitHubTogetherStore({ redisClient: client, token: () => '', fallback: async () => JSON.stringify(base) });

  await assert.rejects(
    store.change({ action: 'setStatusNote', operationId: '0d94b0a0-5315-4ab3-8cf6-c722a7691a03', from: 'me', text: 'Fixture' }),
    error => error.status === 503,
  );
  assert.equal(writes, 0);
});

test('same message operation ID with different text or message mode returns a conflict', () => {
  const change = checkedTogetherChange({ action: 'sendMessage', operationId: 'f044f378-b8b5-4fc5-b803-2a53ce4a4219', actor: 'asnat', text: 'Fixture original', mode: 'jar' });
  const saved = changeTogether(base, change, new Date('2026-12-18T12:00:00.000Z')).data;
  for (const replay of [
    checkedTogetherChange({ ...change, text: 'Fixture altered' }),
    checkedTogetherChange({ ...change, mode: 'once' }),
  ]) assert.throws(() => changeTogether(saved, replay, new Date('2026-12-18T12:00:01.000Z')), error => error.status === 409);
});

test('voice audio retry with the same ID is stable and altered bytes conflict', async () => {
  const values = new Map();
  const client = {
    async get(key) { return values.get(key) ?? null; },
    async set(key, value, options = {}) { if (options.NX && values.has(key)) return null; values.set(key, value); return 'OK'; },
  };
  const store = new GitHubTogetherStore({ redisClient: client, token: () => '' });
  const id = 'd7f9c0a1-7d16-4fb3-9fd1-07aa55e1e012';
  const first = Buffer.alloc(96, 11).toString('base64');
  await store.saveVoiceAudio(id, 'audio/mp4', first);
  await store.saveVoiceAudio(id, 'audio/mp4', first);
  await assert.rejects(store.saveVoiceAudio(id, 'audio/mp4', Buffer.alloc(96, 12).toString('base64')), error => error.status === 409);
  const audio = await store.readVoiceAudio(id);
  assert.equal(audio.bytes.toString('base64'), first);
});

function storage() {
  const values = new Map();
  const stub = {
    kvGet: async k => values.get(k) ?? null,
    async kvSet(k, v, options) {
      if (options.NX && values.has(k)) return null;
      values.set(k, v); return 'OK';
    },
    async kvCas(k, expected, v) {
      if ((values.get(k) ?? '') !== expected) return 0;
      values.set(k, v); return 1;
    },
    async kvDel(keys) { for (const k of keys) values.delete(k); },
  };
  const client = new DoKvClient(stub);
  function store() {
    return new GitHubTogetherStore({ token: () => '', redisUrl: () => null, redisClient: client,
      redisPrefix: 'fixture', now: () => Date.parse('2026-12-18T12:00:00.000Z'), secret: () => secret, fallback: async () => JSON.stringify(base),
      fetcher: async () => { throw new Error('no network'); } });
  }
  return { store, values, stub };
}
const voice = () => ({ action: 'sendVoiceNote', operationId: randomUUID(), actor: 'asnat', durationSec: 3,
  caption: 'Fixture', audio: 'data:audio/wav;base64,' + Buffer.alloc(120, 7).toString('base64') });
const heart = () => ({ action: 'sendHeart', from: 'me', operationId: randomUUID(), count: 2 });

test('concurrent sends and retries across handlers store and notify once per logical action', async () => {
  const { store } = storage(), events = [];
  const post = body => createTogetherAPI({ favorites: store(), onNotify: e => events.push(e.action) })(request('together', body));
  for (const body of [heart(), { action: 'sendMessage', actor: 'asnat', operationId: randomUUID(), text: 'test', mode: 'jar' }, voice()]) {
    const responses = await Promise.all([post(body), post(body)]);
    for (const res of responses) assert.equal(res.status, 200);
    assert.equal((await post(body)).status, 200);
    assert.equal(events.filter(action => action === body.action).length, 1, body.action);
  }
  const state = await store().read({ fresh: true });
  assert.equal(state.voiceNotes.length, 1);
  assert.equal(state.messages.length, 1);
  assert.equal(Object.values(state.heartDays)[0].me, 2);
});

test('durable voice storage is mandatory and metadata conflicts cannot replace original audio', async () => {
  const unconfigured = new GitHubTogetherStore({ token: () => 'fixture', redisUrl: () => null,
    fetcher: async () => { throw new Error('no network'); } });
  await assert.rejects(unconfigured.saveVoiceAudio(randomUUID(), 'audio/wav', Buffer.alloc(120).toString('base64')), { status: 503 });
  const { store, values } = storage(), input = voice();
  await store().change(input);
  const original = new Map(values);
  await assert.rejects(store().change({ ...input, caption: 'different' }), { status: 409 });
  await assert.rejects(store().change({ ...input, audio: 'data:audio/wav;base64,' + Buffer.alloc(120, 9).toString('base64') }), { status: 409 });
  assert.deepEqual(values, original);
});

test('an unreadable hot record cannot be overwritten even when the ref is fresh', async () => {
  const { store, values } = storage();
  const instance = store();
  instance.token = () => 'synthetic';
  values.set(instance.hotKey(), 'enc:unreadable');
  await assert.rejects(instance.change(heart()), error => error.status === 503);
  assert.equal(values.get(instance.hotKey()), 'enc:unreadable');
});

test('a shared DO client re-reads after CAS conflict and keeps both simultaneous hearts', async () => {
  const { store } = storage();
  await Promise.all([store().change(heart()), store().change(heart())]);
  const read = await store().read({ fresh: true });
  assert.equal(Object.values(read.heartDays)[0].me, 4);
  assert.equal(Object.keys(read.heartOperations).length, 2);
});

// A detached branch fixture. Only the local object's state changes; no HTTP or Git process.
function branch(instance, seed, onPublish = async () => {}) {
  const sha = '1'.repeat(40);
  let state = seed, pending, publishes = 0;
  instance.token = () => 'fixture';
  instance.jsonFile = async () => structuredClone(state);
  instance.github = async (path, method, body) => {
    if (path === '/git/ref/heads/main') return { object: { sha } };
    if (path.startsWith('/git/commits/')) return { tree: { sha } };
    if (path === '/git/trees') pending = JSON.parse(body.tree[0].content);
    if (method === 'PATCH') { state = pending; publishes++; await onPublish(); }
    return { sha };
  };
  return () => ({ state, publishes });
}

test('Git tree retry preserves a concurrent heart after the branch moves', async () => {
  const { store } = storage();
  let data = structuredClone(base), head = '1'.repeat(40), pending, patched = false, patches = 0;
  const instance = store();
  instance.token = () => 'fixture';
  instance.github = async (path, method, body) => {
    if (path === '/git/ref/heads/main') return { object: { sha: head } };
    if (path.startsWith('/git/commits/')) return { tree: { sha: head } };
    if (path === '/git/trees') { pending = JSON.parse(body.tree[0].content); return { sha: head }; }
    if (path === '/git/commits' && method === 'POST') return { sha: head };
    if (path === '/git/refs/heads/main' && method === 'PATCH') {
      patches++;
      if (!patched) { patched = true; data = changeTogether(data, checkedTogetherChange(heart()), new Date('2026-12-18T12:00:00.000Z')).data; head = '2'.repeat(40); throw new TogetherError('race', 409); }
      data = pending;
      return {};
    }
    throw new Error(path);
  };
  instance.jsonFile = async () => structuredClone(data);
  await instance.change({ action:'saveItem', id:randomUUID(), operationId:randomUUID(), expectedRevision:null,
    completed:false, title:'Fixture', note:'', place:'' });
  assert.equal(patches, 2);
  assert.equal(data.bucketList.length, 1);
  assert.equal(data.heartDays['2026-12-18'].me, 2);
});

test('retry of an added photo is acknowledged once across branch reads without duplicate notification', async () => {
  const collection = new GitHubMemoriesStore({ redisUrl: () => null, fetcher: async () => { throw new Error('no network'); } });
  const current = branch(collection, { version: 1, photos: [], quotes: [] });
  const events = [];
  const api = createMemoriesAPI({ collection, onNotify: e => events.push(e.actor) });
  const input = { action: 'addPhoto', operationId: randomUUID(), author: 'asnat', caption: 'Fixture', date: '2026-12-18',
    photo: 'data:image/jpeg;base64,' + Buffer.from('ffd8ffc0000b080001000101011100ffda0008010100003f003fffd9','hex').toString('base64') };
  for (let i = 0; i < 2; i++) assert.equal((await api(request('memories', input))).status, 200);
  assert.equal(current().publishes, 1);
  assert.equal(current().state.photos.length, 1);
  assert.deepEqual(events, ['asnat']);
});

test('unreadable snapshot reads are errors, never successful base-only state', async () => {
  const { store, values } = storage();
  const instance = store();
  values.set(instance.hotKey(), 'enc:unreadable');
  await assert.rejects(instance.read({ fresh: true }), error => error.status === 503);
});

test('a voice upload cannot be read without committed metadata after a failed send', async () => {
  const { store, stub } = storage();
  const input = voice();
  const api = createTogetherAPI({ favorites: store() });
  const get = () => api(new Request(origin + '/api/together?voiceNote=' + input.operationId,
    { headers: request('together', input).headers }));
  const cas = stub.kvCas;
  stub.kvCas = async () => { throw new Error('not saved'); };
  assert.equal((await api(request('together', input))).status, 503);
  assert.equal((await get()).status, 404);
  stub.kvCas = cas;
  assert.equal((await api(request('together', input))).status, 200);
  assert.equal((await get()).status, 200);
});

test('a stale hot list cannot resurrect removed plans, even after a newer heart', async () => {
  const { store } = storage();
  const instance = store();
  const current = branch(instance, base);
  const plan = { action: 'saveItem', operationId: randomUUID(), id: randomUUID(), expectedRevision: null,
    completed: false, title: 'Fixture', note: '', place: '' };
  await instance.change(plan);
  await store().change(heart());
  const remove = { action: 'removeItem', id: plan.id, expectedRevision: plan.operationId, operationId: randomUUID() };
  await instance.change(remove);
  await store().change(heart());
  await instance.change(remove);
  const latest = await instance.read({ fresh: true });
  assert.deepEqual(latest.bucketList, []);
  assert.deepEqual(current().state.bucketList, []);
  assert.equal(current().publishes, 2);
  assert.equal(latest.heartDays['2026-12-18'].me, 4);
});

test('a plan save preserves a heart arriving after its branch read and before cache update', async () => {
  const { store } = storage();
  const instance = store();
  const current = branch(instance, base, () => store().change(heart()));
  await instance.change({ action: 'saveItem', operationId: randomUUID(), id: randomUUID(), expectedRevision: null,
    completed: false, title: 'Fixture', note: '', place: '' });
  assert.equal(current().state.bucketList.length, 1);
  const latest = await instance.read({ fresh: true });
  assert.equal(Object.values(latest.heartDays)[0]?.me, 2);
  assert.equal(latest.bucketList.length, 1);
});

test('a removed voice send cannot recreate metadata or replace missing bytes', async () => {
  const { store, values } = storage();
  const input = voice();
  await store().change(input);
  await store().change({ action: 'removeVoiceNote', id: input.operationId, actor: input.actor, operationId: randomUUID() });
  const original = new Map(values);
  await assert.rejects(store().change(input), { status: 409 });
  assert.deepEqual(values, original);
  assert.equal((await store().read({ fresh: true })).voiceNotes.length, 0);
});

test('invalid shared records and CAS failures do not fall back to writes on the branch', async () => {
  const { store, stub, values } = storage();
  const instance = store();
  let writes = 0;
  instance.token = () => 'synthetic';
  instance.baseTogether = async () => structuredClone(base);
  instance.github = async () => { writes++; throw new Error('no Git'); };
  for (const invalid of ['enc:unreadable', 'plain:[]', 'plain:{}', 'plain:{"heartDays":"bad"}']) {
    values.set(instance.hotKey(), invalid);
    await assert.rejects(instance.change(heart()), { status: 503 });
    await assert.rejects(instance.read({ fresh: true }), { status: 503 });
    assert.equal(values.get(instance.hotKey()), invalid);
  }
  values.clear();
  stub.kvCas = async () => 0;
  await assert.rejects(instance.change(heart()), { status: 503 });
  stub.kvCas = async () => { throw new Error('offline'); };
  await assert.rejects(instance.change(heart()), { status: 503 });
  assert.equal(writes, 0);
});

test('Redis retries both WATCH collision forms and rejects an unconfirmed transaction', async () => {
  let attempts = 0, value = null;
  const redisClient = {
    watch: async () => 'OK', unwatch: async () => 'OK', get: async () => value,
    multi() {
      return { set: (_, input) => ({ exec: async () => {
        if (++attempts === 1) throw Object.assign(new Error('changed'), { name: 'WatchError' });
        if (attempts === 2) return null;
        if (attempts === 3) { value = input; return ['OK']; }
        return [null];
      } }) };
    },
  };
  const instance = new GitHubTogetherStore({ token: () => '', redisUrl: () => null, redisClient,
    secret: () => secret, fallback: async () => JSON.stringify(base) });
  await instance.change(heart());
  assert.equal(attempts, 3);
  await assert.rejects(instance.change(heart()), { status: 503 });
  assert.equal(Object.values((await instance.read({ fresh: true })).heartDays)[0].me, 2);
});
