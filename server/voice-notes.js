import { UUID } from './daily-memory.js';

const PEOPLE = ['asnat', 'youssef'];
export const VOICE_NOTE_LIMIT = 300000; // ~30-60s compressed Opus/AAC
const MAX_VOICE_NOTES = 40;
const ALLOWED_MIME = new Set([
  'audio/webm',
  'audio/mp4',
  'audio/x-m4a',
  'audio/m4a',
  'audio/ogg',
  'audio/aac',
  'audio/mpeg',
  'audio/wav',
]);
const DATA_URL_RE = /^data:(audio\/[a-z0-9.+-]+)(?:;[a-z0-9=.+-]+)*;base64,([A-Za-z0-9+/]+={0,2})$/i;
const validTimestamp = value => typeof value === 'string' && Number.isFinite(Date.parse(value));
const fail = (message, status = 400) => { throw Object.assign(new Error(message), { status }); };

export function checkedVoiceNotes(list) {
  if (list === undefined) return true;
  if (!Array.isArray(list) || list.length > MAX_VOICE_NOTES) return false;
  const ids = new Set();
  for (const item of list) {
    if (!item || typeof item !== 'object') return false;
    if (!UUID.test(item.id || '') || ids.has(item.id)) return false;
    if (!PEOPLE.includes(item.from) || !PEOPLE.includes(item.to) || item.from === item.to) return false;
    if (typeof (item.caption ?? '') !== 'string' || (item.caption ?? '').length > 120) return false;
    if (!Number.isFinite(item.durationSec) || item.durationSec < 1 || item.durationSec > 65) return false;
    if (typeof item.mime !== 'string' || !ALLOWED_MIME.has(item.mime)) return false;
    if (!validTimestamp(item.createdAt)) return false;
    ids.add(item.id);
  }
  return true;
}

export function checkedVoiceAudio(dataUrl) {
  const fail = (message, status = 400) => { throw Object.assign(new Error(message), { status }); };
  if (typeof dataUrl !== 'string' || dataUrl.length > Math.ceil(VOICE_NOTE_LIMIT / 3) * 4 + 80) {
    fail('Keep your voice note under 60 seconds (300 KB max).', 413);
  }
  const match = DATA_URL_RE.exec(dataUrl.trim());
  if (!match) fail('Unsupported audio format. Record a short voice note and try again.');
  const mime = match[1].toLowerCase();
  if (!ALLOWED_MIME.has(mime)) fail('Unsupported audio format.');
  const b64 = match[2];
  if (b64.length % 4 !== 0) fail('Voice note audio could not be read.');
  const bytes = Buffer.from(b64, 'base64');
  if (bytes.length < 64 || bytes.length > VOICE_NOTE_LIMIT) {
    fail('Voice note must be between 1 second and 300 KB.');
  }
  return { mime: mime === 'audio/m4a' || mime === 'audio/x-m4a' ? 'audio/mp4' : mime, bytes, b64 };
}

export function checkedVoiceNoteChange(input) {
  const fail = (message, status = 400) => { throw Object.assign(new Error(message), { status }); };
  if (!input || !['sendVoiceNote', 'markVoiceNoteListened', 'removeVoiceNote'].includes(input.action) || !UUID.test(input.operationId || '')) {
    fail('Try that voice note again.');
  }
  if (!PEOPLE.includes(input.actor)) fail('Choose your profile first.');
  if (input.action === 'markVoiceNoteListened' || input.action === 'removeVoiceNote') {
    if (!UUID.test(input.id || '')) fail('Choose a voice note first.');
    return { action: input.action, operationId: input.operationId, actor: input.actor, id: input.id };
  }
  const audio = checkedVoiceAudio(input.audio);
  const durationSec = Math.max(1, Math.min(60, Math.round(Number(input.durationSec) || 5)));
  const caption = typeof input.caption === 'string' ? input.caption.trim() : '';
  if (caption.length > 120) fail('Keep the voice note caption under 120 characters.');
  return {
    action: 'sendVoiceNote',
    operationId: input.operationId,
    actor: input.actor,
    caption,
    durationSec,
    mime: audio.mime,
    audioBase64: audio.b64,
    audioBytes: audio.bytes,
  };
}

export function applyVoiceNoteChange(data, change, now = new Date()) {
  const list = data.voiceNotes ||= [];
  if (change.action === 'removeVoiceNote') {
    const idx = list.findIndex(item => item.id === change.id);
    if (idx < 0) return false;
    list.splice(idx, 1);
    return true;
  }
  if (change.action === 'markVoiceNoteListened') {
    const item = list.find(n => n.id === change.id);
    if (!item) return false;
    item.listenedBy ||= {};
    if (item.listenedBy[change.actor]) return false;
    item.listenedBy[change.actor] = now.toISOString();
    return true;
  }
  const previous = list.find(item => item.id === change.operationId);
  if (previous) {
    if (previous.from !== change.actor || previous.mime !== change.mime ||
        previous.durationSec !== change.durationSec || (previous.caption || '') !== (change.caption || '')) {
      fail('This save belongs to a different recording. Refresh before retrying.', 409);
    }
    return false;
  }
  list.push({
    id: change.operationId,
    from: change.actor,
    to: change.actor === 'asnat' ? 'youssef' : 'asnat',
    caption: change.caption || '',
    durationSec: change.durationSec,
    mime: change.mime,
    createdAt: now.toISOString(),
    listenedBy: {},
  });
  if (list.length > MAX_VOICE_NOTES) {
    list.splice(0, list.length - MAX_VOICE_NOTES);
  }
  return true;
}