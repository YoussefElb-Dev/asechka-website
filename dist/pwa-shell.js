/**
 * Shared production web shell:
 * - Service Worker registration (PWA offline shell + Web Push)
 * - Light / Dark Lavender theme toggle (persisted + synced with meta theme-color)
 * - Clears all asechka-* localStorage keys when locking the door (/api/logout)
 * - Global Search modal (Cmd/Ctrl+K) across Quotes, Photos, Songs, Bucket List, Love Jar, Vocab & Keepsakes
 * - One-click Keepsake Backup export (/api/backup)
 */
const THEME_KEY = 'asechka-theme';

function resolveTheme(mode) {
  if (mode === 'dark' || mode === 'light') return mode;
  return window.matchMedia?.('(prefers-color-scheme: dark)').matches ? 'dark' : 'light';
}

function applyTheme(mode) {
  const effective = resolveTheme(mode);
  document.documentElement.dataset.theme = effective;
  const meta = document.querySelector('meta[name="theme-color"]');
  if (meta) meta.setAttribute('content', effective === 'dark' ? '#101112' : '#edf2ff');
  document.querySelectorAll('[data-theme-toggle]').forEach(btn => {
    btn.setAttribute('aria-pressed', String(effective === 'dark'));
    btn.textContent = effective === 'dark' ? '☀ Light' : '☾ Dark';
  });
}

let savedTheme = 'light';
try { savedTheme = localStorage.getItem(THEME_KEY) || 'light'; } catch {}
applyTheme(savedTheme);

function clearPrivateLocalStorage() {
  try {
    const toDelete = [];
    for (let i = 0; i < localStorage.length; i++) {
      const k = localStorage.key(i);
      if (k && k.startsWith('asechka-') && k !== THEME_KEY) toDelete.push(k);
    }
    for (const k of toDelete) localStorage.removeItem(k);
  } catch {}
}

document.addEventListener('submit', event => {
  const form = event.target;
  if (form instanceof HTMLFormElement && form.action && form.action.includes('/api/logout')) {
    clearPrivateLocalStorage();
  }
});

if ('serviceWorker' in navigator) {
  window.addEventListener('load', () => {
    navigator.serviceWorker.register('/sw.js', { scope: '/' }).catch(() => {});
  });
}

let searchDialog = null;
let searchIndex = null;
let searchLoadedAt = 0;
let searchLoading = false;

async function safeJson(url) {
  try {
    const res = await fetch(url, { credentials: 'same-origin', headers: { Accept: 'application/json' } });
    if (!res.ok) return null;
    return await res.json();
  } catch { return null; }
}

