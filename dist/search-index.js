// Search links carry an opaque record key, never a caption, message or answer.
const list = value => Array.isArray(value) ? value.filter(Boolean) : [];
const from = actor => actor === 'asnat' ? 'From Asnat' : actor === 'youssef' ? 'From Youssef' : '';
export function buildSearchIndex({ memories, together, music, keepsakes, journal, camera }) {
  const items = [];
  function add(page, key, kind, title, date, ...details) {
    if (!title) return;
    const sub = [date?.slice?.(0, 10), ...details].filter(Boolean).join(' · ');
    const href = `/${page}.html?highlight=${encodeURIComponent(key)}`;
    items.push({ kind, title, sub, href });
  }
  list(memories?.quotes).forEach((q, index) => {
    add('quotes', `quote:${q.id || '@' + index}`, 'Quote', typeof q === 'string' ? q : q.text, q.date, q.note);
  });
  list(memories?.photos).forEach((p, index) => {
    if (!p.src) return;
    const collection = p.collection === 'photography' ? 'photography' : 'memories';
    add('pictures', `photo:${p.id || '@' + index}`, collection === 'photography' ? 'Photography' : 'Photo',
      p.caption || p.alt || 'Photo memory', p.date, p.alt, p.author);
    items.at(-1).href += `&collection=${collection}`;
  });
  for (const w of list(together?.bucketList)) add('together', `wish:${w.id}`, w.completed ? 'Done Wish' : 'Bucket List', w.title, w.completedAt || w.createdAt, w.place, w.note);
  for (const d of list(together?.dateIdeas)) add('together', `date:${d.id}`, d.done ? 'Date Done' : 'Date Night', d.title, d.doneAt || d.createdAt, d.category, d.note);
  for (const m of list(together?.messages)) {
    if (m.mode === 'jar') add('index', `note:${m.id}`, 'Love Jar', m.text || m.preview, m.day || m.createdAt, from(m.from));
  }
  for (const v of list(together?.voiceNotes)) add('index', `voice:${v.id}`, 'Voice Note', v.caption || `${v.durationSec}s voice note`, v.createdAt, from(v.from));
  for (const h of list(together?.dailyPrompt?.history)) add('index', `question:${h.day}`, 'Daily Prompt', h.prompt, h.day, h.asnat, h.youssef);
  const song = (t, current) => add('music', `${current ? 'moment' : 'track'}:${t.id}`, current ? 'Song of the moment' : `Music · #${t.rank}`,
    `${t.title} — ${t.artist}`, t.updatedAt, t.album, t.note);
  if (music?.moment) song(music.moment, true);
  for (const t of list(music?.tracks)) song(t, false);
  for (const l of list(keepsakes?.letters)) add('us', `letter:${l.id}`, 'Open When', l.title, l.createdAt, l.text);
  for (const t of list(keepsakes?.things)) add('us', `thing:${t.id}`, 'Little Thing', t.text, t.createdAt);
  for (const j of list(journal?.jokes)) add('journal', `joke:${j.id}`, 'Secret Vocab', j.title, j.createdAt, j.meaning, j.story);
  for (const r of list(camera?.rolls)) {
    if (r.developedAt) add('camera', `roll:${r.id}`, 'Film Roll', r.title || 'Developed roll', r.developedAt, `${r.shots?.length || 0} shots`);
  }
  return items;
}

// Renderers call this when the actual collection is ready. No timer races or substring matching.
let requested = typeof location === 'undefined' ? null : new URLSearchParams(location.search).get('highlight');
export function requestedItem(type) {
  return requested?.startsWith(type + ':') ? requested.slice(type.length + 1) : null;
}
export function revealSearchHit(element, type, id) {
  if (!element || !id || requestedItem(type) !== String(id)) return;
  requestAnimationFrame(() => {
    // The first async read can be superseded before the browser paints.
    if (!element.isConnected || requestedItem(type) !== String(id)) return;
    requested = null;
    element.tabIndex = -1;
    element.dataset.searchHit = '';
    element.focus({ preventScroll: true });
    element.scrollIntoView({ block: 'center', behavior: 'instant' });
    setTimeout(() => delete element.dataset.searchHit, 4200);
  });
}
