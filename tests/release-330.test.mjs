import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';
import { promptForDay, DAILY_PROMPTS, checkedCustomPromptChange, applyCustomPrompt, publicDailyPrompt, applyPromptAnswer } from '../server/daily-prompt.js';
import { checkedDateIdeas, checkedDateIdeaChange, applyDateIdeaChange } from '../server/date-ideas.js';
import { checkedVoiceNotes, checkedVoiceAudio, checkedVoiceNoteChange, applyVoiceNoteChange } from '../server/voice-notes.js';
import { monthlyRecap, publicTogether } from '../server/heart-counts.js';
import { renderScrapbookHtml } from '../server/backup-api.js';
import { APP_VERSION } from '../server/health-api.js';

test('3.3.0: Daily prompts shuffle without repeating within a full cycle and support custom questions', () => {
  assert(DAILY_PROMPTS.length >= 90, `Expected expanded prompt pool >= 90, got ${DAILY_PROMPTS.length}`);
  const seen = new Set();
  const n = DAILY_PROMPTS.length;
  const startDayNum = Math.ceil(Math.floor(Date.UTC(2026, 0, 1) / 86400000) / n) * n;
  for (let i = 0; i < n; i++) {
    const day = new Date((startDayNum + i) * 86400000 + 43200000).toISOString().slice(0, 10);
    const q = promptForDay(day);
    assert(typeof q === 'string' && q.length > 5);
    seen.add(q);
  }
  assert.equal(seen.size, n, 'Every prompt appears exactly once within a full cycle');

  const data = { dailyPrompts: {}, customPrompts: [] };
  const now = new Date('2026-12-10T16:00:00Z');
  const opAdd = randomUUID();
  const add = checkedCustomPromptChange({
    action: 'addCustomPrompt',
    operationId: opAdd,
    actor: 'asnat',
    text: 'What song reminds you of our very first week?',
    forToday: true,
  });
  applyCustomPrompt(data, add, now);
  const pub = publicDailyPrompt(data, now, 'youssef');
  assert.equal(pub.prompt, 'What song reminds you of our very first week?');
  assert.equal(pub.customBy, 'asnat');
  assert.equal(pub.customQueue.length, 1);

  // Answering preserves the custom prompt text
  applyPromptAnswer(data, { operationId: randomUUID(), actor: 'youssef', day: pub.day, text: 'Our late night track' }, now);
  const afterAns = publicDailyPrompt(data, now, 'youssef');
  assert.equal(afterAns.prompt, 'What song reminds you of our very first week?');
  assert.equal(afterAns.answers.youssef.text, 'Our late night track');
});

test('3.3.0: Date Night & Watchlist supports CRUD, dual 1-5 ratings, and Tonight Spinner', () => {
  const data = { dateIdeas: [], dateSpin: null };
  const now = new Date('2026-12-10T18:00:00Z');
  const id = randomUUID();
  const add = checkedDateIdeaChange({
    action: 'saveDateIdea',
    operationId: randomUUID(),
    id,
    actor: 'youssef',
    title: 'Howl’s Moving Castle marathon',
    category: 'movie',
    note: 'With hot cocoa',
    done: false,
  });
  applyDateIdeaChange(data, add, now);
  assert.equal(data.dateIdeas.length, 1);
  assert.equal(checkedDateIdeas(data.dateIdeas), true);

  // Spin picks the open idea
  const spin = checkedDateIdeaChange({
    action: 'pickDateIdea',
    operationId: randomUUID(),
    actor: 'asnat',
    category: 'movie',
  });
  applyDateIdeaChange(data, spin, now);
  assert.equal(data.dateSpin.ideaId, id);
  assert.equal(data.dateSpin.pickedBy, 'asnat');

  // Mark done with dual ratings
  const rate = checkedDateIdeaChange({
    action: 'saveDateIdea',
    operationId: randomUUID(),
    id,
    actor: 'asnat',
    title: 'Howl’s Moving Castle marathon',
    category: 'movie',
    note: 'So cozy!',
    done: true,
    ratings: { asnat: 5, youssef: 5 },
  });
  applyDateIdeaChange(data, rate, now);
  assert.equal(data.dateIdeas[0].done, true);
  assert.equal(data.dateIdeas[0].ratings.asnat, 5);
  assert.equal(data.dateIdeas[0].ratings.youssef, 5);

  // Reject out-of-range rating
  assert.throws(() => checkedDateIdeaChange({
    action: 'saveDateIdea',
    operationId: randomUUID(),
    id,
    actor: 'asnat',
    title: 'Bad rating',
    category: 'movie',
    done: true,
    ratings: { asnat: 6 },
  }));

  // Remove clears spin
  applyDateIdeaChange(data, checkedDateIdeaChange({
    action: 'removeDateIdea',
    operationId: randomUUID(),
    actor: 'youssef',
    id,
  }), now);
  assert.equal(data.dateIdeas.length, 0);
  assert.equal(data.dateSpin, null);
});

