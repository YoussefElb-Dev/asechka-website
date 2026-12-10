import { authorize, privateHeaders } from './auth.js';
import { publicTogether } from './heart-counts.js';
import { cameraView } from './camera-store.js';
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
  const dateIdeas = t.dateIdeas || [];
  const bucketList = t.bucketList || [];
  const quotes = archive.memories?.quotes || [];
  const photos = archive.memories?.photos || [];
  const songs = archive.music?.tracks || archive.music?.favorites || [];
  const moment = archive.music?.moment || null;
  const letters = archive.keepsakes?.letters || [];
  const littleThings = archive.keepsakes?.littleThings || [];
  const vocab = archive.journal?.jokes || [];
  const developedRolls = (archive.camera?.rolls || []).filter(r => r && r.developedAt);
  const stamp = String(archive.exportedAt || '').slice(0, 10);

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
    : '<p class="empty">No answered daily questions yet.</p>';

  const quotesHtml = quotes.length
    ? `<div class="grid">${quotes.slice(0, 80).map(q => `
        <article class="card">
          <p class="quote">“${esc(q.text || q.quote || '')}”</p>
          <p class="meta">${esc(q.by || q.author || q.speaker || 'Us')}${q.date ? ` · ${esc(q.date)}` : ''}</p>
        </article>`).join('')}</div>`
    : '<p class="empty">No saved quotes yet.</p>';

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
    : '<p class="empty">No date night ideas saved yet.</p>';

  const plansHtml = bucketList.length
    ? `<div class="grid">${bucketList.map(b => `
        <article class="card">
          <p class="meta">${b.completed ? 'Completed ♡' : 'Dreaming'}${b.place ? ` · ${esc(b.place)}` : ''}</p>
          <h3>${esc(b.title)}</h3>
          ${b.note ? `<p>${esc(b.note)}</p>` : ''}
        </article>`).join('')}</div>`
    : '<p class="empty">No shared plans yet.</p>';

  const soundtrackHtml = (moment || songs.length)
    ? `${moment ? `<article class="card highlight"><p class="meta">Song of the Moment</p><h3>${esc(moment.title)} — ${esc(moment.artist)}</h3>${moment.note ? `<p>${esc(moment.note)}</p>` : ''}</article>` : ''}
       <div class="grid">${songs.slice(0, 60).map(s => `
        <article class="card">
          <h3>${esc(s.title)}</h3>
          <p class="meta">${esc(s.artist || '')}</p>
          ${s.note ? `<p>${esc(s.note)}</p>` : ''}
        </article>`).join('')}</div>`
    : '<p class="empty">No songs saved yet.</p>';

  const keepsakesHtml = (letters.length || littleThings.length)
    ? `<div class="stack">
        ${letters.map(l => `<article class="card"><p class="meta">Open When · ${esc(l.date || l.createdAt || '')}</p><h3>${esc(l.title || 'A letter for us')}</h3><p>${esc(l.body || l.text || '')}</p></article>`).join('')}
        ${littleThings.map(lt => { const txt = typeof lt === 'string' ? lt : (lt.text || lt.title || ''); return `<article class="card"><p class="meta">Little Thing</p><p>${esc(txt)}</p></article>`; }).join('')}
      </div>`
    : '<p class="empty">No keepsakes saved yet.</p>';

  const vocabHtml = Array.isArray(vocab) && vocab.length
    ? `<div class="grid">${vocab.slice(0, 80).map(j => `
        <article class="card">
          <h3>${esc(j.title || j.phrase || 'Inside joke')}</h3>
          ${j.meaning ? `<p><strong>Meaning:</strong> ${esc(j.meaning)}</p>` : ''}
          ${(j.story || j.origin) ? `<p class="meta">${esc(j.story || j.origin)}</p>` : ''}
        </article>`).join('')}</div>`
    : '<p class="empty">No secret vocab entries yet.</p>';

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
    <header class="cover">
      <h1>Our Little Universe ♡</h1>
      <p>Keepsake Scrapbook · Asnat &amp; Youssef · Exported ${esc(stamp)} · v${esc(archive.version || APP_VERSION)}</p>
      <div class="stats">
        <div class="stat"><strong>${Number(summary.total || 0).toLocaleString()}</strong><span>Total hearts</span></div>
        <div class="stat"><strong>${Number(streak.days ?? streak.current ?? 0)}</strong><span>Day streak</span></div>
        <div class="stat"><strong>${photos.length}</strong><span>Photos saved</span></div>
        <div class="stat"><strong>${quotes.length}</strong><span>Quotes kept</span></div>
        <div class="stat"><strong>${messages.length}</strong><span>Love Jar notes</span></div>
        ${developedRolls.length ? `<div class="stat"><strong>${developedRolls.length}</strong><span>Film rolls</span></div>` : ''}
      </div>
    </header>
    ${renderSection('Our Love Jar', messages.length, loveJarHtml)}
    ${renderSection('Answered Daily Questions', promptHistory.length, promptsHtml)}
    ${renderSection('Quotes & Little Lines', quotes.length, quotesHtml)}
    ${renderSection('Date Night & Watchlist', dateIdeas.length, datesHtml)}
    ${renderSection('Our Shared Plans', bucketList.length, plansHtml)}
    ${renderSection('Our Soundtrack', songs.length, soundtrackHtml)}
    ${renderSection('Letters & Little Things', letters.length + littleThings.length, keepsakesHtml)}
    ${renderSection('Secret Vocab', Array.isArray(vocab) ? vocab.length : 0, vocabHtml)}
  </div>
</body>
</html>`;
}

export function createBackupAPI({
  together = null,
  memories = null,
  music = null,
  keepsakes = null,
  journal = null,
  camera = null,
  now = () => new Date(),
} = {}) {
  return async request => {
    const denied = await authorize(request);
    if (denied) return denied;
    if (request.method !== 'GET') return json({ error: 'Method not allowed.' }, 405);

    const safe = async (fn, fallback = null) => {
      try { return fn ? await fn() : fallback; } catch { return fallback; }
    };
    const [togetherRaw, memoriesData, musicData, keepsakesData, journalData, cameraRaw] = await Promise.all([
      safe(() => together.read({ fresh: true })),
      safe(() => memories.read()),
      safe(() => music.read()),
      safe(() => keepsakes.read()),
      safe(() => journal.read()),
      safe(() => camera.read()),
    ]);
    const date = now();
    const stamp = date.toISOString().slice(0, 10);
    const archive = {
      format: 'asechka-keepsake-backup-v1',
      version: APP_VERSION,
      exportedAt: date.toISOString(),
      together: togetherRaw ? publicTogether(togetherRaw, date, '', '') : null,
      memories: memoriesData,
      music: musicData,
      keepsakes: keepsakesData,
      journal: journalData,
      camera: cameraRaw ? cameraView(cameraRaw, date) : null,
    };
    const url = new URL(request.url);
    const fmt = (url.searchParams.get('format') || '').toLowerCase();
    if (fmt === 'scrapbook' || fmt === 'html') {
      return new Response(renderScrapbookHtml(archive), {
        status: 200,
        headers: {
          ...privateHeaders,
          'Content-Type': 'text/html; charset=utf-8',
          'Content-Disposition': `inline; filename="asechka-keepsake-scrapbook-${stamp}.html"`,
        },
      });
    }
    return json(archive, 200, {
      'Content-Disposition': `attachment; filename="asechka-keepsake-backup-${stamp}.json"`,
    });
  };
}
