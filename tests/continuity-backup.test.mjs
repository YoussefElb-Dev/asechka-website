import test from 'node:test';
import assert from 'node:assert/strict';
import { createHash, randomUUID } from 'node:crypto';
import { createBackupAPI } from '../server/backup-api.js';
import { sessionToken } from '../server/auth.js';

const secret = 'synthetic-continuity-test-secret-32-chars';
const password = 'synthetic-only';
process.env.SITE_PASSWORD = password;
process.env.SITE_PASSWORD_ASNAT = '';
process.env.SITE_PASSWORD_YOUSSEF = '';
process.env.SESSION_SECRET = secret;
const key = createHash('sha256').update(`${secret}\0${password}`).digest();
const token = now => sessionToken(key, now);

const row = () => ({ id: randomUUID(), revision: randomUUID() });
const since = { ...row(), startedAt: '2026-10-10T00:00:00Z', timeZone: 'America/New_York' };
const track = { id: randomUUID(), trackId: 101, title: 'Synthetic song', artist: 'Fixture', note: '',
  trackUrl: 'https://music.apple.com/us/album/fixture/101', artworkUrl: '', album: '', durationMs: 1000 };
const validTogether = () => ({ version: 1, bucketList: [], hearts: { me: null, asechka: null }, heartDays: {}, messages: [], dailyPrompts: {}, customPrompts: [], dateIdeas: [], voiceNotes: [] });
const validStores = (overrides = {}) => ({
  together: { read: async () => validTogether() },
  memories: { read: async () => ({ version: 1, quotes: [], photos: [] }) },
  music: { read: async () => ({ data: { version: 1, tracks: [] }, sha: null }) },
  keepsakes: { read: async () => ({ version: 1, since, letters: [], things: [] }) },
  journal: { read: async () => ({ version: 1, victories: [], recipes: [], jokes: [] }) },
  camera: { read: async () => ({ version: 1, rolls: [] }) },
  ...overrides,
});

function api(storeSet, clock = () => new Date('2026-12-18T12:00:00.000Z')) {
  return createBackupAPI({ ...storeSet, now: clock });
}
function signedInRequest(url = 'https://asechka.test/api/backup', at = Date.now()) {
  return new Request(url, { headers: { cookie: ['asechka_session',token(at)].join('='), accept: 'application/json' } });
}

test('backup retries failed reads, reports every incomplete section, and returns no successful partial download', async () => {
  let attempts = 0;
  const response = await api(validStores({ memories: { read: async () => { attempts++; throw new Error('private provider diagnostic'); } } }))(signedInRequest());
  const archive = await response.json();
  assert.equal(response.status, 503);
  assert.equal(attempts, 2);
  assert.equal(archive.memories, null);
  assert.equal(archive.backupStatus.complete, false);
  assert.equal(archive.backupStatus.stateComplete, false);
  assert.equal(archive.backupStatus.recoveryBackup, false);
  assert.equal(archive.backupStatus.sections.memories.status, 'failed');
  assert.equal(archive.backupStatus.sections.memories.attempts, 2);
  assert.equal(archive.backupStatus.sections.memories.lastSuccessfulReadAt, null);
  assert.deepEqual(archive.backupStatus.missingSections, ['memories']);
  assert.equal(archive.backupStatus.retryUrl, '/api/backup?retry=1');
  assert(!JSON.stringify(archive).includes('private provider diagnostic'));
});

test('backup unwraps music data, records section reads, and corrects persisted scrapbook fields', async () => {
  const current = { version: 1, tracks: [{ ...track, rank: 1 }] };
  const response = await api(validStores({
    music: { read: async () => ({ data: current, sha: null }) },
    keepsakes: { read: async () => ({ version: 1, since, letters: [{ ...row(), title: 'Fixture letter', text: 'Letter text fixture' }], things: [{ ...row(), text: 'Little thing fixture' }] }) },
  }))(signedInRequest());
  assert.equal(response.status, 200);
  const archive = await response.json();
  assert.deepEqual(archive.music, current);
  assert.equal(archive.backupStatus.stateComplete, true);
  assert.equal(archive.backupStatus.complete, true);
  assert.equal(archive.backupStatus.sections.music.status, 'complete');
  assert.equal(archive.backupStatus.sections.music.attempts, 1);
  assert.equal(archive.backupStatus.sections.music.lastSuccessfulReadAt, '2026-12-18T12:00:00.000Z');
  assert.match(archive.backupStatus.notice, /not a recovery backup/i);

  const html = await (await api(validStores({
    music: { read: async () => ({ data: current, sha: null }) },
    keepsakes: { read: async () => ({ version: 1, since, letters: [{ ...row(), title: 'Fixture letter', text: 'Letter text fixture' }], things: [{ ...row(), text: 'Little thing fixture' }] }) },
  }))(signedInRequest('https://asechka.test/api/backup?format=scrapbook'))).text();
  for (const phrase of ['Synthetic song', 'Letter text fixture', 'Little thing fixture', 'not a recovery backup']) assert.ok(html.includes(phrase), phrase);
});

