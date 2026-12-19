import { authorize, privateHeaders } from './auth.js';
import { publicTogether } from './heart-counts.js';
import { cameraView } from './camera-store.js';
import { checkedTogether } from './together-store.js';
import { checkedMemories } from './memories-store.js';
import { checkedMusic } from './music-store.js';
import { checkedKeepsakes } from './keepsakes-store.js';
import { checkedJournal } from './journal-store.js';
import { APP_VERSION } from './health-api.js';

const json = (body, status = 200, extra = {}) => new Response(JSON.stringify(body, null, 2), {
  status,
  headers: { ...privateHeaders, 'Content-Type': 'application/json; charset=utf-8', ...extra },
});

function esc(value) {
  return String(value ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function actorName(id) {
  return id === 'asnat' || id === 'asechka' ? 'Asnat' : 'Youssef';
}

export function renderScrapbookHtml(archive) {
  const t = archive.together || {};
  const summary = t.heartSummary || {};
  const streak = t.streakStatus || {};
  const messages = (t.messages || []).filter(m => m && m.text).slice(-120).reverse();
  const promptHistory = t.dailyPrompt?.history || [];
  const currentPrompt = t.dailyPrompt || null;
  const dateIdeas = t.dateIdeas || [];
  const bucketList = t.bucketList || [];
  const quotes = archive.memories?.quotes || [];
  const photos = archive.memories?.photos || [];
  const songs = archive.music?.tracks || archive.music?.favorites || [];
  const moment = archive.music?.moment || null;
  const letters = archive.keepsakes?.letters || [];
  const littleThings = archive.keepsakes?.things || archive.keepsakes?.littleThings || [];
  const vocab = archive.journal?.jokes || [];
  const developedRolls = (archive.camera?.rolls || []).filter(r => r && r.developedAt);
  const stamp = String(archive.exportedAt || '').slice(0, 10);
  const backupStatus = archive.backupStatus || { stateComplete: true, sections: {} };
  const failedSections = Object.entries(backupStatus.sections || {}).filter(([, section]) => section.status !== 'complete').map(([name]) => name);
  const sectionAvailable = name => !archive.backupStatus || backupStatus.sections?.[name]?.status === 'complete';
  const continuityNotice = `<aside class="notice${failedSections.length ? ' incomplete' : ''}" role="status">
    <strong>${failedSections.length ? 'Incomplete export' : 'Keepsake scrapbook, not a recovery backup'}</strong>
    ${failedSections.length ? `<p>These sections could not be fully read: ${failedSections.map(name => { const last = backupStatus.sections[name].lastSuccessfulReadAt; return `${esc(name)} (last successful read: ${esc(last || 'unknown')})`; }).join(', ')}. ${esc(backupStatus.previousReadNotice || '')} This partial keepsake export is not a recovery backup. Do not treat it as complete.</p><p><a href="${esc(backupStatus.retryUrl || '/api/backup?retry=1')}">Retry the backup</a></p>` : '<p>This printable scrapbook is not a recovery backup. It omits recovery-only state and media.</p>'}
  </aside>`;

  const renderSection = (title, count, bodyHtml) => `
    <section class="chapter">
      <div class="chapter-head"><h2>${esc(title)}</h2><span class="count">${count}</span></div>
      ${bodyHtml}
    </section>`;

  const loveJarHtml = messages.length
    ? `<div class="grid">${messages.map(m => `
        <article class="card">
          <p class="meta">${esc(actorName(m.from))} → ${esc(actorName(m.to))} · ${esc(m.day || String(m.createdAt || '').slice(0, 10))}${m.pinned ? ' · Pinned' : ''}</p>
          <p class="quote">“${esc(m.text)}”</p>
        </article>`).join('')}</div>`
    : '<p class="empty">No Love Jar notes saved yet.</p>';

  const promptsHtml = promptHistory.length
    ? `<div class="stack">${promptHistory.map(p => `
        <article class="card">
          <p class="meta">${esc(p.day)}${p.customBy ? ` · Asked by ${esc(actorName(p.customBy))}` : ''}</p>
          <h3>${esc(p.prompt)}</h3>
          ${p.asnat ? `<p><strong>Asnat:</strong> ${esc(p.asnat)}</p>` : ''}
          ${p.youssef ? `<p><strong>Youssef:</strong> ${esc(p.youssef)}</p>` : ''}
        </article>`).join('')}</div>`
    : `<p class="empty">${sectionAvailable('together') ? 'No answered daily questions yet.' : 'Daily question data is unavailable.'}</p>`;

  const quoteItems = quotes.map(q => typeof q === 'string' ? { text: q } : q);
  const quotesHtml = quoteItems.length
    ? `<div class="grid">${quoteItems.slice(0, 80).map(q => `
        <article class="card">
          <p class="quote">“${esc(q.text || q.quote || '')}”</p>
          <p class="meta">${esc(q.by || q.author || q.speaker || 'Us')}${q.date ? ` · ${esc(q.date)}` : ''}</p>
        </article>`).join('')}</div>`
    : `<p class="empty">${sectionAvailable('memories') ? 'No saved quotes yet.' : 'Quote data is unavailable.'}</p>`;

  const datesHtml = dateIdeas.length
    ? `<div class="grid">${dateIdeas.map(d => {
        const rA = d.ratings?.asnat ? `Asnat ${'★'.repeat(d.ratings.asnat)}` : '';
        const rY = d.ratings?.youssef ? `Youssef ${'★'.repeat(d.ratings.youssef)}` : '';
        const ratingLine = [rA, rY].filter(Boolean).join(' · ');
        return `<article class="card">
          <p class="meta">${esc(d.category || 'date')} · ${d.done ? 'Done ♡' : 'Up next'}</p>
          <h3>${esc(d.title)}</h3>
          ${d.note ? `<p>${esc(d.note)}</p>` : ''}
          ${ratingLine ? `<p class="meta">${esc(ratingLine)}</p>` : ''}
        </article>`;
      }).join('')}</div>`
    : `<p class="empty">${sectionAvailable('together') ? 'No date night ideas saved yet.' : 'Date night data is unavailable.'}</p>`;

  const plansHtml = bucketList.length
    ? `<div class="grid">${bucketList.map(b => `
        <article class="card">
          <p class="meta">${b.completed ? 'Completed ♡' : 'Dreaming'}${b.place ? ` · ${esc(b.place)}` : ''}</p>
          <h3>${esc(b.title)}</h3>
          ${b.note ? `<p>${esc(b.note)}</p>` : ''}
        </article>`).join('')}</div>`
    : `<p class="empty">${sectionAvailable('together') ? 'No shared plans yet.' : 'Shared plan data is unavailable.'}</p>`;

  const soundtrackHtml = (moment || songs.length)
    ? `${moment ? `<article class="card highlight"><p class="meta">Song of the Moment</p><h3>${esc(moment.title)} — ${esc(moment.artist)}</h3>${moment.note ? `<p>${esc(moment.note)}</p>` : ''}</article>` : ''}
       <div class="grid">${songs.slice(0, 60).map(s => `
        <article class="card">
          <h3>${esc(s.title)}</h3>
          <p class="meta">${esc(s.artist || '')}</p>
          ${s.note ? `<p>${esc(s.note)}</p>` : ''}
        </article>`).join('')}</div>`
    : `<p class="empty">${sectionAvailable('music') ? 'No songs saved yet.' : 'Soundtrack data is unavailable.'}</p>`;

  const keepsakesHtml = (letters.length || littleThings.length)
    ? `<div class="stack">
        ${letters.map(l => `<article class="card"><p class="meta">Open When · ${esc(l.date || l.createdAt || '')}</p><h3>${esc(l.title || 'A letter for us')}</h3><p>${esc(l.text || l.body || '')}</p></article>`).join('')}
        ${littleThings.map(lt => { const txt = typeof lt === 'string' ? lt : (lt.text || lt.title || ''); return `<article class="card"><p class="meta">Little Thing</p><p>${esc(txt)}</p></article>`; }).join('')}
      </div>`
    : `<p class="empty">${sectionAvailable('keepsakes') ? 'No keepsakes saved yet.' : 'Keepsake data is unavailable.'}</p>`;

  const vocabHtml = Array.isArray(vocab) && vocab.length
    ? `<div class="grid">${vocab.slice(0, 80).map(j => `
        <article class="card">
          <h3>${esc(j.title || j.phrase || 'Inside joke')}</h3>
          ${j.meaning ? `<p><strong>Meaning:</strong> ${esc(j.meaning)}</p>` : ''}
          ${(j.story || j.origin) ? `<p class="meta">${esc(j.story || j.origin)}</p>` : ''}
        </article>`).join('')}</div>`
    : `<p class="empty">${sectionAvailable('journal') ? 'No secret vocab entries yet.' : 'Journal data is unavailable.'}</p>`;

  const photosHtml = photos.length
    ? `<div class="grid">${photos.slice(0, 80).map(p => `<article class="card"><p class="meta">${esc(p.collection || 'memories')} · ${esc(p.date || '')}</p><p>${esc(p.caption || p.alt || 'A photo of us')}</p></article>`).join('')}</div>`
    : `<p class="empty">${sectionAvailable('memories') ? 'No photos saved yet.' : 'Photo data is unavailable.'}</p>`;
  const currentPromptHtml = currentPrompt?.prompt
    ? `<article class="card"><h3>${esc(currentPrompt.prompt)}</h3>${currentPrompt.answers?.asnat?.text ? `<p><strong>Asnat:</strong> ${esc(currentPrompt.answers.asnat.text)}</p>` : ''}${currentPrompt.answers?.youssef?.text ? `<p><strong>Youssef:</strong> ${esc(currentPrompt.answers.youssef.text)}</p>` : ''}</article>`
    : '';

  return `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width,initial-scale=1">
  <title>Our Little Universe — Keepsake Scrapbook (${esc(stamp)})</title>
  <style>
    :root { --ink:#2b1f3b; --muted:#6f5f87; --accent:#7c5cbf; --bg:#faf6ff; --card:#ffffff; --line:#e6dbf7; }
    * { box-sizing:border-box; }
    body { margin:0; font:15px/1.6 Georgia, 'Times New Roman', serif; color:var(--ink); background:var(--bg); padding:32px 20px 64px; }
    .wrap { max-width:860px; margin:0 auto; }
    .cover { background:linear-gradient(135deg,#efe6ff,#fff7fb); border:1px solid var(--line); border-radius:24px; padding:32px; margin-bottom:28px; text-align:center; }
    .cover h1 { margin:0 0 8px; font-size:32px; color:var(--ink); }
    .cover p { margin:4px 0; color:var(--muted); font-family:system-ui,-apple-system,sans-serif; }
    .stats { display:flex; flex-wrap:wrap; justify-content:center; gap:14px; margin-top:20px; font-family:system-ui,-apple-system,sans-serif; }
    .stat { background:#fff; border:1px solid var(--line); border-radius:14px; padding:10px 18px; }
    .stat strong { display:block; font-size:20px; color:var(--accent); }
    .stat span { font-size:12px; color:var(--muted); }
    .print-bar { text-align:center; margin-bottom:20px; font-family:system-ui,-apple-system,sans-serif; }
    .print-btn { background:var(--accent); color:#fff; border:0; border-radius:999px; padding:10px 22px; font-size:14px; font-weight:600; cursor:pointer; }
    .chapter { margin:28px 0; page-break-inside:avoid; }
    .chapter-head { display:flex; align-items:baseline; justify-content:space-between; border-bottom:1.5px solid var(--line); padding-bottom:6px; margin-bottom:14px; }
    .chapter-head h2 { margin:0; font-size:22px; color:var(--accent); }
    .count { font-family:system-ui,-apple-system,sans-serif; font-size:12px; color:var(--muted); }
    .grid { display:grid; grid-template-columns:repeat(auto-fill,minmax(250px,1fr)); gap:12px; }
    .stack { display:flex; flex-direction:column; gap:12px; }
    .card { background:var(--card); border:1px solid var(--line); border-radius:16px; padding:14px 16px; break-inside:avoid; }
    .card.highlight { background:#f5eeff; border-color:#cbb6f0; margin-bottom:12px; }
    .card h3 { margin:4px 0 6px; font-size:16px; }
    .card p { margin:4px 0; white-space:pre-wrap; }
    .quote { font-style:italic; }
    .meta { font-family:system-ui,-apple-system,sans-serif; font-size:12px; color:var(--muted); }
    .empty { color:var(--muted); font-style:italic; }
    .notice { border:2px solid #8b6b18; background:#fff9df; color:#332b14; padding:14px 18px; margin:0 0 20px; font-family:system-ui,-apple-system,sans-serif; }
    .notice.incomplete { border-color:#9b2525; background:#fff0ee; color:#4a1717; }
    @media print {
      body { background:#fff; padding:0; }
      .no-print { display:none !important; }
      .cover, .card { box-shadow:none; }
      .chapter { page-break-inside:auto; }
    }
  </style>
</head>
<body>
  <div class="wrap">
    <div class="print-bar no-print">
      <button class="print-btn" type="button" onclick="window.print()">Print or Save as PDF ♡</button>
    </div>
    ${continuityNotice}
    <header class="cover">
      <h1>Our Little Universe ♡</h1>
      <p>Keepsake Scrapbook · Asnat &amp; Youssef · Exported ${esc(stamp)} · v${esc(archive.version || APP_VERSION)}</p>
      <div class="stats">
        <div class="stat"><strong>${sectionAvailable('together') ? Number(summary.total || 0).toLocaleString() : '—'}</strong><span>Total hearts</span></div>
        <div class="stat"><strong>${sectionAvailable('together') ? Number(streak.days ?? streak.current ?? 0) : '—'}</strong><span>Day streak</span></div>
        <div class="stat"><strong>${sectionAvailable('memories') ? photos.length : '—'}</strong><span>Photos saved</span></div>
        <div class="stat"><strong>${sectionAvailable('memories') ? quotes.length : '—'}</strong><span>Quotes kept</span></div>
        <div class="stat"><strong>${sectionAvailable('together') ? messages.length : '—'}</strong><span>Love Jar notes</span></div>
        ${developedRolls.length ? `<div class="stat"><strong>${developedRolls.length}</strong><span>Film rolls</span></div>` : ''}
      </div>
    </header>
    ${renderSection('Our Love Jar', messages.length, loveJarHtml)}
    ${currentPromptHtml ? renderSection('Today’s Question', 1, currentPromptHtml) : ''}
    ${renderSection('Answered Daily Questions', promptHistory.length, promptsHtml)}
    ${renderSection('Quotes & Little Lines', quotes.length, quotesHtml)}
    ${renderSection('Our Photos', photos.length, photosHtml)}
    ${renderSection('Date Night & Watchlist', dateIdeas.length, datesHtml)}
    ${renderSection('Our Shared Plans', bucketList.length, plansHtml)}
    ${renderSection('Our Soundtrack', songs.length, soundtrackHtml)}
    ${renderSection('Letters & Little Things', letters.length + littleThings.length, keepsakesHtml)}
    ${renderSection('Secret Vocab', Array.isArray(vocab) ? vocab.length : 0, vocabHtml)}
  </div>
</body>
</html>`;
}

const emptySection = () => ({ status: 'failed', attempts: 0, lastSuccessfulReadAt: null });
const hasData = (name, input) => {
  if (input === null || input === undefined) return false;
  const value = name === 'music' ? input.data ?? input : input;
  try {
    if (name === 'together') checkedTogether(value);
    else if (name === 'memories') checkedMemories(value);
    else if (name === 'music') checkedMusic(value);
    else if (name === 'keepsakes') {
      if (value.since) checkedKeepsakes({ ...value, things: value.things || value.littleThings || [] });
      else if (value.version !== 1 || !Array.isArray(value.letters) || !Array.isArray(value.things || value.littleThings)) return false;
    }
    else if (name === 'journal') {
      if (['jokes','victories','recipes'].some(key => key in value && !Array.isArray(value[key]))) return false;
      if (value.jokes !== undefined && value.victories === undefined && value.recipes === undefined) {
        if (value.version !== 1 || !Array.isArray(value.jokes)) return false;
      } else checkedJournal({ version: value.version, jokes: value.jokes || [], victories: value.victories || [], recipes: value.recipes || [] });
    }
    else if (name === 'camera') cameraView(value);
    else return false;
    return true;
  } catch {
    return false;
  }
};

async function readBackupSection(name, reader, now, lastSuccessAt) {
  for (let attempts = 1; attempts <= 2; attempts++) {
    try {
      const data = await reader();
      if (!hasData(name, data)) throw new Error('missing or invalid section');
      const successAt = now().toISOString();
      lastSuccessAt.set(name, successAt);
      return { data, status: { status: 'complete', attempts, lastSuccessfulReadAt: successAt } };
    } catch {
      if (attempts === 2) return { data: null, status: { ...emptySection(), attempts: 2, lastSuccessfulReadAt: lastSuccessAt.get(name) || null } };
    }
  }
}

export function createBackupAPI({
  together = null,
  memories = null,
  music = null,
  keepsakes = null,
  journal = null,
  camera = null,
  readStatusRef = null,
  now = () => new Date(),
} = {}) {
  const lastSuccessAt = readStatusRef?.lastSuccessAt || new Map();
  if (readStatusRef && !readStatusRef.lastSuccessAt) readStatusRef.lastSuccessAt = lastSuccessAt;
  return async request => {
    const denied = await authorize(request);
    if (denied) return denied;
    if (request.method !== 'GET') return json({ error: 'Method not allowed.' }, 405);

    const url = new URL(request.url);
    const date = now();
    const stamp = date.toISOString().slice(0, 10);
    const [togetherRead, memoriesRead, musicRead, keepsakesRead, journalRead, cameraRead] = await Promise.all([
      readBackupSection('together', () => together?.read({ fresh: true }), now, lastSuccessAt),
      readBackupSection('memories', () => memories?.read({ fresh: true }), now, lastSuccessAt),
      readBackupSection('music', () => music?.read({ fresh: true }), now, lastSuccessAt),
      readBackupSection('keepsakes', () => keepsakes?.read({ fresh: true }), now, lastSuccessAt),
      readBackupSection('journal', () => journal?.read({ fresh: true }), now, lastSuccessAt),
      readBackupSection('camera', () => camera?.read({ fresh: true }), now, lastSuccessAt),
    ]);
    const musicData = musicRead.data?.data ?? musicRead.data;
    const cameraRaw = cameraRead.data;
    const memoriesData = memoriesRead.data;
    const togetherRaw = togetherRead.data;
    const sectionStatus = {
      together: togetherRead.status,
      memories: memoriesRead.status,
      music: musicRead.status,
      keepsakes: keepsakesRead.status,
      journal: journalRead.status,
      camera: cameraRead.status,
    };
    const stateNames = ['together', 'memories', 'music', 'keepsakes', 'journal', 'camera'];
    const missingSections = stateNames.filter(name => sectionStatus[name].status !== 'complete');
    const stateComplete = missingSections.length === 0;
    const complete = stateComplete;
    const retry = url.searchParams.has('retry');
    const retryUrl = url.searchParams.get('format') ? `/api/backup?format=${encodeURIComponent(url.searchParams.get('format'))}&retry=1` : '/api/backup?retry=1';
    const archive = {
      format: 'asechka-keepsake-backup-v1',
      version: APP_VERSION,
      exportedAt: date.toISOString(),
      // A keepsake may include saved jar letters, never one-time messages or previews.
      together: togetherRaw ? publicTogether({
        ...togetherRaw,
        messages: (togetherRaw.messages || []).filter(message => message?.mode === 'jar'),
      }, date, '', '') : null,
      memories: memoriesData,
      music: musicData,
      keepsakes: keepsakesRead.data,
      journal: journalRead.data,
      camera: cameraRaw ? cameraView(cameraRaw, date) : null,
      backupStatus: {
        complete,
        stateComplete,
        sections: sectionStatus,
        recoveryBackup: false,
        recoveryComplete: false,
        missingSections,
        retryUrl,
        retry,
        previousReadNotice: 'The previous content is not included.',
        notice: stateComplete ? 'Complete state export, not a recovery backup: media, voice notes and Time Vault contents are not included.' : 'Incomplete state export, not a recovery backup: media, voice notes and Time Vault contents are not included.',
      },
    };
    const fmt = (url.searchParams.get('format') || '').toLowerCase();
    if (fmt === 'scrapbook' || fmt === 'html') {
      return new Response(renderScrapbookHtml(archive), {
        status: missingSections.length ? 503 : 200,
        headers: {
          ...privateHeaders,
          'Content-Type': 'text/html; charset=utf-8',
          'Content-Disposition': `inline; filename="asechka-keepsake-scrapbook-${stamp}.html"`,
          ...(missingSections.length ? { 'Retry-After': '5' } : {}),
        },
      });
    }
    return json(archive, missingSections.length ? 503 : 200, {
      ...(!missingSections.length ? { 'Content-Disposition': `attachment; filename="asechka-keepsake-backup-${stamp}.json"` } : {}),
      ...(missingSections.length ? { 'Retry-After': '5' } : {}),
    });
  };
}