test('3.3.0: Voice Notes validate MIME/size, track listened receipts, and remove cleanly', () => {
  const sampleBytes = Buffer.alloc(128, 7);
  const dataUrl = `data:audio/m4a;base64,${sampleBytes.toString('base64')}`;
  const parsed = checkedVoiceAudio(dataUrl);
  assert.equal(parsed.mime, 'audio/mp4');
  assert.equal(parsed.bytes.length, 128);
  assert.throws(() => checkedVoiceAudio('data:text/html;base64,PGgxPkJhZDwvaDE+'));

  const data = { voiceNotes: [] };
  const now = new Date('2026-12-10T18:10:00Z');
  const opId = randomUUID();
  const send = checkedVoiceNoteChange({
    action: 'sendVoiceNote',
    operationId: opId,
    actor: 'youssef',
    caption: 'Goodnight love',
    durationSec: 18,
    audio: dataUrl,
  });
  const res = applyVoiceNoteChange(data, send, now);
  assert.equal(res, true);
  assert.equal(data.voiceNotes.length, 1);
  assert.equal(data.voiceNotes[0].to, 'asnat');
  assert.equal(checkedVoiceNotes(data.voiceNotes), true);

  applyVoiceNoteChange(data, checkedVoiceNoteChange({
    action: 'markVoiceNoteListened',
    operationId: randomUUID(),
    actor: 'asnat',
    id: opId,
  }), now);
  assert.ok(data.voiceNotes[0].listenedBy.asnat);

  applyVoiceNoteChange(data, checkedVoiceNoteChange({
    action: 'removeVoiceNote',
    operationId: randomUUID(),
    actor: 'youssef',
    id: opId,
  }), now);
  assert.equal(data.voiceNotes.length, 0);
});

test('3.3.0: Monthly recap, printable scrapbook HTML, PWA offline shell, and native parity', async () => {
  assert.equal(APP_VERSION, '3.3.1');
  const now = new Date('2026-12-10T18:30:00Z');
  const data = {
    heartDays: {
      '2026-12-09': { me: 10, asechka: 12 },
      '2026-12-10': { me: 25, asechka: 30 },
      '2026-11-30': { me: 99, asechka: 99 },
    },
    dailyPrompts: {
      '2026-12-10': { prompt: 'Fav moment?', answers: { asnat: { text: 'Today' }, youssef: { text: 'Right now' } } },
    },
    messages: [{ id: randomUUID(), from: 'asnat', to: 'youssef', text: 'Miss you!', mode: 'jar', pinned: true, day: '2026-12-10', createdAt: '2026-12-10T12:00:00Z' }],
    voiceNotes: [{ id: randomUUID(), from: 'youssef', to: 'asnat', caption: 'Hi', durationSec: 12, mime: 'audio/mp4', createdAt: '2026-12-10T13:00:00Z', listenedBy: {} }],
    bucketList: [{ id: randomUUID(), title: 'Watch stars', completed: true, completedAt: '2026-12-08T00:00:00Z' }],
    dateIdeas: [{ id: randomUUID(), title: 'Ramen night', category: 'food', done: true, doneAt: '2026-12-09T20:00:00Z', createdAt: '2026-12-01T00:00:00Z', ratings: { asnat: 5, youssef: 5 } }],
  };
  const recap = monthlyRecap(data, now);
  assert.equal(recap.month, '2026-12');
  assert.equal(recap.hearts.total, 77);
  assert.equal(recap.activeDays, 2);
  assert.equal(recap.promptDays, 1);
  assert.equal(recap.loveNotes, 1);
  assert.equal(recap.voiceNotes, 1);
  assert.equal(recap.completedPlans, 1);
  assert.equal(recap.completedDates, 1);
  assert.equal(recap.bestDay.day, '2026-12-10');

  const pub = publicTogether(data, now, '', 'asnat');
  assert.equal(pub.monthlyRecap.month, '2026-12');
  assert.equal(pub.dateIdeas.length, 1);
  assert.equal(pub.voiceNotes.length, 1);

  const html = renderScrapbookHtml({
    exportedAt: now.toISOString(),
    together: pub,
    memories: { quotes: [{ text: '<script>alert(1)</script> & love', author: 'asnat' }], photos: [] },
    music: { tracks: [] },
    keepsakes: { letters: [], littleThings: [] },
    journal: { jokes: [] },
    camera: { rolls: [] },
  });
  assert(html.includes('<!DOCTYPE html>') || html.includes('<!doctype html>'));
  assert(!html.includes('<script>alert(1)</script>'), 'Scrapbook HTML must escape untrusted text');
  assert(html.includes('&lt;script&gt;alert(1)&lt;/script&gt;'));

  // Web & Native v3.3.0 parity checks
  const sw = await readFile(new URL('../dist/sw.js', import.meta.url), 'utf8');
  assert(sw.includes('asechka-shell-v333') && sw.includes("'/shell.css'") && sw.includes('OFFLINE_HTML'));
  const pwaShell = await readFile(new URL('../dist/pwa-shell.js', import.meta.url), 'utf8');
  assert(pwaShell.includes('/api/backup?format=scrapbook') && pwaShell.includes('searchLoadedAt') && pwaShell.includes('?highlight='));
  const iosStore = await readFile(new URL('../mobile/ios/Sources/UniverseStore.swift', import.meta.url), 'utf8');
  assert(iosStore.includes('registerNativePushDevice') && iosStore.includes('sendVoiceNote') && iosStore.includes('pickDateIdea'));
  const androidApi = await readFile(new URL('../mobile/android/app/src/main/java/app/asechka/android/ApiClient.java', import.meta.url), 'utf8');
  assert(androidApi.includes('registerPushDevice') && androidApi.includes('voiceAudio'));
});