test('scrapbook reports read failure with retry link, and never prints empty-state success for a failed section', async () => {
  let attempts = 0;
  const clock = () => new Date('2026-12-18T12:00:00.000Z');
  const result = await api(validStores({ memories: { read: async () => { attempts++; throw new Error('fixture'); } } }), clock)(signedInRequest('https://asechka.test/api/backup?format=scrapbook'));
  const html = await result.text();
  assert.equal(result.status, 503);
  assert.equal(result.headers.get('retry-after'), '5');
  assert.equal(attempts, 2);
  assert.ok(html.includes('Incomplete export') && html.includes('memories'));
  assert.ok(html.includes('href="/api/backup?format=scrapbook&amp;retry=1"'));
  assert.ok(html.includes('These sections could not be fully read: memories (last successful read: unknown).'));
  assert.doesNotMatch(html, /No saved quotes|No photos saved|<strong>0<\/strong><span>Photos saved/);
  assert.match(html, /Photo data is unavailable/);
  assert.match(html, /not a recovery backup/i);
  assert.match(html, /last successful read: unknown/i);
});

test('invalid and missing section data is reported rather than rendered as an empty collection', async () => {
  const result = await api(validStores({
    memories: { read: async () => null },
    music: { read: async () => ({ data: null, sha: null }) },
    keepsakes: undefined,
  }))(signedInRequest());
  assert.equal(result.status, 503);
  assert.equal(result.headers.has('content-disposition'), false);
  const archive = await result.json();
  assert.deepEqual(archive.backupStatus.missingSections, ['memories', 'music', 'keepsakes']);
  for (const name of archive.backupStatus.missingSections) assert.equal(archive[name], null);
  assert.equal(archive.backupStatus.complete, false);
  assert.equal(archive.backupStatus.stateComplete, false);
  assert.equal(archive.backupStatus.sections.keepsakes.attempts, 2);
});

test('backup remains a keepsake export, filters paired answers and never reads private media or vault stores', async () => {
  let privateReads = 0;
  const hidden = async () => { privateReads++; throw new Error('private store must not be read'); };
  const result = await api(validStores({
    together: { read: async () => ({ ...validTogether(), dailyPrompts: { '2026-12-18': { prompt: 'Fixture question?', answers: { asnat: { text: 'Secret fixture reply' } } } }, messages: [{ id: 'once', text: 'Secret once note', preview: 'safe preview', from: 'asnat', to: 'youssef', day: '2026-12-18', createdAt: '2026-12-18T11:00:00Z', closedAt: null }] }) },
    camera: { read: async () => ({ version: 1, rolls: [{ id: randomUUID(), title: 'Film', actor: 'asnat',
      createdAt: '2026-12-17T10:00:00Z', developedAt: null, shots: [{ id: randomUUID(), actor: 'asnat',
        createdAt: '2026-12-17T11:00:00Z', caption: 'sealed caption', hash: 'a'.repeat(64), reactions: { asnat: '', youssef: '' } }] }] }), photo: hidden },
    vault: { read: hidden },
  }))(signedInRequest());
  assert.equal(result.status, 200);
  const archive = await result.json();
  assert.equal(privateReads, 0);
  assert.equal(archive.backupStatus.recoveryBackup, false);
  assert.equal(JSON.stringify(archive).includes('Secret fixture reply'), false);
  assert.doesNotMatch(JSON.stringify(archive), /safe preview|Secret once note|togetherState|sealed caption/);
  assert.equal(archive.together.dailyPrompt.answers.asnat.text, null);
});

test('scrapbook uses canonical photo, legacy quote, song moment, current paired answer fields and escapes output', async () => {
  const paired = { ...validTogether(), dailyPrompts: { '2026-12-18': { prompt: 'Paired?', answers: {
    asnat: { text: 'First answer' }, youssef: { text: 'Second answer' },
  } } } };
  const response = await api(validStores({
    together: { read: async () => paired },
    memories: { read: async () => ({ version: 1, quotes: ['A & B'], photos: [{ src: `assets/photos/2026/12/${randomUUID()}.jpg`, caption: 'Test <photo>', collection: 'photography', date: '2026-12-10' }] }) },
    music: { read: async () => ({ version: 1, tracks: [], moment: { ...track, title: 'One song', artist: 'Test artist' } }) },
  }))(signedInRequest('https://asechka.test/api/backup?format=html'));
  assert.equal(response.status, 200);
  const html = await response.text();
  for (const text of ['Test &lt;photo&gt;', 'photography', '2026-12-10', 'A &amp; B', 'One song', 'Test artist', 'First answer', 'Second answer']) assert.ok(html.includes(text), text);
});

