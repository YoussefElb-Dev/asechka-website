import { heartDay } from './heart-counts.js';

const people = ['asnat', 'youssef'];
const DAY = /^\d{4}-\d{2}-\d{2}$/;
const validTimestamp = value => typeof value === 'string' && Number.isFinite(Date.parse(value));

export function checkedMessages(messages) {
  if (messages === undefined) return true;
  if (!Array.isArray(messages) || messages.length > 1000) return false;
  const ids = new Set();
  for (const m of messages) {
    if (!m || typeof m !== 'object') return false;
    if (typeof m.id !== 'string' || !m.id || m.id.length > 64 || ids.has(m.id)) return false;
    if (!people.includes(m.from) || !people.includes(m.to) || m.from === m.to) return false;
    if (m.text !== undefined && (typeof m.text !== 'string' || m.text.length > 1000)) return false;
    if (typeof m.preview !== 'string' || m.preview.length > 200) return false;
    if (typeof m.day !== 'string' || !DAY.test(m.day)) return false;
    if (!validTimestamp(m.createdAt) || !(m.closedAt === null || validTimestamp(m.closedAt))) return false;
    if (m.mode !== undefined && m.mode !== 'once' && m.mode !== 'jar') return false;
    if (m.pinned !== undefined && typeof m.pinned !== 'boolean') return false;
    ids.add(m.id);
  }
  return true;
}

export function messageChange(data, change, now) {
  const fail = (message, status = 400) => { throw Object.assign(new Error(message), { status }); };
  if (!people.includes(change.actor)) fail('Choose who you are first.');
  const messages = data.messages ||= [];
  if (change.action === 'sendMessage') {
    if (typeof change.text !== 'string' || !change.text.trim() || change.text.length > 1000) {
      fail('Write a little message, up to 1,000 characters.');
    }
    const mode = change.mode === 'jar' ? 'jar' : 'once';
    const pinned = mode === 'jar' ? (change.pinned !== false) : false;
    const trimmed = change.text.trim();
    const preview = Array.from(trimmed.replace(/\s+/g, ' ')).slice(0, 60).join('') + (Array.from(trimmed).length > 60 ? '…' : '');
    const existing = messages.find(m => m.id === change.operationId);
    if (existing) {
      if (existing.from !== change.actor || (existing.mode ?? 'once') !== mode || existing.preview !== preview ||
          (existing.text !== undefined && existing.text !== trimmed) ||
          (existing.textLength !== undefined && existing.textLength !== trimmed.length)) {
        fail('This save belongs to a different message. Refresh before retrying.', 409);
      }
      return false;
    }
    const day = heartDay(now);
    if (messages.filter(m => m.from === change.actor && m.day === day).length >= 3) {
      fail('Your three messages for today are already sent. A new day starts at midnight Eastern.', 429);
    }
    if (pinned) {
      for (const prior of messages) if (prior.pinned) prior.pinned = false;
    }
    messages.push({
      id: change.operationId,
      from: change.actor,
      to: change.actor === 'asnat' ? 'youssef' : 'asnat',
      text: trimmed,
      textLength: trimmed.length,
      preview,
      day,
      createdAt: now.toISOString(),
      closedAt: null,
      ...(mode === 'jar' ? { mode: 'jar', pinned } : {}),
    });
    if (messages.length > 500) {
      let excess = messages.length - 500;
      for (let i = 0; i < messages.length && excess > 0; ) {
        const item = messages[i];
        if (item.mode !== 'jar' && item.closedAt && item.day !== day) {
          messages.splice(i, 1);
          excess--;
        } else {
          i++;
        }
      }
    }
    return true;
  }
  if (change.action === 'pinMessage') {
    const message = messages.find(m => m.id === change.id);
    if (!message || message.mode !== 'jar' || typeof message.text !== 'string') {
      fail('Only kept Love Jar notes can be pinned.', 404);
    }
    const wantPinned = Boolean(change.pinned);
    if (Boolean(message.pinned) === wantPinned) return false;
    if (wantPinned) {
      for (const prior of messages) if (prior.pinned) prior.pinned = false;
    }
    message.pinned = wantPinned;
    return true;
  }
  const message = messages.find(m => m.id === change.id);
  if (!message || message.to !== change.actor) fail('This message belongs to the other person.', 403);
  if (message.closedAt) return false;
  message.closedAt = now.toISOString();
  // Keep Love Jar notes readable in full; close-once notes retain only a short preview.
  if (message.mode !== 'jar') {
    delete message.text;
  }
  return true;
}
