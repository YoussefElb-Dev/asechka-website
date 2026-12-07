import test from 'node:test';
import assert from 'node:assert/strict';
import { randomBytes, randomUUID } from 'node:crypto';
import { createTogetherAPI } from '../server/together-api.js';
import { checkedTogether, checkedTogetherChange, changeTogether } from '../server/together-store.js';
import { authorize } from '../server/auth.js';
import { gatePage } from '../server/gate.js';
import { readReleaseNotes } from '../scripts/read-release-notes.mjs';

const emptyTogether = () => ({ version: 1, bucketList: [], hearts: { me: null, asechka: null } });

test('3.2.1: GET /api/together emits stable weak ETag across clock ticks and returns 304 on If-None-Match', async () => {
  const prevPass = process.env.SITE_PASSWORD;
  const prevSecret = process.env.SESSION_SECRET;
  try {
    process.env.SITE_PASSWORD = 'test-only-code';
    process.env.SESSION_SECRET = randomBytes(48).toString('hex');
    const origin = 'https://asechka.example';
    let data = emptyTogether();
    let tick = Date.parse('2026-12-06T18:00:00Z');
    const handler = createTogetherAPI({
      favorites: {
        writable: true,
        read: async () => data,
        change: async input => (data = changeTogether(data, checkedTogetherChange(input), new Date(tick)).data),
      },
      now: () => new Date(tick),
    });
    const login = await authorize(new Request(origin + '/api/session', {
      method: 'POST',
      headers: { origin, accept: 'application/json' },
      body: new URLSearchParams({ password: 'test-only-code' }),
    }));
    const cookie = login.headers.get('set-cookie').split(';')[0];

    const first = await handler(new Request(origin + '/api/together?actor=asnat', { headers: { cookie } }));
    assert.equal(first.status, 200);
    const etag = first.headers.get('etag');
    assert.ok(etag && etag.startsWith('W/"'));

    tick += 15_000;
    const notModified = await handler(new Request(origin + '/api/together?actor=asnat', { headers: { cookie, 'if-none-match': etag } }));
    assert.equal(notModified.status, 304);
    assert.equal(notModified.headers.get('etag'), etag);

    const write = await handler(new Request(origin + '/api/together?actor=asnat', {
      method: 'POST',
      headers: { cookie, origin, 'content-type': 'application/json', 'x-asechka-together': '1' },
      body: JSON.stringify({ action: 'sendHeart', from: 'asechka', operationId: randomUUID() }),
    }));
    assert.equal(write.status, 200);

    const after = await handler(new Request(origin + '/api/together?actor=asnat', { headers: { cookie, 'if-none-match': etag } }));
    assert.equal(after.status, 200);
    assert.notEqual(after.headers.get('etag'), etag);
  } finally {
    if (prevPass === undefined) delete process.env.SITE_PASSWORD; else process.env.SITE_PASSWORD = prevPass;
    if (prevSecret === undefined) delete process.env.SESSION_SECRET; else process.env.SESSION_SECRET = prevSecret;
  }
});

test('3.2.1: checkedTogether validates messages, caps closed non-jar history at 500, and preserves Love Jar notes', () => {
  const now = new Date('2026-12-06T18:00:00Z');
  let data = emptyTogether();
  const jarId = randomUUID();
  data.messages = [
    {
      id: jarId, from: 'asnat', to: 'youssef', text: 'Forever jar note', preview: 'Forever jar note',
      day: '2026-11-01', createdAt: '2026-11-01T12:00:00.000Z', closedAt: '2026-11-01T12:05:00.000Z',
      mode: 'jar', pinned: true,
    },
    ...Array.from({ length: 505 }, (_, i) => ({
      id: randomUUID(), from: 'asnat', to: 'youssef', preview: `closed ${i}`,
      day: '2026-11-10', createdAt: '2026-11-10T12:00:00.000Z', closedAt: '2026-11-10T12:05:00.000Z',
    })),
  ];
  data = changeTogether(data, checkedTogetherChange({ action: 'sendMessage', actor: 'youssef', text: 'Fresh hello', operationId: randomUUID() }), now).data;
  assert.equal(data.messages.length, 500);
  assert.ok(data.messages.some(m => m.id === jarId && m.text === 'Forever jar note'), 'Love Jar notes must never be pruned');
  assert.equal(data.messages.at(-1).text, 'Fresh hello');

  const malformed = structuredClone(data);
  malformed.messages.push({ id: '', from: 'asnat', to: 'youssef', preview: 'bad', day: '2026-12-06', createdAt: now.toISOString(), closedAt: null });
  assert.throws(() => checkedTogether(malformed));
});

test('3.2.1: login gate omits numeric inputmode hint and CHANGELOG supplies 3.2.1 release notes', async () => {
  assert.ok(!gatePage('login').includes('inputmode="numeric"'));
  const notes = await readReleaseNotes('3.2.1');
  assert.match(notes, /^Asechka 3\.2\.1:/);
});
