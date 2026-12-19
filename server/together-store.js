import { messageChange, checkedMessages } from './messages.js';
import { createHash, createCipheriv, createDecipheriv, randomBytes } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { createClient } from 'redis';
import { UUID, photoPath, dailyMemory } from './daily-memory.js';
import { addHearts, validHeartDay, saveSharedStreak, HEART_VIBES, setStatusNote, recordNudge } from './heart-counts.js';
import { checkedPromptChange, applyPromptAnswer, checkedCustomPrompts, checkedCustomPromptChange, applyCustomPrompt } from './daily-prompt.js';
import { checkedDateIdeas, checkedDateIdeaChange, applyDateIdeaChange } from './date-ideas.js';
import { checkedVoiceNotes, checkedVoiceNoteChange, applyVoiceNoteChange } from './voice-notes.js';
import { primaryDataSecret, resolveDataSecrets } from './crypto-keys.js';

const repo = 'https://api.github.com/repos/YoussefElb-Dev/asechka-website';
const SHA = /^[a-f0-9]{40}$/;
const PHOTO_LIMIT = 320000;
const HOT_ACTIONS = new Set([
  'sendHeart', 'sendMessage', 'closeMessage', 'pinMessage', 'answerPrompt',
  'addCustomPrompt', 'removeCustomPrompt',
  'setStatusNote', 'sendNudge',
  'saveDateIdea', 'removeDateIdea', 'pickDateIdea',
  'sendVoiceNote', 'markVoiceNoteListened', 'removeVoiceNote',
]);
const HOT_ENVELOPE = Buffer.from('ASECHKA-TOGETHER-HOT-1');
const WIDGET_BG_TARGETS = new Set(['all', '0', '1', '2', '3', '4', '5', '6', '7', '8', '9']);
const WIDGET_BG_LIMIT = 240000;
const CHANGE_APPLIED = Symbol('together-change-applied');

export function changeWasApplied(data) {
  return data?.[CHANGE_APPLIED] !== false;
}

function changeResult(data, changed) {
  Object.defineProperty(data, CHANGE_APPLIED, { configurable: true, value: changed });
  return data;
}

export class TogetherError extends Error {
  constructor(message, status = 503) { super(message); this.status = status; }
}

const timestamp = value => typeof value === 'string' && Number.isFinite(Date.parse(value));

export function checkedTogether(data) {
  const ids = new Set();
  if (!data || data.version !== 1 || !Array.isArray(data.bucketList) || data.bucketList.length > 200 || !data.hearts) {
    throw new TogetherError('Our little plans couldn’t be read. Nothing has been changed.');
  }
  for (const item of data.bucketList) {
    if (!UUID.test(item.id) || ids.has(item.id) || !UUID.test(item.revision) || typeof item.title !== 'string' || !item.title.trim() || item.title.length > 140 ||
      typeof item.note !== 'string' || item.note.length > 1000 || typeof item.place !== 'string' || item.place.length > 140 || typeof item.completed !== 'boolean' ||
      !timestamp(item.createdAt) || !(item.completedAt === null || timestamp(item.completedAt)) || !(item.photoId === null || UUID.test(item.photoId))) {
      throw new TogetherError('Our little plans couldn’t be read. Nothing has been changed.');
    }
    ids.add(item.id);
  }
  for (const who of ['me', 'asechka']) {
    const heart = data.hearts[who];
    if (heart !== null && (!heart || !UUID.test(heart.id) || !timestamp(heart.sentAt))) {
      throw new TogetherError('Our little hearts couldn’t be read. Nothing has been changed.');
    }
  }
  if (!checkedMessages(data.messages)) {
    throw new TogetherError('Our little messages couldn’t be read. Nothing has been changed.');
  }
  if (!checkedCustomPrompts(data.customPrompts)) {
    throw new TogetherError('Our custom questions couldn’t be read. Nothing has been changed.');
  }
  if (!checkedDateIdeas(data.dateIdeas)) {
    throw new TogetherError('Our date night ideas couldn’t be read. Nothing has been changed.');
  }
  if (!checkedVoiceNotes(data.voiceNotes)) {
    throw new TogetherError('Our voice notes couldn’t be read. Nothing has been changed.');
  }
  return data;
}

export function checkedPhoto(value) {
  if (typeof value !== 'string' || !value.startsWith('data:image/jpeg;base64,') || value.length > Math.ceil(PHOTO_LIMIT / 3) * 4 + 30) {
    throw new TogetherError('Choose a JPG, PNG, or WebP photo and try again.', 400);
  }
  const encoded = value.slice(23);
  if (!/^[A-Za-z0-9+/]+={0,2}$/.test(encoded) || encoded.length % 4 !== 0) {
    throw new TogetherError('This photo couldn’t be read. Choose it again.', 400);
  }
  const bytes = Buffer.from(encoded, 'base64');
  if (bytes.length < 20 || bytes.length > PHOTO_LIMIT || bytes[0] !== 255 || bytes[1] !== 216 || bytes.at(-2) !== 255 || bytes.at(-1) !== 217) {
    throw new TogetherError('This photo couldn’t be read. Choose it again.', 400);
  }
  let position = 2, dimensions;
  while (position + 4 < bytes.length) {
    if (bytes[position] !== 255) break;
    const marker = bytes[position + 1];
    if (marker === 218 || marker === 217) break;
    if (marker === 255) { position++; continue; }
    const length = bytes.readUInt16BE(position + 2);
    if (length < 2 || position + 2 + length > bytes.length) break;
    if ([192, 193, 194].includes(marker) && length >= 8) {
      dimensions = { height: bytes.readUInt16BE(position + 5), width: bytes.readUInt16BE(position + 7) };
      break;
    }
    position += length + 2;
  }
  if (!dimensions || dimensions.width < 1 || dimensions.height < 1 || dimensions.width > 2000 || dimensions.height > 2000) {
    throw new TogetherError('This photo couldn’t be read. Choose it again.', 400);
  }
  return bytes;
}

