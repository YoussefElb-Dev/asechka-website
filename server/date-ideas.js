import { randomInt } from 'node:crypto';
import { UUID } from './daily-memory.js';

const PEOPLE = ['asnat', 'youssef'];
export const DATE_CATEGORIES = ['movie', 'show', 'date', 'food', 'cozy'];
const MAX_DATE_IDEAS = 120;
const validTimestamp = value => typeof value === 'string' && Number.isFinite(Date.parse(value));
const validRating = value => value === null || value === undefined || (Number.isInteger(value) && value >= 1 && value <= 5);

export function checkedDateIdeas(list) {
  if (list === undefined) return true;
  if (!Array.isArray(list) || list.length > MAX_DATE_IDEAS) return false;
  const ids = new Set();
  for (const item of list) {
    if (!item || typeof item !== 'object') return false;
    if (!UUID.test(item.id || '') || ids.has(item.id)) return false;
    if (typeof item.title !== 'string' || !item.title.trim() || item.title.length > 120) return false;
    if (!DATE_CATEGORIES.includes(item.category)) return false;
    if (typeof (item.note ?? '') !== 'string' || (item.note ?? '').length > 400) return false;
    if (item.addedBy && !PEOPLE.includes(item.addedBy)) return false;
    if (typeof item.done !== 'boolean') return false;
    if (!validTimestamp(item.createdAt)) return false;
    if (item.doneAt !== null && item.doneAt !== undefined && !validTimestamp(item.doneAt)) return false;
    const r = item.ratings || {};
    if (!validRating(r.asnat) || !validRating(r.youssef)) return false;
    ids.add(item.id);
  }
  return true;
}

export function checkedDateIdeaChange(input) {
  const fail = (message, status = 400) => { throw Object.assign(new Error(message), { status }); };
  if (!input || !['saveDateIdea', 'removeDateIdea', 'pickDateIdea'].includes(input.action) || !UUID.test(input.operationId || '')) {
    fail('Try that date idea again.');
  }
  const actor = PEOPLE.includes(input.actor) ? input.actor : 'youssef';
  if (input.action === 'removeDateIdea') {
    if (!UUID.test(input.id || '')) fail('Choose a date idea to remove.');
    return { action: 'removeDateIdea', operationId: input.operationId, actor, id: input.id };
  }
  if (input.action === 'pickDateIdea') {
    const category = input.category && input.category !== 'all' ? input.category : 'all';
    if (category !== 'all' && !DATE_CATEGORIES.includes(category)) fail('Choose a valid category to spin.');
    if (input.ideaId !== undefined && input.ideaId !== null && !UUID.test(input.ideaId)) fail('Invalid date idea.');
    return {
      action: 'pickDateIdea',
      operationId: input.operationId,
      actor,
      category,
      ...(input.ideaId ? { ideaId: input.ideaId } : {}),
    };
  }
  const id = UUID.test(input.id || '') ? input.id : input.operationId;
  const title = typeof input.title === 'string' ? input.title.trim() : '';
  if (!title || title.length > 120) fail('Give your date or watch idea a title (up to 120 characters).');
  const category = DATE_CATEGORIES.includes(input.category) ? input.category : 'date';
  const note = typeof input.note === 'string' ? input.note.trim() : '';
  if (note.length > 400) fail('Keep the note under 400 characters.');
  const done = Boolean(input.done);
  let ratings;
  if (input.ratings && typeof input.ratings === 'object') {
    const a = input.ratings.asnat === undefined ? undefined : (input.ratings.asnat === null ? null : Number(input.ratings.asnat));
    const y = input.ratings.youssef === undefined ? undefined : (input.ratings.youssef === null ? null : Number(input.ratings.youssef));
    if (!validRating(a) || !validRating(y)) fail('Ratings must be between 1 and 5 stars.');
    ratings = {};
    if (a !== undefined) ratings.asnat = a;
    if (y !== undefined) ratings.youssef = y;
  }
  return {
    action: 'saveDateIdea',
    operationId: input.operationId,
    actor,
    id,
    title,
    category,
    note,
    done,
    ...(ratings ? { ratings } : {}),
  };
}

export function applyDateIdeaChange(data, change, now = new Date()) {
  const fail = (message, status = 400) => { throw Object.assign(new Error(message), { status }); };
  const list = data.dateIdeas ||= [];
  const time = now.toISOString();

  if (change.action === 'removeDateIdea') {
    const idx = list.findIndex(item => item.id === change.id);
    if (idx < 0) return false;
    list.splice(idx, 1);
    if (data.dateSpin?.ideaId === change.id) data.dateSpin = null;
    return true;
  }

  if (change.action === 'pickDateIdea') {
    if (data.dateSpin?.id === change.operationId) return false;
    const pool = list.filter(item => !item.done && (change.category === 'all' || item.category === change.category));
    if (!pool.length) {
      fail(change.category === 'all'
        ? 'Add at least one unwatched or undone idea first before spinning!'
        : 'No open ideas in this category yet — add one or spin All.', 400);
    }
    const chosen = (change.ideaId && pool.find(item => item.id === change.ideaId))
      || pool[randomInt(0, pool.length)];
    data.dateSpin = {
      id: change.operationId,
      ideaId: chosen.id,
      title: chosen.title,
      category: chosen.category,
      note: chosen.note || '',
      pickedBy: change.actor,
      pickedAt: time,
    };
    return true;
  }

  const idx = list.findIndex(item => item.id === change.id);
  const current = idx >= 0 ? list[idx] : null;
  if (current?.revision === change.operationId) return false;
  if (!current && list.length >= MAX_DATE_IDEAS) {
    fail('Our date night list is full (120 ideas). Clear a finished one first.', 400);
  }
  const nextRatings = {
    asnat: current?.ratings?.asnat ?? null,
    youssef: current?.ratings?.youssef ?? null,
    ...(change.ratings || {}),
  };
  if (!change.done) {
    nextRatings.asnat = null;
    nextRatings.youssef = null;
  }
  const item = {
    id: change.id,
    title: change.title,
    category: change.category,
    note: change.note,
    addedBy: current?.addedBy || change.actor,
    done: change.done,
    doneAt: change.done ? (current?.doneAt || time) : null,
    ratings: nextRatings,
    createdAt: current?.createdAt || time,
    updatedAt: time,
    revision: change.operationId,
  };
  if (current) list[idx] = item;
  else list.push(item);
  return true;
}