async function loadSearchIndex(force = false) {
  if (!force && searchIndex && (Date.now() - searchLoadedAt) < 30_000) return searchIndex;
  if (searchLoading) return searchIndex || [];
  searchLoading = true;
  try {
    const [memories, together, music, keepsakes, journal, camera] = await Promise.all([
      safeJson('/api/memories'),
      safeJson('/api/together'),
      safeJson('/api/music'),
      safeJson('/api/keepsakes'),
      safeJson('/api/journal'),
      safeJson('/api/camera'),
    ]);
    const items = [];
    for (const q of memories?.quotes || []) {
      const text = typeof q === 'string' ? q : q.text || '';
      items.push({ kind: 'Quote', title: text, sub: [q.date, q.note].filter(Boolean).join(' · '), href: '/quotes.html' });
    }
    for (const p of memories?.photos || []) {
      items.push({ kind: p.collection === 'photography' ? 'Photography' : 'Photo', title: p.caption || 'Photo memory', sub: p.date || '', href: '/pictures.html' });
    }
    for (const w of together?.bucketList || []) {
      items.push({ kind: w.completed ? 'Done Wish' : 'Bucket List', title: w.title || '', sub: [w.place, w.note].filter(Boolean).join(' · '), href: '/together.html' });
    }
    for (const d of together?.dateIdeas || []) {
      items.push({ kind: d.done ? 'Date Done' : 'Date Night', title: d.title || '', sub: [d.category, d.note].filter(Boolean).join(' · '), href: '/together.html#date-night' });
    }
    for (const m of together?.messages || []) {
      if (m.text || m.preview) {
        items.push({ kind: 'Love Jar', title: m.text || m.preview, sub: `From ${m.from === 'asnat' ? 'Asnat' : 'Youssef'} · ${m.day || ''}`, href: '/together.html' });
      }
    }
    for (const v of together?.voiceNotes || []) {
      items.push({ kind: 'Voice Note', title: v.caption || `${v.durationSec}s voice note`, sub: `From ${v.from === 'asnat' ? 'Asnat' : 'Youssef'}`, href: '/together.html' });
    }
    for (const h of together?.dailyPrompt?.history || []) {
      const ans = [h.asnat ? `Asnat: ${h.asnat}` : '', h.youssef ? `Youssef: ${h.youssef}` : ''].filter(Boolean).join(' · ');
      items.push({ kind: 'Daily Prompt', title: h.prompt || '', sub: `${h.day || ''}${ans ? ' · ' + ans : ''}`, href: '/index.html#daily-prompt' });
    }
    for (const t of music?.tracks || []) {
      items.push({ kind: 'Music', title: `${t.title} — ${t.artist}`, sub: t.note || t.album || '', href: '/music.html' });
    }
    for (const l of keepsakes?.letters || []) {
      items.push({ kind: 'Open When', title: l.title || '', sub: l.body?.slice(0, 110) || '', href: '/us.html' });
    }
    for (const lt of keepsakes?.littleThings || []) {
      const txt = typeof lt === 'string' ? lt : lt.text || '';
      items.push({ kind: 'Little Thing', title: txt, sub: '', href: '/us.html#little-things' });
    }
    for (const j of journal?.jokes || []) {
      items.push({ kind: 'Secret Vocab', title: j.title || j.phrase || '', sub: [j.meaning, j.story || j.origin].filter(Boolean).join(' · '), href: '/journal.html#jokes' });
    }
    for (const v of journal?.victories || []) {
      items.push({ kind: 'Tiny Victory', title: v.title || '', sub: [v.date, v.note].filter(Boolean).join(' · '), href: '/journal.html#victories' });
    }
    for (const r of journal?.recipes || []) {
      items.push({ kind: r.tried ? 'Tried Recipe' : 'Recipe', title: r.title || '', sub: [r.ingredients, r.note].filter(Boolean).join(' · '), href: '/journal.html#recipes' });
    }
    for (const roll of (camera?.rolls || []).filter(r => r && r.developedAt)) {
      items.push({ kind: 'Film Roll', title: roll.name || roll.title || 'Developed roll', sub: `${roll.shots?.length || 0} shots`, href: '/camera.html' });
    }
    searchIndex = items;
    searchLoadedAt = Date.now();
    return items;
  } finally {
    searchLoading = false;
  }
}

function ensureSearchDialog() {
  if (searchDialog) return searchDialog;
  const dialog = document.createElement('dialog');
  dialog.className = 'asechka-search-dialog';
  dialog.setAttribute('aria-label', 'Search our little universe');
  const head = document.createElement('div');
  head.className = 'asechka-search-head';
  const input = document.createElement('input');
  input.type = 'search';
  input.className = 'asechka-search-input';
  input.placeholder = 'Search quotes, photos, wishes, Love Jar, songs, vocab…';
  input.setAttribute('aria-label', 'Search across all collections');
  const refreshBtn = document.createElement('button');
  refreshBtn.type = 'button';
  refreshBtn.className = 'shell-chip';
  refreshBtn.textContent = '↻';
  refreshBtn.title = 'Refresh search index';
  refreshBtn.addEventListener('click', async () => {
    refreshBtn.disabled = true;
    await loadSearchIndex(true);
    refreshBtn.disabled = false;
    dialog.renderResults();
  });
  const closeBtn = document.createElement('button');
  closeBtn.type = 'button';
  closeBtn.className = 'shell-chip';
  closeBtn.textContent = 'Close';
  closeBtn.addEventListener('click', () => dialog.close());
  head.append(input, refreshBtn, closeBtn);

  const body = document.createElement('div');
  body.className = 'asechka-search-body';
  dialog.append(head, body);
  document.body.append(dialog);

  const render = () => {
    const q = input.value.trim().toLowerCase();
    body.replaceChildren();
    if (!searchIndex) {
      const p = document.createElement('p');
      p.className = 'asechka-search-sub';
      p.textContent = 'Loading our collections…';
      body.append(p);
      return;
    }
    const matches = q
      ? searchIndex.filter(item => `${item.kind} ${item.title} ${item.sub}`.toLowerCase().includes(q)).slice(0, 40)
      : searchIndex.slice(0, 12);
    if (!matches.length) {
      const p = document.createElement('p');
      p.className = 'asechka-search-sub';
      p.textContent = q ? `Nothing matched “${input.value.trim()}” yet.` : 'Start typing to search across our universe.';
      body.append(p);
      return;
    }
    for (const item of matches) {
      const link = document.createElement('a');
      link.className = 'asechka-search-item';
      const [baseHref, hashPart] = item.href.split('#');
      const needle = encodeURIComponent((item.title || '').slice(0, 60));
      link.href = `${baseHref}?highlight=${needle}${hashPart ? '#' + hashPart : ''}`;
      link.addEventListener('click', () => { if (dialog.open) dialog.close(); });
      const badge = document.createElement('span');
      badge.className = 'asechka-search-badge';
      badge.textContent = item.kind;
      const title = document.createElement('span');
      title.className = 'asechka-search-title';
      title.textContent = item.title.length > 140 ? item.title.slice(0, 140) + '…' : item.title;
      link.append(badge, title);
      if (item.sub) {
        const sub = document.createElement('span');
        sub.className = 'asechka-search-sub';
        sub.textContent = item.sub.length > 120 ? item.sub.slice(0, 120) + '…' : item.sub;
        link.append(sub);
      }
      body.append(link);
    }
  };

  input.addEventListener('input', render);
  dialog.addEventListener('click', event => {
    const r = dialog.getBoundingClientRect();
    if (event.clientX < r.left || event.clientX > r.right || event.clientY < r.top || event.clientY > r.bottom) dialog.close();
  });
  dialog.renderResults = render;
  dialog.searchInput = input;
  searchDialog = dialog;
  return dialog;
}