export function checkedTogetherChange(input) {
  const actions = [
    'saveItem', 'toggleItem', 'removeItem', 'sendHeart', 'sendMessage', 'closeMessage', 'pinMessage',
    'answerPrompt', 'addCustomPrompt', 'removeCustomPrompt',
    'setStatusNote', 'sendNudge',
    'saveDateIdea', 'removeDateIdea', 'pickDateIdea',
    'sendVoiceNote', 'markVoiceNoteListened', 'removeVoiceNote',
  ];
  if (!input || !actions.includes(input.action) || !UUID.test(input.operationId)) {
    throw new TogetherError('Please try that little change again.', 400);
  }
  if (input.action === 'setStatusNote') {
    const from = ['me', 'asechka'].includes(input.from) ? input.from : input.actor === 'asnat' ? 'asechka' : input.actor === 'youssef' ? 'me' : '';
    if (!from) throw new TogetherError('Choose your profile first.', 400);
    if (typeof (input.text ?? '') !== 'string' || (input.text ?? '').length > 80) {
      throw new TogetherError('Keep your status note under 80 characters.', 400);
    }
    return { action: 'setStatusNote', operationId: input.operationId, from, text: (input.text ?? '').trim() };
  }
  if (input.action === 'sendNudge') {
    const from = ['me', 'asechka'].includes(input.from) ? input.from : input.actor === 'asnat' ? 'asechka' : input.actor === 'youssef' ? 'me' : '';
    if (!from) throw new TogetherError('Choose your profile first.', 400);
    if (typeof (input.text ?? '') !== 'string' || (input.text ?? '').length > 120) {
      throw new TogetherError('Keep your nudge under 120 characters.', 400);
    }
    return { action: 'sendNudge', operationId: input.operationId, from, text: (input.text ?? '').trim() };
  }
  if (input.action === 'answerPrompt') {
    try { return checkedPromptChange(input); }
    catch (error) { throw new TogetherError(error.message, error.status || 400); }
  }
  if (input.action === 'addCustomPrompt' || input.action === 'removeCustomPrompt') {
    try { return checkedCustomPromptChange(input); }
    catch (error) { throw new TogetherError(error.message, error.status || 400); }
  }
  if (['saveDateIdea', 'removeDateIdea', 'pickDateIdea'].includes(input.action)) {
    try { return checkedDateIdeaChange(input); }
    catch (error) { throw new TogetherError(error.message, error.status || 400); }
  }
  if (['sendVoiceNote', 'markVoiceNoteListened', 'removeVoiceNote'].includes(input.action)) {
    try { return checkedVoiceNoteChange(input); }
    catch (error) { throw new TogetherError(error.message, error.status || 400); }
  }
  if (['sendMessage', 'closeMessage', 'pinMessage'].includes(input.action)) {
    if (!['asnat', 'youssef'].includes(input.actor) || (['closeMessage', 'pinMessage'].includes(input.action) && !UUID.test(input.id))) {
      throw new TogetherError('Choose a message and profile first.', 400);
    }
    if (input.action === 'sendMessage' && input.mode !== undefined && !['once', 'jar'].includes(input.mode)) {
      throw new TogetherError('Choose either Love Jar or just-once for this note.', 400);
    }
    return {
      action: input.action,
      operationId: input.operationId,
      actor: input.actor,
      id: input.id,
      text: input.text,
      ...(input.mode ? { mode: input.mode } : {}),
      ...(input.pinned !== undefined ? { pinned: Boolean(input.pinned) } : {}),
    };
  }
  if (input.action === 'sendHeart') {
    if (!['me', 'asechka'].includes(input.from)) throw new TogetherError('Choose who is sending this little heart.', 400);
    const count = input.count ?? 1;
    if (!Number.isSafeInteger(count) || count < 1 || count > 1000000 || input.day !== undefined && !validHeartDay(input.day)) {
      throw new TogetherError('This heart count could not be read. Please try again.', 400);
    }
    if (input.vibe !== undefined && input.vibe !== '' && !HEART_VIBES.includes(input.vibe)) {
      throw new TogetherError('Choose one of our heart vibes or leave it blank.', 400);
    }
    return {
      action: input.action,
      operationId: input.operationId,
      from: input.from,
      count,
      ...(input.day ? { day: input.day } : {}),
      ...(input.vibe ? { vibe: input.vibe } : {}),
      ...(typeof input.statusNote === 'string' ? { statusNote: input.statusNote.trim().slice(0, 80) } : {}),
    };
  }
  if (!UUID.test(input.id) || !(input.expectedRevision === null || UUID.test(input.expectedRevision))) {
    throw new TogetherError('Choose a plan and try again.', 400);
  }
  const change = { action: input.action, id: input.id, operationId: input.operationId, expectedRevision: input.expectedRevision };
  if (input.action !== 'removeItem') {
    if (typeof input.completed !== 'boolean') throw new TogetherError('Choose whether this plan is complete.', 400);
    change.completed = input.completed;
  }
  if (input.action === 'saveItem') {
    for (const [key, max] of [['title', 140], ['place', 140], ['note', 1000]]) {
      if (typeof input[key] !== 'string' || input[key].length > max) {
        throw new TogetherError('Keep the title and place under 140 characters, and the note under 1,000.', 400);
      }
    }
    if (!input.title.trim()) throw new TogetherError('Give your little plan a title.', 400);
    Object.assign(change, { title: input.title.trim(), place: input.place.trim(), note: input.note.trim() });
    if (input.photo !== undefined) {
      if (!input.completed) throw new TogetherError('Mark this plan complete to add your memory photo.', 400);
      change.photo = checkedPhoto(input.photo);
    }
  }
  return change;
}