test('last successful read timestamp survives a later failed retry without carrying forward old content', async () => {
  let failing = false;
  const handler = api(validStores({ memories: { read: async () => {
    if (failing) throw new Error('synthetic read failure');
    return { version: 1, quotes: ['first fixture only'], photos: [] };
  } } }));
  const first = await handler(signedInRequest());
  const firstArchive = await first.json();
  const lastReadAt = firstArchive.backupStatus.sections.memories.lastSuccessfulReadAt;
  assert.ok(lastReadAt);
  failing = true;
  const second = await handler(signedInRequest('https://asechka.test/api/backup?format=scrapbook'));
  assert.equal(second.status, 503);
  const html = await second.text();
  assert.ok(html.includes(lastReadAt));
  assert.ok(html.includes('Quote data is unavailable.'));
  assert.ok(!html.includes('first fixture only'));
});

test('authorization and method checks precede all backup reads, including retries', async () => {
  let reads = 0;
  const handler = api({ together: { read() { reads++; return validTogether(); } } });
  const url = 'https://asechka.test/api/backup?format=html&retry=1';
  assert.equal((await handler(new Request(url))).status, 401);
  assert.equal((await handler(signedInRequest(url, Date.now() - 8 * 86400000))).status, 401);
  assert.equal((await handler(new Request(url, { method: 'POST', headers: { cookie: ['asechka_session',token(Date.now())].join('=') } }))).status, 405);
  assert.equal(reads, 0);
});

test('only failed sections retry; fresh reads and last successes survive new handlers in one isolate', async () => {
  const readStatusRef = {};
  let reads = 0, okReads = 0;
  const handlers = validStores({ readStatusRef,
    memories: { async read(opts) {
      assert.ok(opts.fresh);
      if (++reads !== 2) throw new Error('outage');
      return { version: 1, quotes: ['first read'], photos: [] };
    } },
    camera: { async read(opts) { assert.ok(opts.fresh); okReads++; return { version: 1, rolls: [] }; } },
  });
  const first = await api(handlers)(signedInRequest());
  assert.equal(first.status, 200);
  const old = (await first.json()).backupStatus.sections.memories;
  assert.equal(old.attempts, 2);
  const later = await api(handlers, () => new Date('2026-12-19T14:00:00Z'))(signedInRequest('https://asechka.test/api/backup?retry=1'));
  assert.equal(later.status, 503);
  const archive = await later.json();
  assert.equal(archive.backupStatus.sections.memories.lastSuccessfulReadAt, old.lastSuccessfulReadAt);
  assert.equal(archive.memories, null);
  assert.equal(okReads, 2);
  assert.equal(reads, 4);
});

test('legacy v1 keepsake and jokes shapes still export; malformed projections fail individually', async () => {
  const legacy = validStores({ keepsakes: { read: async () => ({ version: 1, letters: [], littleThings: [] }) },
    journal: { read: async () => ({ version: 1, jokes: [] }) } });
  assert.equal((await api(legacy)(signedInRequest())).status, 200);
  const result = await api(validStores({ camera: { read: async () => ({ version: 1, rolls: [null] }) },
    journal: { read: async () => ({ version: 1, jokes: [], recipes: null }) },
    music: { read: async () => ({ data: { version: 1, tracks: [null] } }) } }))(signedInRequest());
  assert.equal(result.status, 503);
  assert.deepEqual((await result.json()).backupStatus.missingSections, ['music', 'journal', 'camera']);
});

test('a failed shared storage read is not a successful base-only export', async () => {
  const { GitHubTogetherStore } = await import('../server/together-store.js');
  const together = new GitHubTogetherStore({ redisUrl: () => null, token: () => '', secret: () => secret,
    fallback: async () => JSON.stringify(validTogether()), redisClient: { get: async () => { throw new Error('outage'); } } });
  const readStatusRef = {};
  const result = await createBackupAPI({ ...validStores({ together }), readStatusRef,
    now: () => new Date('2026-12-18T12:00:00Z') })(signedInRequest());
  assert.equal(result.status, 503);
  const archive = await result.json();
  assert.equal(archive.together, null);
  assert.deepEqual(archive.backupStatus.missingSections, ['together']);
});