async function openGlobalSearch() {
  const dialog = ensureSearchDialog();
  if (!dialog.open) dialog.showModal();
  dialog.searchInput.focus();
  dialog.renderResults();
  if (!searchIndex || (Date.now() - searchLoadedAt) >= 30_000) {
    await loadSearchIndex();
    dialog.renderResults();
  }
}

window.addEventListener('keydown', event => {
  if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === 'k') {
    event.preventDefault();
    openGlobalSearch();
  }
});

function mountShellControls() {
  const actionsHost = document.querySelector('.home-heading-actions') || document.querySelector('.footer-controls') || document.querySelector('.site-header');
  if (!actionsHost || actionsHost.querySelector('[data-theme-toggle]')) return;

  const bar = document.createElement('div');
  bar.className = 'shell-utility-bar';

  const searchBtn = document.createElement('button');
  searchBtn.type = 'button';
  searchBtn.className = 'shell-chip';
  searchBtn.dataset.globalSearch = '1';
  searchBtn.textContent = '⌕ Search';
  searchBtn.title = 'Search everything (Ctrl/⌘K)';
  searchBtn.addEventListener('click', openGlobalSearch);

  const themeBtn = document.createElement('button');
  themeBtn.type = 'button';
  themeBtn.className = 'shell-chip';
  themeBtn.dataset.themeToggle = '1';
  themeBtn.addEventListener('click', () => {
    const next = document.documentElement.dataset.theme === 'dark' ? 'light' : 'dark';
    savedTheme = next;
    try { localStorage.setItem(THEME_KEY, next); } catch {}
    applyTheme(next);
  });

  bar.append(searchBtn, themeBtn);
  actionsHost.append(bar);
  applyTheme(savedTheme);

  const footerControls = document.querySelector('.footer-controls');
  if (footerControls && !footerControls.querySelector('[data-backup-export]')) {
    const scrapbookLink = document.createElement('a');
    scrapbookLink.className = 'shell-chip';
    scrapbookLink.href = '/api/backup?format=scrapbook';
    scrapbookLink.target = '_blank';
    scrapbookLink.rel = 'noopener';
    scrapbookLink.dataset.scrapbookExport = '1';
    scrapbookLink.textContent = '📖 Printable scrapbook';
    const backupLink = document.createElement('a');
    backupLink.className = 'shell-chip';
    backupLink.href = '/api/backup';
    backupLink.download = '';
    backupLink.dataset.backupExport = '1';
    backupLink.textContent = '↓ Keepsake backup';
    footerControls.prepend(scrapbookLink, backupLink);
  }
}

if (document.readyState === 'loading') {
  document.addEventListener('DOMContentLoaded', mountShellControls, { once: true });
} else {
  mountShellControls();
}

// Deep-link scroll & soft highlight for Global Search results (?highlight=...)
(() => {
  const params = new URLSearchParams(window.location.search);
  const highlight = (params.get('highlight') || '').trim().toLowerCase();
  if (!highlight || highlight.length < 2) return;
  let attempts = 0;
  const tryFind = () => {
    attempts++;
    const candidates = document.querySelectorAll('article, .quote-card, .photo-card, .bucket-item, .date-idea-card, .journal-card, .letter-card, .song-card, .hub-card, li');
    for (const el of candidates) {
      if ((el.textContent || '').toLowerCase().includes(highlight)) {
        el.scrollIntoView({ behavior: 'smooth', block: 'center' });
        el.style.outline = '2px solid var(--accent, #6b5cb5)';
        el.style.outlineOffset = '4px';
        setTimeout(() => { el.style.outline = ''; el.style.outlineOffset = ''; }, 3600);
        return;
      }
    }
    if (attempts < 12) setTimeout(tryFind, 300);
  };
  setTimeout(tryFind, 250);
})();