export function changeTogether(base, change, now = new Date()) {
  checkedTogether(base);
  const data = structuredClone(base), time = now.toISOString();
  if (change.action === 'answerPrompt') {
    try { if (!applyPromptAnswer(data, change, now)) return { data: base, changed: false }; }
    catch (error) { throw new TogetherError(error.message, error.status || 400); }
  } else if (change.action === 'addCustomPrompt' || change.action === 'removeCustomPrompt') {
    try { if (!applyCustomPrompt(data, change, now)) return { data: base, changed: false }; }
    catch (error) { throw new TogetherError(error.message, error.status || 400); }
  } else if (['saveDateIdea', 'removeDateIdea', 'pickDateIdea'].includes(change.action)) {
    try { if (!applyDateIdeaChange(data, change, now)) return { data: base, changed: false }; }
    catch (error) { throw new TogetherError(error.message, error.status || 400); }
  } else if (['sendVoiceNote', 'markVoiceNoteListened', 'removeVoiceNote'].includes(change.action)) {
    try { if (!applyVoiceNoteChange(data, change, now)) return { data: base, changed: false }; }
    catch (error) { throw new TogetherError(error.message, error.status || 400); }
  } else if (['sendMessage', 'closeMessage', 'pinMessage'].includes(change.action)) {
    try { if (!messageChange(data, change, now)) return { data: base, changed: false }; }
    catch (error) { throw new TogetherError(error.message, error.status || 400); }
  } else if (change.action === 'sendHeart') {
    try { if (!addHearts(data, change, now)) return { data: base, changed: false }; }
    catch (error) { throw new TogetherError(error.message, error.status || 400); }
  } else if (change.action === 'setStatusNote') {
    if (!setStatusNote(data, change, now)) return { data: base, changed: false };
  } else if (change.action === 'sendNudge') {
    if (!recordNudge(data, change, now)) return { data: base, changed: false };
  } else {
    const index = data.bucketList.findIndex(item => item.id === change.id), current = data.bucketList[index];
    if (current?.revision === change.operationId || change.action === 'removeItem' && !current) return { data: base, changed: false };
    if ((current?.revision ?? null) !== change.expectedRevision) throw new TogetherError('This plan just changed on the other screen. Refresh it and try again.', 409);
    if (change.action === 'removeItem') data.bucketList.splice(index, 1);
    else if (change.action === 'toggleItem') {
      if (!current) throw new TogetherError('This little plan has moved. Refresh the list.', 409);
      if (current.completed === change.completed) return { data: base, changed: false };
      Object.assign(current, { completed: change.completed, completedAt: change.completed ? time : null, revision: change.operationId });
    } else {
      if (!current && data.bucketList.length >= 200) throw new TogetherError('Our list is full of lovely plans. Finish or remove one before adding another.', 400);
      const item = {
        id: change.id, title: change.title, note: change.note, place: change.place, completed: change.completed,
        createdAt: current?.createdAt || time, completedAt: change.completed ? current?.completedAt || time : null,
        revision: change.operationId, photoId: change.photo ? change.operationId : current?.photoId || null,
      };
      if (current) data.bucketList[index] = item; else data.bucketList.push(item);
    }
  }
  saveSharedStreak(data, now);
  const baseMs = Date.parse(base.updatedAt || '') || 0;
  data.updatedAt = baseMs > now.getTime() ? base.updatedAt : time;
  return { data, changed: true };
}

function checkedHotSnapshot(record, raw) {
  if (raw == null) return null;
  const object = value => value && typeof value === 'object' && !Array.isArray(value);
  if (!object(record) || !object(record.hearts) || !object(record.heartDays) ||
      (record.removedVoiceIds !== undefined && (!Array.isArray(record.removedVoiceIds) || !record.removedVoiceIds.every(id => UUID.test(id))))) {
    throw new TogetherError('Cannot read shared changes. Nothing was replaced.', 503);
  }
  checkedTogether({ ...record, version: 1, bucketList: record.bucketList ?? [] });
  return record;
}

function committed(result, usingWatch) {
  if (result === null || result === false) return false;
  if (usingWatch ? Array.isArray(result) && result.length === 1 && result[0] === 'OK' : result === true) return true;
  throw new TogetherError('Could not confirm the save. Please retry.', 503);
}

