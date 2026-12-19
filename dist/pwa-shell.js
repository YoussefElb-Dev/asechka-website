import { buildSearchIndex } from './search-index.js';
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
    try {
      for (const key of Object.keys(sessionStorage)) if (key.startsWith('asechka-search-')) sessionStorage.removeItem(key);
    } catch {}
    searchDialog?.remove(); searchDialog = null; searchIndex = null;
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

let unavailable = [];
const sources = ['memories', 'together', 'music', 'keepsakes', 'journal', 'camera'];
async function loadSearchIndex(force = false) {
  if (!force && searchIndex && Date.now() - searchLoadedAt < 30_000) return;
  if (searchLoading) return searchLoading;
  searchLoading = Promise.all(sources.map(async source => {
    try {
      const res = await fetch(`/api/${source}`, { credentials: 'same-origin', cache: 'no-store',
        headers: { Accept: 'application/json' }, signal: AbortSignal.timeout(12000) });
      if (res.ok && !res.redirected) return await res.json();
    } catch { /* Report this collection, not a misleading empty index. */ }
    return null;
  })).then(results => {
    unavailable = sources.filter((name, i) => !results[i]);
    searchIndex = buildSearchIndex(Object.fromEntries(sources.map((name, i) => [name, results[i]])));
    searchLoadedAt = Date.now();
  }).finally(() => { searchLoading = null; });
  searchDialog?.renderResults();
  return searchLoading;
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
  refreshBtn.setAttribute('aria-label', refreshBtn.title);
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
  const status = document.createElement('p');
  status.className = 'asechka-search-status asechka-search-sub';
  status.setAttribute('role', 'status');
  dialog.append(head, status, body);
  document.body.append(dialog);

  const render = () => {
    const q = input.value.trim().toLowerCase();
    body.replaceChildren();
    status.textContent = [searchLoading && searchIndex ? 'Refreshing · Results may be out of date.' : '',
      unavailable.length ? `Unavailable: ${unavailable.join(', ')}. Refresh to retry.` : '',
      'Web journal: secret vocab only. Sealed notes and undeveloped film stay private.'].filter(Boolean).join(' ');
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
      p.textContent = q ? `No matches in available collections for “${input.value.trim()}”. Try another word or refresh.` : 'Start typing to search across our universe.';
      body.append(p);
      return;
    }
    for (const item of matches) {
      const link = document.createElement('a');
      link.className = 'asechka-search-item';
      link.href = item.href; // ?highlight= uses a typed stable ID, not private text.
      link.addEventListener('click', event => {
        if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
        try {
          const key = crypto.randomUUID();
          sessionStorage.setItem('asechka-search-' + key, input.value);
          history.replaceState({ ...history.state, asechkaSearch: key }, '');
        } catch { /* Navigation works even without session storage. */ }
        dialog.close();
      });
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
  dialog.addEventListener('close', () => dialog.opener?.focus({ preventScroll: true }));
  dialog.addEventListener('keydown', event => {
    if (event.isComposing) return;
    const links = [...body.querySelectorAll('a')];
    if (event.target === input && event.key === 'Enter' && links.length) {
      event.preventDefault(); links[0].click(); return;
    }
    const index = links.indexOf(event.target);
    if (event.target !== input && index < 0) return;
    if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
      event.preventDefault();
      const next = event.key === 'ArrowDown' ? index + 1 : index < 0 ? links.length - 1 : index - 1;
      (links[next] || input).focus();
    }
  });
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
  if (!dialog.open) {
    dialog.opener = document.activeElement;
    dialog.showModal();
  }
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
  const actionsHost = document.querySelector('.home-heading-actions') || document.querySelector('.footer-controls') || document.querySelector('.site-header') || document.querySelector('body > header');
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

// Restore the search only on Back, never in a link or a persistent cross-tab history.
window.addEventListener('pageshow', event => {
  const previous = history.state?.asechkaSearch;
  if (!previous || !(event.persisted || performance.getEntriesByType('navigation')[0]?.type === 'back_forward')) return;
  const { asechkaSearch, ...state } = history.state;
  history.replaceState(state, '');
  try {
    const key = 'asechka-search-' + previous;
    const query = sessionStorage.getItem(key);
    sessionStorage.removeItem(key);
    if (query === null) return;
    document.querySelector('[data-global-search]')?.focus({ preventScroll: true });
    ensureSearchDialog().searchInput.value = query;
    openGlobalSearch();
  } catch { /* Storage is optional. */ }
});