export function mergeHotState(base, hot) {
  if (!hot || typeof hot !== 'object') return base;
  const merged = structuredClone(base);
  // Hearts: keep latest sentAt per side.
  for (const who of ['me', 'asechka']) {
    const b = merged.hearts?.[who], h = hot.hearts?.[who];
    if (h && (!b || Date.parse(h.sentAt || 0) >= Date.parse(b.sentAt || 0))) merged.hearts[who] = h;
  }
  // Heart days: monotonic max per day & side so zero historical hearts can ever be lost.
  merged.heartDays ||= {};
  for (const [day, counts] of Object.entries(hot.heartDays || {})) {
    const target = merged.heartDays[day] ||= { me: 0, asechka: 0 };
    target.me = Math.max(Number(target.me) || 0, Number(counts?.me) || 0);
    target.asechka = Math.max(Number(target.asechka) || 0, Number(counts?.asechka) || 0);
  }
  // Heart operations: union bounded to 512.
  merged.heartOperations = { ...(merged.heartOperations || {}), ...(hot.heartOperations || {}) };
  const opKeys = Object.keys(merged.heartOperations);
  if (opKeys.length > 512) {
    for (const old of opKeys.slice(0, opKeys.length - 512)) delete merged.heartOperations[old];
  }
  // Heart vibes: latest sentAt per side.
  if (hot.heartVibes || merged.heartVibes) {
    merged.heartVibes ||= {};
    for (const who of ['me', 'asechka']) {
      const b = merged.heartVibes[who], h = hot.heartVibes?.[who];
      if (h && (!b || Date.parse(h.sentAt || 0) >= Date.parse(b.sentAt || 0))) merged.heartVibes[who] = h;
    }
  }
  // Custom status notes: latest updatedAt per side.
  if (hot.statusNotes || merged.statusNotes) {
    merged.statusNotes ||= {};
    for (const who of ['me', 'asechka']) {
      if (hot.statusNotes && Object.prototype.hasOwnProperty.call(hot.statusNotes, who)) {
        const b = merged.statusNotes[who], h = hot.statusNotes[who];
        if (h === null) merged.statusNotes[who] = null;
        else if (h && (!b || Date.parse(h.updatedAt || 0) >= Date.parse(b.updatedAt || 0))) merged.statusNotes[who] = h;
      }
    }
  }
  // Nudges: latest sentAt per side.
  if (hot.nudges || merged.nudges) {
    merged.nudges ||= {};
    for (const who of ['me', 'asechka']) {
      const b = merged.nudges[who], h = hot.nudges?.[who];
      if (h && (!b || Date.parse(h.sentAt || 0) >= Date.parse(b.sentAt || 0))) merged.nudges[who] = h;
    }
  }
  // Messages: union by id; preserve jar text and closedAt/pinned state.
  const byId = new Map((merged.messages || []).map(m => [m.id, m]));
  for (const m of hot.messages || []) {
    if (!m?.id) continue;
    const prior = byId.get(m.id);
    if (!prior) { byId.set(m.id, structuredClone(m)); continue; }
    const closedAt = m.closedAt || prior.closedAt || null;
    const next = { ...prior, ...m, closedAt };
    if (next.mode !== 'jar' && closedAt) delete next.text;
    byId.set(m.id, next);
  }
  merged.messages = [...byId.values()].sort((a, b) => String(a.createdAt || '').localeCompare(String(b.createdAt || '')));
  // Daily prompts: union by day & actor.
  if (hot.dailyPrompts || merged.dailyPrompts) {
    merged.dailyPrompts ||= {};
    for (const [day, entry] of Object.entries(hot.dailyPrompts || {})) {
      const target = merged.dailyPrompts[day] ||= { prompt: entry.prompt, answers: {} };
      target.prompt ||= entry.prompt;
      target.answers ||= {};
      for (const who of ['asnat', 'youssef']) {
        const incoming = entry?.answers?.[who];
        if (!incoming) continue;
        const existing = target.answers[who];
        const incomingMs = Date.parse(incoming.answeredAt || '') || 0;
        const existingMs = Date.parse(existing?.answeredAt || '') || 0;
        if (!existing || incomingMs >= existingMs) target.answers[who] = incoming;
      }
    }
  }
  // Custom daily prompt queue: prefer hot when present.
  if (Array.isArray(hot.customPrompts)) {
    merged.customPrompts = structuredClone(hot.customPrompts);
  }
  // Date Night & Watchlist ideas + latest spin.
  if (Array.isArray(hot.dateIdeas)) {
    merged.dateIdeas = structuredClone(hot.dateIdeas);
  }
  if (hot.dateSpin !== undefined) {
    const bMs = Date.parse(merged.dateSpin?.pickedAt || 0) || 0;
    const hMs = Date.parse(hot.dateSpin?.pickedAt || 0) || 0;
    if (hot.dateSpin === null && Date.parse(hot.updatedAt || 0) >= Date.parse(base.updatedAt || 0)) merged.dateSpin = null;
    else if (hot.dateSpin && hMs >= bMs) merged.dateSpin = structuredClone(hot.dateSpin);
  }
  // Voice notes metadata.
  if (Array.isArray(hot.voiceNotes)) {
    merged.voiceNotes = structuredClone(hot.voiceNotes);
  }
  if (Array.isArray(hot.bucketList) && (hot.bucketList.length > 0 || (Date.parse(hot.updatedAt || 0) >= Date.parse(base.updatedAt || 0)))) {
    merged.bucketList = structuredClone(hot.bucketList);
  }
  if (Array.isArray(hot.removedVoiceIds)) {
    const removed = new Set(hot.removedVoiceIds);
    merged.voiceNotes = (merged.voiceNotes || []).filter(note => !removed.has(note.id));
  }
  if (hot.updatedAt && (!merged.updatedAt || Date.parse(hot.updatedAt) > Date.parse(merged.updatedAt))) {
    merged.updatedAt = hot.updatedAt;
  }
  return merged;
}

function extractHotState(data, current, change) {
  const removed = new Set(current?.removedVoiceIds || []);
  if (change?.action === 'removeVoiceNote') removed.add(change.id);
  return {
    removedVoiceIds: Array.from(removed).slice(-512),
    bucketList: data.bucketList || [],
    hearts: data.hearts,
    heartDays: data.heartDays || {},
    heartOperations: data.heartOperations || {},
    heartVibes: data.heartVibes || {},
    statusNotes: data.statusNotes || {},
    nudges: data.nudges || {},
    messages: data.messages || [],
    dailyPrompts: data.dailyPrompts || {},
    customPrompts: data.customPrompts || [],
    dateIdeas: data.dateIdeas || [],
    dateSpin: data.dateSpin ?? null,
    voiceNotes: data.voiceNotes || [],
    updatedAt: data.updatedAt || new Date().toISOString(),
  };
}

export class GitHubTogetherStore {
  constructor({
    token = () => process.env.MUSIC_GITHUB_TOKEN,
    fetcher = fetch,
    now = () => Date.now(),
    fallback = path => readFile(new URL(`../${path}`, import.meta.url), 'utf8'),
    redisUrl = () => process.env.REDIS_URL,
    redisClient = null,
    redisPrefix = process.env.VERCEL_ENV === 'preview' ? `asechka:together:preview:${process.env.VERCEL_GIT_COMMIT_REF || 'default'}` : 'asechka:together:v1',
    secret = () => process.env.SESSION_SECRET,
    cache = null,
    photos = null,
    hotCacheRef = null,
    preferFallbackBase = false,
  } = {}) {
    this.token = token;
    this.fetcher = fetcher;
    this.now = now;
    this.fallback = fallback;
    this.redisUrl = redisUrl;
    this.redisClient = redisClient;
    this.redisPrefix = redisPrefix;
    this.secret = secret;
    this.redisConnecting = null;
    this.cache = cache || new Map();
    this.photos = photos || new Map();
    this._hotCacheRef = hotCacheRef || { value: null };
    this.preferFallbackBase = preferFallbackBase;
    this._hotKeySecret = '';
    this._hotKeyBuf = null;
    this._widgetMem = new Map();
  }
  get hotCache() { return this._hotCacheRef.value; }
  set hotCache(v) { this._hotCacheRef.value = v; }
  get writable() { return !!this.token() || (this.constructor === GitHubTogetherStore && this.hasRedis()); }
  hasRedis() { return Boolean(this.redisClient || (typeof this.redisUrl === 'function' ? this.redisUrl() : this.redisUrl)); }
  hotKey() { return `${this.redisPrefix}:hot`; }
  widgetStyleKey(actor) { return `${this.redisPrefix}:widget-style:${actor}`; }
  widgetLatestKey() { return `${this.redisPrefix}:widget-style:_latest`; }
  widgetBgKey(actor, target) { return `${this.redisPrefix}:widget-bg:${actor}:${target}`; }
  voiceNoteKey(id) { return `${this.redisPrefix}:voice:${id}`; }
  async saveVoiceAudio(id, mime, audioBase64) {
    if (!UUID.test(id || '')) throw new TogetherError('Invalid voice note id.', 400);
    const client = await this.connectRedis();
    if (!client) throw new TogetherError('Connect voice storage before sending a recording.', 503);
    const key = this.voiceNoteKey(id);
    const created = await client.set(key, this.sealHot({ mime, b64: audioBase64 }), { NX: true });
    if (created === 'OK') return;
    const saved = this.openHot(await client.get(key));
    if (!saved) throw new TogetherError('Recording could not be confirmed. Retry in a moment.', 503);
    if (saved.mime !== mime || saved.b64 !== audioBase64) {
      throw new TogetherError('This recording was already saved with different audio.', 409);
    }
  }
  async readVoiceAudio(id) {
    if (!UUID.test(id || '')) return null;
    const raw = await this._kvGet(this.voiceNoteKey(id));
    const parsed = this.openHot(raw);
    if (!parsed || typeof parsed.b64 !== 'string' || !parsed.b64) return null;
    return { mime: parsed.mime || 'audio/mp4', bytes: Buffer.from(parsed.b64, 'base64') };
  }
  async deleteVoiceAudio(id) {
    if (!UUID.test(id || '')) return;
    await this._kvDel(this.voiceNoteKey(id));
  }
  async _kvGet(key) {
    const client = await this.connectRedis().catch(() => null);
    if (client) return client.get(key);
    return this._widgetMem.get(key) ?? null;
  }
  async _kvSet(key, value) {
    const client = await this.connectRedis().catch(() => null);
    if (client) { await client.set(key, value); return; }
    this._widgetMem.set(key, value);
  }
  async _kvDel(key) {
    const client = await this.connectRedis().catch(() => null);
    if (client) { await client.del(key); return; }
    this._widgetMem.delete(key);
  }
  async readLatestWidgetActor() {
    const latest = await this._kvGet(this.widgetLatestKey());
    return ['asnat', 'youssef'].includes(latest) ? latest : null;
  }
  async readWidgetStyle(actor, { allowLatestFallback = false } = {}) {
    const primary = ['asnat', 'youssef'].includes(actor) ? actor : 'asnat';
    const readFor = async who => {
      const raw = await this._kvGet(this.widgetStyleKey(who));
      const parsed = this.openHot(raw);
      return parsed && typeof parsed === 'object' ? { ...parsed, actor: who } : null;
    };
    const direct = await readFor(primary);
    if (direct && !allowLatestFallback) return direct;
    if (allowLatestFallback) {
      const latest = await this._kvGet(this.widgetLatestKey());
      if (latest && ['asnat', 'youssef'].includes(latest)) {
        const latestStyle = await readFor(latest);
        if (latestStyle) return latestStyle;
      }
    }
    return direct;
  }
  async readWidgetBackground(actor, target, { allowLatestFallback = false } = {}) {
    const cleanTarget = String(target || '');
    if (!WIDGET_BG_TARGETS.has(cleanTarget)) return null;
    let resolved = ['asnat', 'youssef'].includes(actor) ? actor : 'asnat';
    if (allowLatestFallback) {
      const latest = await this._kvGet(this.widgetLatestKey());
      if (latest && ['asnat', 'youssef'].includes(latest)) resolved = latest;
    }
    let raw = await this._kvGet(this.widgetBgKey(resolved, cleanTarget));
    if (!raw && allowLatestFallback && resolved !== actor && ['asnat', 'youssef'].includes(actor)) {
      raw = await this._kvGet(this.widgetBgKey(actor, cleanTarget));
    }
    const parsed = this.openHot(raw);
    if (!parsed || typeof parsed.jpg !== 'string' || !parsed.jpg) return null;
    return Buffer.from(parsed.jpg, 'base64');
  }
  async saveWidgetStyle(input) {
    const actor = ['asnat', 'youssef'].includes(input?.actor) ? input.actor : 'asnat';
    if (input?.touchActorOnly === true) {
      await this._kvSet(this.widgetLatestKey(), actor);
      const current = await this.readWidgetStyle(actor, { allowLatestFallback: false });
      return current || { actor, dim: 0.42, revision: 0, frames: {}, hasAll: false, kinds: [] };
    }
    const existing = (await this.readWidgetStyle(actor, { allowLatestFallback: false })) || {
      dim: 0.42,
      revision: 0,
      frames: {},
      hasAll: false,
      kinds: [],
    };
    const style = {
      dim: typeof existing.dim === 'number' ? existing.dim : 0.42,
      revision: Number(existing.revision) || 0,
      frames: existing.frames && typeof existing.frames === 'object' ? { ...existing.frames } : {},
      hasAll: Boolean(existing.hasAll),
      kinds: Array.isArray(existing.kinds) ? existing.kinds.map(Number).filter(n => Number.isInteger(n) && n >= 0 && n <= 9) : [],
    };
    if (typeof input?.dim === 'number' && Number.isFinite(input.dim)) {
      style.dim = Math.min(0.75, Math.max(0.12, input.dim));
    }
    const hasTarget = input?.target !== undefined && input?.target !== null && input?.target !== '';
    if (hasTarget) {
      const target = String(input.target);
      if (!WIDGET_BG_TARGETS.has(target)) {
        throw new TogetherError('Invalid widget background target.', 400);
      }
      if (input.clear === true) {
        await this._kvDel(this.widgetBgKey(actor, target));
        delete style.frames[target];
        if (target === 'all') style.hasAll = false;
        else style.kinds = style.kinds.filter(k => String(k) !== target);
      } else if (typeof input.imageBase64 === 'string' && input.imageBase64.length > 0) {
        let encoded = input.imageBase64.trim();
        if (encoded.startsWith('data:image/jpeg;base64,')) encoded = encoded.slice(23);
        if (!/^[A-Za-z0-9+/]+={0,2}$/.test(encoded)) {
          throw new TogetherError('Widget photo could not be read.', 400);
        }
        const bytes = Buffer.from(encoded, 'base64');
        if (bytes.length < 20 || bytes.length > WIDGET_BG_LIMIT || bytes[0] !== 255 || bytes[1] !== 216) {
          throw new TogetherError('Widget photo must be a valid JPEG under 240 KB.', 400);
        }
        await this._kvSet(this.widgetBgKey(actor, target), this.sealHot({ jpg: encoded }));
        if (target === 'all') style.hasAll = true;
        else if (!style.kinds.includes(Number(target))) style.kinds = [...style.kinds, Number(target)].sort((a, b) => a - b);
        if (!input.frame) style.frames[target] = { scale: 1, offsetX: 0, offsetY: 0 };
      }
      if (input.frame && typeof input.frame === 'object' && input.clear !== true) {
        const scale = Number(input.frame.scale);
        const ox = Number(input.frame.offsetX);
        const oy = Number(input.frame.offsetY);
        style.frames[target] = {
          scale: Number.isFinite(scale) ? Math.min(3, Math.max(1, scale)) : 1,
          offsetX: Number.isFinite(ox) ? Math.min(1, Math.max(-1, ox)) : 0,
          offsetY: Number.isFinite(oy) ? Math.min(1, Math.max(-1, oy)) : 0,
        };
      }
    }
    const epochSec = Math.floor(this.now() / 1000);
    style.revision = Math.max(style.revision + 1, epochSec);
    style.updatedAt = new Date(this.now()).toISOString();
    await this._kvSet(this.widgetStyleKey(actor), this.sealHot(style));
    await this._kvSet(this.widgetLatestKey(), actor);
    return { actor, ...style };
  }
  _deriveHotKey(secret) {
    if (secret === this._hotKeySecret && this._hotKeyBuf) return this._hotKeyBuf;
    this._hotKeyBuf = createHash('sha256').update('asechka-together-hot-v1\0' + secret).digest();
    this._hotKeySecret = secret;
    return this._hotKeyBuf;
  }
  sealHot(value) {
    const raw = JSON.stringify(value);
    const explicit = typeof this.secret === 'function' ? this.secret() : this.secret;
    const secret = primaryDataSecret(explicit);
    if (typeof secret !== 'string' || secret.length < 32) return 'plain:' + raw;
    const key = this._deriveHotKey(secret);
    const iv = randomBytes(12), cipher = createCipheriv('aes-256-gcm', key, iv);
    cipher.setAAD(HOT_ENVELOPE);
    const enc = Buffer.concat([cipher.update(raw, 'utf8'), cipher.final()]);
    return 'enc:' + Buffer.concat([iv, cipher.getAuthTag(), enc]).toString('base64');
  }
  openHot(stored) {
    if (!stored || typeof stored !== 'string') return null;
    try {
      if (stored.startsWith('plain:')) return JSON.parse(stored.slice(6));
      if (stored.startsWith('enc:')) {
        const explicit = typeof this.secret === 'function' ? this.secret() : this.secret;
        const secrets = resolveDataSecrets(explicit);
        if (!secrets.length) return null;
        const buf = Buffer.from(stored.slice(4), 'base64');
        for (const secret of secrets) {
          try {
            const key = this._deriveHotKey(secret);
            const decipher = createDecipheriv('aes-256-gcm', key, buf.subarray(0, 12));
            decipher.setAAD(HOT_ENVELOPE);
            decipher.setAuthTag(buf.subarray(12, 28));
            return JSON.parse(Buffer.concat([decipher.update(buf.subarray(28)), decipher.final()]).toString('utf8'));
          } catch {}
        }
        return null;
      }
      return JSON.parse(stored);
    } catch {
      return null;
    }
  }
  async connectRedis() {
    if (this.redisClient) return this.redisClient;
    const urlString = typeof this.redisUrl === 'function' ? this.redisUrl() : this.redisUrl;
    if (!urlString) return null;
    if (!this.redisConnecting) {
      this.redisConnecting = (async () => {
        const parsed = new URL(urlString);
        if (parsed.protocol !== 'rediss:' && !(parsed.protocol === 'redis:' && ['localhost', '127.0.0.1', 'redis'].includes(parsed.hostname))) {
          throw new TogetherError('Live storage needs TLS.', 503);
        }
        const c = createClient({ url: urlString, socket: { connectTimeout: 4000, reconnectStrategy: false } });
        c.on('error', () => {});
        await c.connect();
        this.redisClient = c;
        return c;
      })().catch(error => { this.redisConnecting = null; throw error; });
    }
    return this.redisConnecting;
  }
  async readHot({ fresh = false } = {}) {
    if (!this.hasRedis()) return null;
    if (!fresh && this.hotCache && this.hotCache.until > this.now()) return this.hotCache.value;
    const client = await this.connectRedis();
    if (!client) return null;
    let stored;
    try { stored = await client.get(this.hotKey()); }
    catch { throw new TogetherError('Shared state is temporarily unavailable. Try again shortly.', 503); }
    const value = checkedHotSnapshot(this.openHot(stored), stored);
    this.hotCache = { value, until: this.now() + 1500 };
    return value;
  }
  async writeHot(data) {
    const client = await this.connectRedis();
    if (!client) return false;
    const key = this.hotKey();
    const useCAS = typeof client.compareSet === 'function';
    const useWatch = !useCAS && typeof client.watch === 'function' && typeof client.multi === 'function';
    if (!useCAS && !useWatch) throw new TogetherError('Atomic shared saving is unavailable. Try again later.', 503);
    for (let attempt = 0; attempt < 4; attempt++) {
      if (useWatch) await client.watch(key);
      try {
        const previous = await client.get(key);
        const current = checkedHotSnapshot(this.openHot(previous), previous);
        // Only a branch commit can add/remove plans. A concurrent heart must not
        // substitute its older plan list for that successfully committed list.
        const hot = extractHotState(current ? mergeHotState(data, current) : data, current);
        hot.bucketList = structuredClone(data.bucketList);
        const payload = this.sealHot(hot);
        const result = useWatch ? await client.multi().set(key, payload).exec() : await client.compareSet(key, previous, payload);
        if (committed(result, useWatch)) {
          this.hotCache = { value: hot, until: this.now() + 1500 };
          return true;
        }
      } catch (error) {
        if (useWatch && typeof client.unwatch === 'function') await client.unwatch().catch(() => {});
        if (useWatch && (error.name === 'WatchError' || error.constructor?.name === 'WatchError')) continue;
        throw error;
      }
    }
    throw new TogetherError('Shared saving is busy. Retry in a moment.', 503);
  }
  async github(path, method = 'GET', body) {
    let response;
    try {
      response = await this.fetcher(repo + path, {
        method, redirect: 'error', cache: 'no-store', signal: AbortSignal.timeout(10000),
        headers: { Authorization: ['Bearer', this.token()].join(' '), Accept: 'application/vnd.github+json', 'X-GitHub-Api-Version': '2026-03-10', 'Content-Type': 'application/json', 'User-Agent': 'Asechka-Together' },
        ...(body ? { body: JSON.stringify(body) } : {}),
      });
    } catch { throw new TogetherError('Our shared connection is taking a little longer. Please try again.'); }
    if (!response.ok) {
      if (method === 'PATCH' && [409, 422].includes(response.status)) throw new TogetherError('Our plans changed while we were saving.', 409);
      throw new TogetherError('Our shared connection needs a little attention. Your memories are safe.');
    }
    try { return await response.json(); } catch { throw new TogetherError('Our shared connection couldn’t be read. Try again shortly.'); }
  }
  async file(path, ref = 'main') {
    let file = await this.github(`/contents/${path}?ref=${ref}`);
    if (file.type !== 'file' || file.size > 10000000 || !SHA.test(file.sha)) throw new TogetherError('This little memory couldn’t be read. Nothing has been changed.');
    if (file.encoding === 'none') file = await this.github(`/git/blobs/${file.sha}`);
    if (file.encoding !== 'base64' || typeof file.content !== 'string') throw new TogetherError('This little memory couldn’t be read. Nothing has been changed.');
    return Buffer.from(file.content, 'base64');
  }
  async jsonFile(path, { ref = 'main', fresh = false } = {}) {
    if (!this.token()) return JSON.parse(await this.fallback(path));
    const cached = this.cache.get(path);
    if (ref === 'main' && !fresh && cached?.until > this.now()) return structuredClone(cached.data);
    let data;
    try { data = JSON.parse((await this.file(path, ref)).toString('utf8')); }
    catch (error) { if (error instanceof TogetherError) throw error; throw new TogetherError('Our saved memories couldn’t be read. Nothing has been changed.'); }
    if (ref === 'main') this.cache.set(path, { data, until: this.now() + 300_000 });
    return structuredClone(data);
  }
  async baseTogether(options = {}) {
    if (this.preferFallbackBase && this.hasRedis() && (!options.ref || options.ref === 'main') && !options.skipHot) {
      const cached = this.cache.get('dist/together.json');
      if (cached?.until > this.now()) return checkedTogether(structuredClone(cached.data));
      try {
        const data = checkedTogether(JSON.parse(await this.fallback('dist/together.json')));
        this.cache.set('dist/together.json', { data, until: this.now() + 300_000 });
        return structuredClone(data);
      } catch {}
    }
    return checkedTogether(await this.jsonFile('dist/together.json', options));
  }
  async edgeJsonFile(path, checkFn, options = {}) {
    if (this.preferFallbackBase && this.hasRedis() && (!options.ref || options.ref === 'main') && !options.fresh) {
      const cached = this.cache.get(path);
      if (cached?.until > this.now()) return checkFn(structuredClone(cached.data));
      try {
        const client = await this.connectRedis();
        if (client) {
          const snap = this.openHot(await client.get(`asechka:snapshot:${path}`));
          if (snap) {
            const valid = checkFn(snap);
            this.cache.set(path, { data: structuredClone(valid), until: this.now() + 300_000 });
            return valid;
          }
        }
      } catch {}
      try {
        const data = checkFn(JSON.parse(await this.fallback(path)));
        this.cache.set(path, { data: structuredClone(data), until: this.now() + 300_000 });
        return data;
      } catch {}
    }
    return checkFn(await this.jsonFile(path, options));
  }
  async saveEdgeSnapshot(path, data) {
    if (!this.hasRedis()) return;
    try {
      const client = await this.connectRedis();
      if (client) await client.set(`asechka:snapshot:${path}`, this.sealHot(data));
    } catch {}
  }
  async read(options = {}) {
    const base = await this.baseTogether(options);
    if (options.skipHot) return base;
    const hot = await this.readHot({ fresh: Boolean(options.fresh || options.freshHot) });
    return hot ? checkedTogether(mergeHotState(base, hot)) : base;
  }
  async memory() {
    const [memories, music] = await Promise.all([
      this.edgeJsonFile('dist/memories.json', d => d),
      this.edgeJsonFile('dist/music.json', d => d),
    ]);
    return dailyMemory(memories, music, new Date(this.now()));
  }
  async photo(kind, id) {
    if (!UUID.test(id) || !['bucket', 'memory'].includes(kind)) throw new TogetherError('This picture couldn’t be found.', 404);
    let path;
    if (kind === 'bucket') {
      if (!(await this.read({ skipHot: true })).bucketList.some(item => item.photoId === id)) throw new TogetherError('This picture couldn’t be found.', 404);
      path = `dist/assets/bucket/${id}.jpg`;
    } else {
      const photo = (await this.jsonFile('dist/memories.json', { fresh: true })).photos?.find(photo => photo.id === id && photoPath.test(photo.src));
      if (!photo) throw new TogetherError('This picture couldn’t be found.', 404);
      path = `dist/${photo.src}`;
    }
    const cached = this.photos.get(path);
    if (cached) return cached;
    const bytes = this.token() ? await this.file(path) : await readFile(new URL(`../${path}`, import.meta.url));
    const image = { bytes, type: path.endsWith('.png') ? 'image/png' : path.endsWith('.webp') ? 'image/webp' : 'image/jpeg' };
    if (this.photos.size >= 10) this.photos.delete(this.photos.keys().next().value);
    this.photos.set(path, image);
    return image;
  }
  async changeHotInRedis(change) {
    const client = await this.connectRedis();
    if (!client) return null;
    const base = await this.baseTogether();
    const key = this.hotKey();
    const useCAS = typeof client.compareSet === 'function';
    const useWatch = !useCAS && typeof client.watch === 'function' && typeof client.multi === 'function';
    if (!useCAS && !useWatch) throw new TogetherError('Atomic shared saving is unavailable. Try again later.', 503);
    for (let attempt = 0; attempt < 4; attempt++) {
      if (useWatch) await client.watch(key);
      try {
        const previous = await client.get(key);
        const currentHot = checkedHotSnapshot(this.openHot(previous), previous);
        if (change.action === 'sendVoiceNote' && currentHot?.removedVoiceIds?.includes(change.operationId)) {
          throw new TogetherError('This recording has already been removed.', 409);
        }
        const merged = currentHot ? checkedTogether(mergeHotState(base, currentHot)) : base;
        const update = changeTogether(merged, change, new Date(this.now()));
        if (!update.changed) {
          if (useWatch && typeof client.unwatch === 'function') await client.unwatch();
          return changeResult(merged, false);
        }
        const hotState = extractHotState(update.data, currentHot, change);
        const payload = this.sealHot(hotState);
        if (useWatch) {
          const result = await client.multi().set(key, payload).exec();
          if (committed(result, true)) { this.hotCache = { value: hotState, until: this.now() + 1500 }; return changeResult(update.data, true); }
          continue;
        }
        if (!committed(await client.compareSet(key, previous, payload), false)) continue;
        this.hotCache = { value: hotState, until: this.now() + 1500 };
        return changeResult(update.data, true);
      } catch (error) {
        if (useWatch && typeof client.unwatch === 'function') await client.unwatch().catch(() => {});
        if (useWatch && (error.name === 'WatchError' || error.constructor?.name === 'WatchError')) continue;
        throw error;
      }
    }
    throw new TogetherError('Shared saving is busy. Retry in a moment.', 503);
  }
  async change(input) {
    if (!this.writable) throw new TogetherError('Shared saving is still being connected. Try again shortly.');
    const change = checkedTogetherChange(input);
    if (change.action === 'sendVoiceNote') {
      const latest = await this.readHot({ fresh: true });
      if (latest?.removedVoiceIds?.includes(change.operationId)) throw new TogetherError('This recording was removed.', 409);
      await this.saveVoiceAudio(change.operationId, change.mime, change.audioBase64);
    }
    // High-frequency state (hearts, vibes, Love Jar notes, voice notes, date ideas, daily prompt) writes to Redis/DO
    // without triggering Git commits or Vercel deployments.
    if (HOT_ACTIONS.has(change.action) && this.hasRedis()) {
      try {
        const updated = await this.changeHotInRedis(change);
        if (updated) {
          if (change.action === 'removeVoiceNote') await this.deleteVoiceAudio(change.id).catch(() => {});
          return updated;
        }
      } catch (error) {
        // One authority per mutation: a failed CAS must not fall through to a stale Git snapshot.
        if (error instanceof TogetherError) throw error;
        throw new TogetherError('Shared saving is temporarily unavailable. Retry your pending change.', 503);
      }
    }
    if (!this.token()) throw new TogetherError('Shared saving is still being connected. Try again shortly.');
    let photoBlob;
    for (let attempt = 0; attempt < 3; attempt++) {
      const ref = await this.github('/git/ref/heads/main'), sha = ref.object?.sha;
      if (!SHA.test(sha)) throw new TogetherError('Our shared connection couldn’t be read. Nothing has been changed.');
      const rawBase = await this.read({ ref: sha, fresh: true, skipHot: true });
      const hot = await this.readHot({fresh: true});
      const base = hot ? checkedTogether(mergeHotState(rawBase, hot)) : rawBase;
      // For plan edits the exact branch revision, not an edge cache, is authoritative.
      base.bucketList = structuredClone(rawBase.bucketList);
      const update = changeTogether(base, change, new Date(this.now()));
      if (!update.changed) return changeResult(base, false);
      const parent = await this.github(`/git/commits/${sha}`);
      if (!SHA.test(parent.tree?.sha)) throw new TogetherError('Our shared connection couldn’t be read. Nothing has been changed.');
      const entries = [{ path: 'dist/together.json', mode: '100644', type: 'blob', content: JSON.stringify(update.data, null, 2) + '\n' }];
      if (change.photo) {
        photoBlob ||= await this.github('/git/blobs', 'POST', { encoding: 'base64', content: change.photo.toString('base64') });
        if (!SHA.test(photoBlob.sha)) throw new TogetherError('Your picture couldn’t be saved. Please try again.');
        entries.push({ path: `dist/assets/bucket/${change.operationId}.jpg`, mode: '100644', type: 'blob', sha: photoBlob.sha });
      }
      const previousPhoto = base.bucketList.find(item => item.id === change.id)?.photoId;
      if (previousPhoto && (change.action === 'removeItem' || change.photo)) entries.push({ path: `dist/assets/bucket/${previousPhoto}.jpg`, mode: '100644', type: 'blob', sha: null });
      const tree = await this.github('/git/trees', 'POST', { base_tree: parent.tree.sha, tree: entries });
      if (!SHA.test(tree.sha)) throw new TogetherError('Our little plans couldn’t be saved. Please try again.');
      const commitMessage = change.action === 'sendHeart' ? 'Leave a little thinking-of-you heart'
        : change.action === 'answerPrompt' ? 'Answer today’s shared question'
        : change.action === 'removeItem' ? 'Remove a little shared plan'
        : 'Save a little shared plan';
      const commit = await this.github('/git/commits', 'POST', { message: commitMessage, tree: tree.sha, parents: [sha] });
      if (!SHA.test(commit.sha)) throw new TogetherError('Our little plans couldn’t be saved. Please try again.');
      try {
        await this.github('/git/refs/heads/main', 'PATCH', { sha: commit.sha, force: false });
        this.cache.clear();
        this.cache.set('dist/together.json', { data: structuredClone(update.data), until: this.now() + 300_000 });
        if (this.hasRedis()) await this.writeHot(update.data);
        return changeResult(update.data, true);
      } catch (error) {
        this.cache.clear();
        if (!(error instanceof TogetherError) || error.status !== 409) throw error;
        // A moving Git branch is temporary infrastructure contention, not a stale user edit.
        if (attempt === 2) throw new TogetherError('Your change is safe on this phone. We’ll retry the shared save shortly.', 503);
      }
    }
  }
}