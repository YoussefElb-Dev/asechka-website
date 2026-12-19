import { requestedItem, revealSearchHit } from './search-index.js';
import { floatHearts } from './heart-motion.js';
import { HeartOutbox } from './heart-outbox.js';
import { sharedStreak, projectStreak, streakDay } from './heart-streak.js';

const $ = selector => document.querySelector(selector);
const $$ = selector => [...document.querySelectorAll(selector)];
const node = (tag, cls, text) => { const el = document.createElement(tag); if (cls) el.className = cls; if (text !== undefined) el.textContent = text; return el; };
const timeText = value => new Intl.DateTimeFormat(undefined, { month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit', timeZoneName: 'short' }).format(new Date(value));
const dateText = value => value ? new Intl.DateTimeFormat(undefined, { month: 'short', day: 'numeric', year: 'numeric' }).format(new Date(value.length === 10 ? `${value}T12:00:00` : value)) : '';
const shortDay = value => value ? new Intl.DateTimeFormat(undefined, { weekday: 'short' }).format(new Date(`${value}T12:00:00`)) : '';
const uuid = () => crypto.randomUUID();
const actorFromSide = s => s === 'me' ? 'youssef' : s === 'asechka' ? 'asnat' : '';
const personName = a => a === 'asnat' ? 'Asnat' : 'Youssef';

const VIBES = [
  { id: 'miss-you', label: 'Miss you', symbol: '🥺' },
  { id: 'goodnight', label: 'Goodnight', symbol: '🌙' },
  { id: 'thinking', label: 'Thinking', symbol: '💭' },
  { id: 'proud', label: 'Proud', symbol: '✨' },
  { id: 'kiss', label: 'Kiss', symbol: '💋' },
];
const VIBE_TTL_MS = 24 * 60 * 60 * 1000;

let shared = null, fingerprint = '', side = '', pendingVibe = { side: '', vibe: '' }, busy = false, filter = 'all', dateFilter = 'all', editing = null, returnFocus = null, chosenPhoto = null, photoBusy = false;
let lastNotified = { heartAt: null, messageId: null, promptAnswered: false, nudgeId: null };
let cameraDigestInfo = null;
const LAST_VISIT_KEY = 'asechka-last-visit';
let lastVisitMs = 0;
try {
  const rawVisit = Number(localStorage.getItem(LAST_VISIT_KEY) || 0);
  lastVisitMs = Number.isFinite(rawVisit) && rawVisit > 0 ? rawVisit : 0;
} catch {}
const DIGEST_KEY = 'asechka-digest-seen-';
let digestDismissed = '';
window.addEventListener('pagehide', () => {
  try { localStorage.setItem(LAST_VISIT_KEY, String(Date.now())); } catch {}
});
let notifyEnabled = false;
let liveSocket = null, liveConnected = false, lastSyncedAt = 0, outboxSending = false;
try { side = localStorage.getItem('asechka-heart-side') || ''; } catch {}
if (!['me', 'asechka'].includes(side)) side = '';
try { notifyEnabled = localStorage.getItem('asechka-web-notify') === '1'; } catch {}
try { shared = JSON.parse(localStorage.getItem('asechka-heart-ledger') || 'null'); } catch {}

const TOGETHER_OUTBOX_KEY = 'asechka-together-outbox';
function loadTogetherOutbox() {
  try {
    const raw = JSON.parse(localStorage.getItem(TOGETHER_OUTBOX_KEY) || '[]');
    return Array.isArray(raw) ? raw : [];
  } catch { return []; }
}
function saveTogetherOutbox(items) {
  try { localStorage.setItem(TOGETHER_OUTBOX_KEY, JSON.stringify(items)); } catch {}
}
let togetherOutbox = loadTogetherOutbox();
function enqueueTogetherAction(payload) {
  const entry = { ...payload, operationId: payload.operationId || uuid(), queuedAt: new Date().toISOString() };
  togetherOutbox.push(entry);
  saveTogetherOutbox(togetherOutbox);
  renderSyncPill();
  return entry;
}
function projectTogetherOutbox(base) {
  if (!base || !togetherOutbox.length) return base;
  const copy = structuredClone(base);
  for (const item of togetherOutbox) {
    if (item.action === 'sendMessage' && item.actor && item.text) {
      const to = item.actor === 'asnat' ? 'youssef' : 'asnat';
      const msg = {
        id: item.operationId,
        from: item.actor,
        to,
        text: item.text,
        preview: item.text.slice(0, 72),
        mode: item.mode || 'jar',
        pinned: Boolean(item.pinned),
        day: streakDay(),
        createdAt: item.queuedAt || new Date().toISOString(),
        closedAt: null,
        pending: true,
      };
      copy.messages = [...(copy.messages || []).filter(m => m.id !== msg.id), msg];
      if (msg.pinned && msg.mode === 'jar') {
        copy.pinnedNote = { id: msg.id, from: msg.from, to: msg.to, text: msg.text, day: msg.day, createdAt: msg.createdAt };
      }
    } else if (item.action === 'answerPrompt' && item.actor && item.text && copy.dailyPrompt) {
      const partner = item.actor === 'asnat' ? 'youssef' : 'asnat';
      copy.dailyPrompt.answers = copy.dailyPrompt.answers || {};
      copy.dailyPrompt.answers[item.actor] = { answered: true, answeredAt: item.queuedAt || new Date().toISOString(), text: item.text };
      if (copy.dailyPrompt.answers[partner]?.answered && copy.dailyPrompt.answers[partner]?.text) {
        copy.dailyPrompt.revealed = true;
      }
    } else if (item.action === 'setStatusNote' && item.from) {
      copy.statusNotes = copy.statusNotes || { me: null, asechka: null };
      const clean = String(item.text || '').trim().slice(0, 80);
      copy.statusNotes[item.from] = clean ? { text: clean, sentAt: item.queuedAt || new Date().toISOString() } : null;
    } else if (item.action === 'sendNudge' && item.from) {
      copy.nudges = copy.nudges || { me: null, asechka: null };
      copy.nudges[item.from] = {
        id: item.operationId,
        from: item.from,
        to: item.from === 'me' ? 'asechka' : 'me',
        text: String(item.text || '').trim().slice(0, 80) || 'Thinking of you right now 💫',
        sentAt: item.queuedAt || new Date().toISOString(),
      };
    }
  }
  return copy;
}
const OUTBOX_MAX_RETRIES = 6;
async function flushTogetherOutbox() {
  if (outboxSending || !navigator.onLine || !togetherOutbox.length) return;
  outboxSending = true;
  renderSyncPill();
  try {
    while (togetherOutbox.length && navigator.onLine) {
      const next = togetherOutbox[0];
      const { queuedAt, retries, ...body } = next;
      try {
        const saved = await api('/api/together', body);
        togetherOutbox.shift();
        saveTogetherOutbox(togetherOutbox);
        installState(saved);
      } catch (error) {
        const status = Number(error?.status || 0);
        if (status === 401) {
          notice(error.message || 'Unlock our little door to finish syncing.', error);
          break;
        }
        // Permanent 4xx rejection (expired prompt, invalid payload, conflict) should not
        // block newer Love Jar notes, nudges, or status updates queued behind it.
        const isPermanent = status >= 400 && status < 500 && status !== 408 && status !== 429;
        const nextRetries = (Number(retries) || 0) + 1;
        if (isPermanent || nextRetries >= OUTBOX_MAX_RETRIES) {
          togetherOutbox.shift();
          saveTogetherOutbox(togetherOutbox);
          notice(error?.message || 'One queued update could not be saved and was skipped.');
          continue;
        }
        next.retries = nextRetries;
        saveTogetherOutbox(togetherOutbox);
        break;
      }
    }
  } finally {
    outboxSending = false;
    renderSyncPill();
  }
}

let heartSending = false, heartTimer, lastHeartTapAt = 0;
const heartQueue = new HeartOutbox({
  load: () => { try { return JSON.parse(localStorage.getItem('asechka-heart-outbox') || '[]'); } catch { return []; } },
  save: items => localStorage.setItem('asechka-heart-outbox', JSON.stringify(items)),
});

function queueHeartFlush(delay = 360) {
  lastHeartTapAt = Date.now();
  if (heartTimer) clearTimeout(heartTimer);
  heartTimer = setTimeout(() => { heartTimer = null; flushHearts(); }, delay);
}

async function flushHearts() {
  if (heartSending || !navigator.onLine || !heartQueue.items.length) return;
  if (busy) { queueHeartFlush(); return; }
  heartSending = true;
  const status = $('[data-heart-status]');
  try {
    while (heartQueue.items.length) {
      const body = heartQueue.seal();
      const sentVibe = pendingVibe.vibe && body.from === pendingVibe.side ? pendingVibe.vibe : '';
      if (sentVibe) body.vibe = sentVibe;
      try {
        const saved = await api('/api/together', body);
        if (sentVibe && pendingVibe.side === body.from && pendingVibe.vibe === sentVibe) pendingVibe = { side: '', vibe: '' };
        installState(saved);
      } catch (error) {
        if (error.status !== 409) throw error;
        const recovered = await api('/api/together?heartOperation=' + encodeURIComponent(body.operationId) + (actorFromSide(side) ? '&actor=' + actorFromSide(side) : ''));
        const receipt = recovered.heartReceipt;
        if (!receipt || receipt.operationId !== body.operationId || receipt.from !== body.from || String(receipt.count) !== String(body.count) || receipt.day !== body.day) throw error;
        if (sentVibe && pendingVibe.side === body.from && pendingVibe.vibe === sentVibe) pendingVibe = { side: '', vibe: '' };
        installState(recovered);
      }
      heartQueue.acknowledge(body.operationId);
      renderHearts();
      renderSyncPill();
    }
    if (status) status.textContent = 'Every little heart is saved for both of us. ♡';
  } catch (error) {
    if (status) status.textContent = error.status === 401 ? 'Unlock our little door to send your saved hearts.' : 'Your hearts are saved on this device. We’ll try again when connected.';
    if (error.status === 401) notice(error.message, error);
  } finally {
    heartSending = false;
    renderSyncPill();
  }
}

let syncPillBtn, liveReconnectTimer;
function queuedCount(online = navigator.onLine) {
  if (!online) {
    const heartCount = heartQueue.items.reduce((sum, item) => sum + (Number(item.count) || 0), 0);
    return heartCount + togetherOutbox.length;
  }
  return togetherOutbox.length;
}
function renderSyncPill() {
  const host = $('.home-heading-actions') || $('.shared-notice');
  if (!host) return;
  if (!syncPillBtn) {
    syncPillBtn = node('button', 'sync-status-pill');
    syncPillBtn.type = 'button';
    syncPillBtn.dataset.syncPill = '1';
    syncPillBtn.addEventListener('click', () => {
      loadShared({ quiet: false });
      flushHearts();
      flushTogetherOutbox();
      if (!liveConnected) connectLiveSync();
    });
    host.prepend(syncPillBtn);
  }
  const online = navigator.onLine;
  const queued = queuedCount(online);
  let label;
  if (!online) {
    label = queued > 0 ? `Offline · ${queued} queued — Tap to retry` : 'Offline · Saved on device';
  } else if (queued > 0) {
    label = `Syncing ${queued} queued — Tap to retry`;
  } else if (liveConnected) {
    label = 'Live · Instant sync';
  } else if (lastSyncedAt > 0) {
    label = 'Synced just now';
  } else {
    label = 'Connecting…';
  }
  const stateKey = `${online ? 1 : 0}|${queued}|${label}`;
  if (syncPillBtn.dataset.lastState === stateKey) return;
  syncPillBtn.dataset.lastState = stateKey;
  syncPillBtn.classList.toggle('is-offline', !online);
  syncPillBtn.classList.toggle('is-queued', online && queued > 0);
  syncPillBtn.replaceChildren();
  const dot = node('span', 'sync-status-dot');
  dot.setAttribute('aria-hidden', 'true');
  syncPillBtn.append(dot, node('span', '', label));
  syncPillBtn.title = 'Tap to sync our hearts, notes, and answers right now';
}

function connectLiveSync() {
  if (typeof WebSocket === 'undefined' || !navigator.onLine) return;
  if (liveSocket && (liveSocket.readyState === WebSocket.OPEN || liveSocket.readyState === WebSocket.CONNECTING)) return;
  try {
    const proto = location.protocol === 'https:' ? 'wss:' : 'ws:';
    const ws = new WebSocket(`${proto}//${location.host}/api/together`);
    liveSocket = ws;
    ws.addEventListener('open', () => {
      liveConnected = true;
      renderSyncPill();
    });
    ws.addEventListener('message', event => {
      try {
        const msg = JSON.parse(event.data);
        if (msg?.type === 'sync') {
          if (heartTimer || heartSending || Date.now() - lastHeartTapAt < 800) return;
          loadShared({ quiet: true });
        }
      } catch {}
    });
    const onClose = () => {
      if (liveSocket === ws) liveSocket = null;
      liveConnected = false;
      renderSyncPill();
      clearTimeout(liveReconnectTimer);
      if (navigator.onLine && !document.hidden) {
        liveReconnectTimer = setTimeout(connectLiveSync, 4000);
      }
    };
    ws.addEventListener('close', onClose);
    ws.addEventListener('error', onClose);
  } catch {}
}

window.addEventListener('online', () => { renderSyncPill(); connectLiveSync(); loadShared({ quiet: true }); flushHearts(); flushTogetherOutbox(); });
window.addEventListener('offline', () => { renderSyncPill(); });
document.addEventListener('visibilitychange', () => { if (document.hidden) { clearTimeout(heartTimer); heartTimer = null; flushHearts(); flushTogetherOutbox(); } else { connectLiveSync(); loadShared({ quiet: true }); queueHeartFlush(40); flushTogetherOutbox(); } });

class RequestError extends Error { constructor(message, status) { super(message); this.status = status; } }
async function api(path, body, extraHeader = {}) {
  let response;
  try {
    response = await fetch(path, {
      method: body ? 'POST' : 'GET',
      credentials: 'same-origin',
      cache: 'no-store',
      signal: AbortSignal.timeout(body ? 55000 : 15000),
      headers: { Accept: 'application/json', ...(body ? { 'Content-Type': 'application/json', 'X-Asechka-Together': '1', ...extraHeader } : {}) },
      ...(body ? { body: JSON.stringify(body) } : {}),
    });
  } catch { throw new RequestError('Our connection is taking a little longer. Your edits are still here—try again.', 0); }
  let result; try { result = await response.json(); } catch { throw new RequestError('Our little memories are taking a break. Please try again shortly.', response.status); }
  if (!response.ok) throw new RequestError(result.error || 'Please try again shortly.', response.status);
  return result;
}

function notice(text, error) {
  const target = $('[data-shared-status]'); if (target) target.textContent = text;
  $$('[data-retry-shared]').forEach(button => button.hidden = !error || error.status === 401);
  $$('[data-shared-login]').forEach(link => link.hidden = error?.status !== 401);
}

function isWritable() { return shared?.writable === true; }

function maybeNotifyPartnerActivity(next) {
  if (!side) return;
  const partnerSide = side === 'me' ? 'asechka' : 'me';
  const partnerActor = side === 'me' ? 'asnat' : 'youssef';

  const incomingNudge = next.nudges?.[partnerSide];
  if (incomingNudge?.id && lastNotified.nudgeId && incomingNudge.id !== lastNotified.nudgeId) {
    const heartBtn = $('[data-send-heart]');
    if (heartBtn) { floatHearts(heartBtn); setTimeout(() => floatHearts(heartBtn), 120); }
    try { navigator.vibrate?.([35, 50, 65]); } catch {}
    const st = $('[data-heart-status]');
    if (st) st.textContent = `💫 ${personName(partnerActor)} nudged you: “${incomingNudge.text || 'Thinking of you right now 💫'}”`;
    if (notifyEnabled && typeof Notification !== 'undefined' && Notification.permission === 'granted') {
      new Notification(`💫 ${personName(partnerActor)} nudged you!`, { body: incomingNudge.text || 'Thinking of you right now 💫' });
    }
  }
  if (incomingNudge?.id) lastNotified.nudgeId = incomingNudge.id;

  if (!notifyEnabled || typeof Notification === 'undefined' || Notification.permission !== 'granted') return;
  const incomingHeartAt = next.hearts?.[partnerSide]?.sentAt || null;
  if (lastNotified.heartAt && incomingHeartAt && incomingHeartAt > lastNotified.heartAt) {
    const vibe = next.heartVibes?.[partnerSide];
    new Notification(`${personName(partnerActor)} sent you a heart ♡`, { body: vibe ? `${vibe.symbol} ${vibe.label}` : 'Thinking of you right now.' });
  }
  if (incomingHeartAt) lastNotified.heartAt = incomingHeartAt;

  const latestFromPartner = [...(next.messages || [])].reverse().find(m => m.from === partnerActor);
  if (lastNotified.messageId && latestFromPartner && latestFromPartner.id !== lastNotified.messageId) {
    new Notification(`New note from ${personName(partnerActor)} ♡`, { body: latestFromPartner.preview || 'Open Love Jar to read it.' });
  }
  if (latestFromPartner) lastNotified.messageId = latestFromPartner.id;

  const partnerAnswered = Boolean(next.dailyPrompt?.answers?.[partnerActor]?.answered);
  if (!lastNotified.promptAnswered && partnerAnswered && shared?.dailyPrompt?.day === next.dailyPrompt?.day) {
    new Notification(`${personName(partnerActor)} answered today’s question`, { body: next.dailyPrompt.revealed ? 'Both answers are revealed!' : 'Reply to unlock both answers.' });
  }
  lastNotified.promptAnswered = partnerAnswered;
}

function installState(data) {
  if (data.version !== 1 || !Array.isArray(data.bucketList) || !data.hearts) throw new RequestError('Our little plans couldn’t be read. Try again shortly.', 503);
  const prevAsOf = shared?.streakStatus?.asOf || '';
  const nextAsOf = data.streakStatus?.asOf || '';
  const prevUpdatedMs = Date.parse(shared?.updatedAt || '') || 0;
  const prevInFuture = prevUpdatedMs > Date.now() + 60_000;
  if (!prevInFuture && shared?.updatedAt && data.updatedAt && shared.updatedAt > data.updatedAt && (!nextAsOf || prevAsOf >= nextAsOf)) return;
  if (shared?.updatedAt === data.updatedAt && prevAsOf > nextAsOf) return;
  maybeNotifyPartnerActivity(data);
  shared = projectTogetherOutbox(data);
  lastSyncedAt = Date.now();
  try {
    localStorage.setItem('asechka-heart-ledger', JSON.stringify({
      version: 1, bucketList: [], hearts: data.hearts, heartDays: data.heartDays, heartVibes: data.heartVibes,
      statusNotes: data.statusNotes, nudges: data.nudges,
      heartSummary: data.heartSummary, monthlyRecap: data.monthlyRecap, pinnedNote: data.pinnedNote, dailyPrompt: data.dailyPrompt,
      dateIdeas: data.dateIdeas, dateSpin: data.dateSpin, voiceNotes: data.voiceNotes,
      heartReceipts: data.heartReceipts, heartStreak: data.heartStreak, streakStatus: data.streakStatus, updatedAt: data.updatedAt,
    }));
  } catch {}
  $$('[data-add-plan], [data-add-date-idea], [data-date-spin-btn]').forEach(button => button.disabled = !isWritable());
  renderSyncPill(); renderHearts(); renderSummary(); renderPinnedNote(); renderDailyPrompt(); renderDigestBanner(); renderMonthlyRecap(); renderDateIdeas();
  if (requestedItem('note') || requestedItem('voice')) openLoveJar();
  else if (jarDialog?.open) fillJarDialog();
  if (requestedItem('question')) openPromptHistory();
  else if (promptHistoryDialog?.open) fillPromptHistoryDialog();
  const next = JSON.stringify(data.bucketList);
  if (next !== fingerprint) { fingerprint = next; renderList(); }
}

async function loadShared({ quiet = false } = {}) {
  if (busy || heartSending) return;
  const viewer = actorFromSide(side);
  try {
    installState(await api('/api/together' + (viewer ? '?actor=' + viewer : '')));
    notice(isWritable() ? 'Our little plans and hearts, saved for both of us.' : 'Shared saving is being connected. Our memories are safe.');
  } catch (error) {
    if (!quiet || error.status === 401) notice(error.message, error);
    if (error.status === 401) { if (shared) shared.writable = false; renderHearts(); $$('[data-add-plan]').forEach(button => button.disabled = true); }
  } finally { const list = $('#bucket-list'); if (list) list.setAttribute('aria-busy', 'false'); }
}

function renderSummary() {
  const list = shared?.bucketList || [], done = list.filter(item => item.completed).length, remaining = list.length - done;
  $$('[data-bucket-count]').forEach(target => target.textContent = `${remaining} ${remaining === 1 ? 'little wish' : 'little wishes'} · ${done} ${done === 1 ? 'memory' : 'memories'} made`);
  const summary = $('[data-bucket-summary]'); if (summary) summary.textContent = list.length ? `${remaining} still dreaming · ${done} we’ve made into memories.` : 'Our first little wish is waiting to be written.';
  const preview = $('[data-preview-wishes]'); if (preview) { preview.replaceChildren(); list.filter(item => !item.completed).slice(0, 3).forEach(item => preview.append(node('li', '', item.title))); }
}

function currentStreak() {
  const data = projectStreak(shared, heartQueue.items);
  return { data, result: sharedStreak(data, navigator.onLine && shared?.streakStatus?.today && Math.abs(Date.now() - Date.parse(shared.streakStatus.asOf)) < 90000 ? shared.streakStatus.today : streakDay()) };
}

let streakButton, streakDialog;
function renderStreak(streakSnap = currentStreak()) {
  const invitation = $('[data-heart-invitation]'); if (!invitation) return;
  if (!streakButton) {
    streakButton = node('button', 'shared-streak'); streakButton.type = 'button'; streakButton.addEventListener('click', openHeartHistory); invitation.after(streakButton);
  }
  const { result: r } = streakSnap;
  const nextText = shared ? `✦ ${r.days} days together · ${r.lives} ${r.lives === 1 ? 'life' : 'lives'} ♡` : 'Our shared streak · connect to sync';
  if (streakButton.textContent !== nextText) streakButton.textContent = nextText;
  streakButton.setAttribute('aria-label', shared ? `Our shared streak: ${r.days} days, ${r.lives} ${r.lives === 1 ? 'life' : 'lives'}. Open heart history` : 'Our shared heart history');
  streakButton.disabled = !shared;
  if (streakDialog?.open) fillHeartHistory();
}

function renderMilestones() {
  const host = $('[data-heart-milestones]'); if (!host) return;
  const summary = shared?.heartSummary;
  const queuedTotal = heartQueue.items.reduce((sum, item) => sum + (Number(item.count) || 0), 0);
  const total = (summary?.total || 0) + queuedTotal;
  if (!total) { host.hidden = true; return; }
  const m = summary?.milestones || {};
  host.hidden = false;
  host.classList.toggle('is-celebrating', Boolean(m.celebratingHeart || m.celebratingStreak));
  const parts = [`${total.toLocaleString()} total hearts ♡`];
  if (m.celebratingHeart) parts.push(`✦ ${m.reachedHeart.toLocaleString()} milestone reached!`);
  else if (m.nextHeart) parts.push(`${Math.max(0, m.nextHeart - total).toLocaleString()} to ${m.nextHeart.toLocaleString()}`);
  if (m.celebratingStreak) parts.push(`✦ ${m.reachedStreak}-day streak!`);
  else if (m.nextStreak && m.streakToNext <= 15) parts.push(`${m.streakToNext}d to ${m.nextStreak}-day streak`);
  host.textContent = parts.join(' · ');
}

function activeVibeFor(targetSide) {
  if (!targetSide) return null;
  if (pendingVibe.side === targetSide && pendingVibe.vibe) {
    const meta = VIBES.find(v => v.id === pendingVibe.vibe);
    if (meta) return { vibe: meta.id, label: meta.label, symbol: meta.symbol, pending: true };
  }
  const raw = shared?.heartVibes?.[targetSide];
  if (!raw || !raw.vibe) return null;
  const ms = Date.parse(raw.sentAt || '');
  if (Number.isFinite(ms) && Date.now() - ms > VIBE_TTL_MS) return null;
  const meta = VIBES.find(v => v.id === raw.vibe);
  return {
    vibe: raw.vibe,
    label: raw.label || meta?.label || raw.vibe,
    symbol: raw.symbol || meta?.symbol || '♡',
    sentAt: raw.sentAt,
  };
}

function ensureVibeButtons(host) {
  if (host.dataset.built === '1') return;
  host.replaceChildren();
  for (const v of VIBES) {
    const btn = node('button', 'heart-vibe-chip', `${v.symbol} ${v.label}`);
    btn.type = 'button';
    btn.dataset.vibeId = v.id;
    btn.setAttribute('aria-pressed', 'false');
    btn.addEventListener('click', () => {
      if (!side || !isWritable()) return;
      pendingVibe = { side, vibe: v.id };
      const heartBtn = $('[data-send-heart]');
      if (heartBtn) floatHearts(heartBtn);
      try {
        heartQueue.tap(side);
        renderHearts();
        const status = $('[data-heart-status]');
        if (status) status.textContent = `Sending ${v.symbol} ${v.label} with your heart…`;
        queueHeartFlush(60);
      } catch {}
    });
    host.append(btn);
  }
  const burstBtn = node('button', 'heart-vibe-chip heart-burst-chip', '+10 ♡');
  burstBtn.type = 'button';
  burstBtn.dataset.heartBurst = '10';
  burstBtn.setAttribute('aria-label', 'Send a burst of 10 hearts');
  burstBtn.addEventListener('click', () => {
    if (!side || !isWritable()) return;
    const heartBtn = $('[data-send-heart]');
    if (heartBtn) { floatHearts(heartBtn); setTimeout(() => floatHearts(heartBtn), 110); }
    try {
      heartQueue.tap(side, undefined, 10);
      renderHearts();
      renderSyncPill();
      const status = $('[data-heart-status]');
      if (status) status.textContent = 'Sent a burst of 10 little hearts! ♡';
      queueHeartFlush(60);
    } catch {}
  });
  host.append(burstBtn);

  const nudgeBtn = node('button', 'heart-vibe-chip heart-nudge-chip', '💫 Nudge');
  nudgeBtn.type = 'button';
  nudgeBtn.dataset.heartNudge = '1';
  nudgeBtn.setAttribute('aria-label', 'Send a thinking-of-you nudge');
  nudgeBtn.addEventListener('click', () => triggerPartnerNudge());
  host.append(nudgeBtn);

  const statusBtn = node('button', 'heart-vibe-chip heart-status-chip', '💬 Status');
  statusBtn.type = 'button';
  statusBtn.dataset.heartStatusNote = '1';
  statusBtn.setAttribute('aria-label', 'Set your custom status note');
  statusBtn.addEventListener('click', () => openStatusNoteDialog());
  host.append(statusBtn);

  host.dataset.built = '1';
}

async function triggerPartnerNudge(customText = '') {
  if (!side || !isWritable()) return;
  const partnerActor = side === 'me' ? 'asnat' : 'youssef';
  const heartBtn = $('[data-send-heart]');
  if (heartBtn) { floatHearts(heartBtn); setTimeout(() => floatHearts(heartBtn), 100); }
  const status = $('[data-heart-status]');
  const payload = { action: 'sendNudge', from: side, text: customText || `Thinking of you right now 💫`, operationId: uuid() };
  if (!navigator.onLine) {
    enqueueTogetherAction(payload);
    shared = projectTogetherOutbox(shared);
    renderHearts();
    if (status) status.textContent = `Nudge queued for ${personName(partnerActor)} — will send when online 💫`;
    return;
  }
  if (status) status.textContent = `Sending a nudge to ${personName(partnerActor)}… 💫`;
  try {
    const saved = await api('/api/together', payload);
    installState(saved);
    if (status) status.textContent = `Nudged ${personName(partnerActor)}! 💫`;
  } catch {
    enqueueTogetherAction(payload);
    shared = projectTogetherOutbox(shared);
    renderHearts();
    if (status) status.textContent = `Nudge saved on device — will send automatically 💫`;
  }
}

let statusNoteDialog;
function openStatusNoteDialog() {
  if (!side || !isWritable()) return;
  if (!statusNoteDialog) {
    statusNoteDialog = node('dialog', 'jar-dialog');
    statusNoteDialog.setAttribute('aria-label', 'Your custom status note');
    document.body.append(statusNoteDialog);
  }
  statusNoteDialog.replaceChildren();
  const head = node('div', 'hub-card-top');
  head.append(node('h2', 'hub-card-heading', 'Your mini status line 💬'));
  const close = node('button', 'quiet-link', 'Close'); close.type = 'button'; close.onclick = () => statusNoteDialog.close();
  head.append(close);
  statusNoteDialog.append(head);

  const currentText = shared?.statusNotes?.[side]?.text || '';
  const form = node('form', 'jar-form');
  const input = node('textarea', '');
  input.rows = 2;
  input.maxLength = 80;
  input.placeholder = 'e.g. In class til 4 📚, Studying with coffee ☕, Missing you ♡';
  input.value = currentText;
  const quickRow = node('div', 'heart-vibes');
  for (const preset of ['In class til 4 📚', 'Studying right now ☕', 'Heading home soon 🚗', 'Free to call whenever 📞', 'About to sleep 🌙']) {
    const chip = node('button', 'heart-vibe-chip', preset);
    chip.type = 'button';
    chip.onclick = () => { input.value = preset; input.focus(); };
    quickRow.append(chip);
  }
  const row = node('div', 'prompt-form-row');
  const clearBtn = node('button', 'quiet-link', 'Clear status');
  clearBtn.type = 'button';
  clearBtn.onclick = async () => {
    input.value = '';
    await saveStatusNote('');
    statusNoteDialog.close();
  };
  const saveBtn = node('button', 'hub-action-btn', 'Save status ♡');
  saveBtn.type = 'submit';
  row.append(clearBtn, saveBtn);
  form.append(quickRow, input, row);
  form.onsubmit = async e => {
    e.preventDefault();
    saveBtn.disabled = true;
    await saveStatusNote(input.value.trim());
    saveBtn.disabled = false;
    statusNoteDialog.close();
  };
  statusNoteDialog.append(form);
  if (!statusNoteDialog.open) statusNoteDialog.showModal();
  input.focus();
}

async function saveStatusNote(text) {
  if (!side) return;
  const payload = { action: 'setStatusNote', from: side, text: String(text || '').trim().slice(0, 80), operationId: uuid() };
  const status = $('[data-heart-status]');
  if (!navigator.onLine) {
    enqueueTogetherAction(payload);
    shared = projectTogetherOutbox(shared);
    renderHearts();
    if (status) status.textContent = 'Status note saved offline — will sync automatically ♡';
    return;
  }
  try {
    const saved = await api('/api/together', payload);
    installState(saved);
    if (status) status.textContent = payload.text ? `Status updated: “${payload.text}” ♡` : 'Cleared your status line.';
  } catch {
    enqueueTogetherAction(payload);
    shared = projectTogetherOutbox(shared);
    renderHearts();
    if (status) status.textContent = 'Status note queued — will sync automatically ♡';
  }
}

function renderVibes() {
  const host = $('[data-heart-vibes]'); if (!host) return;
  ensureVibeButtons(host);
  const active = activeVibeFor(side)?.vibe || '';
  const disabled = !side || !isWritable();
  for (const btn of host.querySelectorAll('[data-vibe-id]')) {
    const v = VIBES.find(item => item.id === btn.dataset.vibeId);
    const selected = Boolean(active && btn.dataset.vibeId === active);
    btn.setAttribute('aria-pressed', String(selected));
    btn.disabled = disabled;
    if (v) btn.setAttribute('aria-label', selected ? `${v.label} (selected mood)` : `Send ${v.label} mood with a heart`);
  }
  for (const burst of host.querySelectorAll('[data-heart-burst], [data-heart-nudge], [data-heart-status-note]')) {
    burst.disabled = disabled;
  }
}

const easternHourFmt = new Intl.DateTimeFormat('en-US', { timeZone: 'America/New_York', hour: 'numeric', hour12: false });
function easternHour(date = new Date()) {
  const parts = easternHourFmt.formatToParts(date);
  const h = Number(parts.find(p => p.type === 'hour')?.value ?? 0);
  return h === 24 ? 0 : h;
}

window.addEventListener('asechka:nudge', () => {
  if (side && isWritable()) triggerPartnerNudge('Thinking of you right now 💫');
});

let streakShieldBar, statusNotesBar, lastStatusNotesSig = '';
function renderStreakShield(streakSnap = currentStreak()) {
  const card = $('.thinking-card'); if (!card || !shared) return;
  if (!streakShieldBar) {
    streakShieldBar = node('div', 'streak-shield-banner');
    streakShieldBar.hidden = true;
    card.append(streakShieldBar);
  }
  const { data, result: r } = streakSnap;
  const today = streakDay();
  const dayCounts = data.heartDays?.[today] || { me: 0, asechka: 0 };
  const meCount = Number(dayCounts.me || 0);
  const asnatCount = Number(dayCounts.asechka || 0);
  const bothSent = meCount > 0 && asnatCount > 0;
  if (bothSent || easternHour() < 20) {
    streakShieldBar.hidden = true;
    return;
  }
  streakShieldBar.hidden = false;
  streakShieldBar.replaceChildren();
  const myCount = side === 'asechka' ? asnatCount : meCount;
  const partnerCount = side === 'asechka' ? meCount : asnatCount;
  const partnerLabel = side === 'asechka' ? 'Youssef' : side === 'me' ? 'Asnat' : 'your partner';
  let copy;
  if (meCount === 0 && asnatCount === 0) {
    copy = `🛡️ Past 8 PM ET · Send 1 heart so our ${r.days}-day streak stays glowing — or tap to ping ${partnerLabel}!`;
  } else if (side && myCount === 0) {
    copy = `🛡️ Send 1 heart so ${partnerLabel} isn’t solo today — ${partnerLabel} already sent ${partnerCount} ♡!`;
  } else if (side && partnerCount === 0) {
    copy = `🛡️ You sent ${myCount} ♡ today — tap to ping ${partnerLabel} so you aren’t solo tonight!`;
  } else {
    copy = `🛡️ Past 8 PM ET · Send 1 heart so neither of us is solo today!`;
  }
  streakShieldBar.append(node('span', '', copy));
  if (side && isWritable()) {
    const actions = node('div', 'streak-shield-actions');
    if (myCount === 0) {
      const sendBtn = node('button', 'streak-shield-btn', 'Send heart ♡');
      sendBtn.type = 'button';
      sendBtn.onclick = () => $('[data-send-heart]')?.click();
      actions.append(sendBtn);
    }
    if (partnerCount === 0) {
      const pingBtn = node('button', 'streak-shield-btn', `💫 Nudge ${partnerLabel}`);
      pingBtn.type = 'button';
      pingBtn.onclick = () => triggerPartnerNudge(`Don’t forget your daily heart for our ${r.days}-day streak! 🛡️♡`);
      actions.append(pingBtn);
    }
    streakShieldBar.append(actions);
  }
}

function activeStatusNoteFor(targetSide) {
  const raw = shared?.statusNotes?.[targetSide];
  if (!raw || !raw.text) return null;
  const ms = Date.parse(raw.sentAt || '');
  if (Number.isFinite(ms) && Date.now() - ms > VIBE_TTL_MS) return null;
  return raw;
}

function renderStatusNotes() {
  const card = $('.thinking-card'); if (!card) return;
  if (!statusNotesBar) {
    statusNotesBar = node('div', 'heart-status-note-bar');
    statusNotesBar.hidden = true;
    const vibesEl = $('[data-heart-vibes]');
    if (vibesEl) (vibesEl.closest('details') || vibesEl).before(statusNotesBar); else card.append(statusNotesBar);
  }
  const asnatNote = activeStatusNoteFor('asechka');
  const youssefNote = activeStatusNoteFor('me');
  if (!asnatNote && !youssefNote) {
    statusNotesBar.hidden = true;
    lastStatusNotesSig = '';
    return;
  }
  const sig = `${asnatNote?.text || ''}|${youssefNote?.text || ''}`;
  statusNotesBar.hidden = false;
  if (sig === lastStatusNotesSig) return;
  lastStatusNotesSig = sig;
  statusNotesBar.replaceChildren();
  if (asnatNote) {
    const pill = node('span', 'heart-status-pill');
    pill.append(node('strong', '', 'Asnat:'), document.createTextNode(` “${asnatNote.text}”`));
    statusNotesBar.append(pill);
  }
  if (youssefNote) {
    const pill = node('span', 'heart-status-pill');
    pill.append(node('strong', '', 'Youssef:'), document.createTextNode(` “${youssefNote.text}”`));
    statusNotesBar.append(pill);
  }
}

function fillHeartHistory() {
  const { data, result: r } = currentStreak();
  const body = streakDialog.querySelector('.shared-heart-history-body'); body.replaceChildren();
  const totalHearts = shared?.heartSummary?.total;
  body.append(
    node('p', 'shared-heart-total', `${r.days} days together · ${r.lives} ${r.lives === 1 ? 'life' : 'lives'} saved${totalHearts ? ` · ${totalHearts.toLocaleString()} hearts ♡` : ''}`),
    node('p', '', 'One heart from either of us keeps our day. A missed day automatically uses one shared life. Without a life, we start again with our next heart.'),
    node('p', '', `Unused lives stack. Our next life arrives ${dateText(r.nextLifeOn)}; we get one more on the 12th each month. Days end at midnight Eastern time.`)
  );
  const weekly = shared?.heartSummary?.weekly;
  if (weekly?.days?.length) {
    const recap = node('div', 'weekly-recap');
    recap.append(node('strong', '', `Last 7 days · ${weekly.total.toLocaleString()} hearts (${weekly.bothDays}/7 days from both)`));
    const bars = node('div', 'weekly-recap-bars');
    const max = Math.max(1, ...weekly.days.map(d => d.total));
    for (const d of weekly.days) {
      const col = node('div', 'weekly-bar-col');
      const bar = node('div', 'weekly-bar');
      bar.style.height = `${Math.max(8, Math.round((d.total / max) * 44))}px`;
      bar.title = `${dateText(d.day)}: Youssef ${d.me} · Asnat ${d.asechka}`;
      col.append(bar, node('span', '', shortDay(d.day)));
      bars.append(col);
    }
    recap.append(bars);
    if (weekly.bestDay) recap.append(node('p', 'pinned-note-meta', `Biggest day: ${dateText(weekly.bestDay.day)} (${weekly.bestDay.total.toLocaleString()} ♡)`));
    body.append(recap);
  }
  const days = new Set([...Object.keys(data.heartDays), ...r.protectedDays]);
  if (!days.size) body.append(node('p', '', 'Our daily heart history starts with our first heart.'));
  for (const day of [...days].sort().reverse()) {
    const row = node('div', 'shared-heart-history-day'); row.append(node('strong', '', dateText(day)));
    row.append(node('span', '', r.protectedDays.includes(day) ? '♡ Protected with a life' : `Youssef ${data.heartDays[day]?.me || 0} ♡ · Asnat ${data.heartDays[day]?.asechka || 0} ♡`));
    body.append(row);
  }
}

function openHeartHistory() {
  if (!streakDialog) {
    streakDialog = node('dialog', 'shared-heart-history'); streakDialog.setAttribute('aria-labelledby', 'heart-history-title');
    const heading = node('h2', '', 'Our little heart history'); heading.id = 'heart-history-title';
    const close = node('button', 'shared-heart-history-close', 'Done'); close.type = 'button'; close.addEventListener('click', () => streakDialog.close());
    streakDialog.append(heading, node('div', 'shared-heart-history-body'), close); document.body.append(streakDialog);
    streakDialog.addEventListener('close', () => streakButton.focus({ preventScroll: true }));
  }
  fillHeartHistory(); streakDialog.showModal();
}

function renderHomeGreeting() {
  const h1 = $('.home-heading h1');
  if (!h1) return;
  if (!side) { h1.textContent = 'Our little us.'; return; }
  const name = side === 'asechka' ? 'Asnat' : 'Youssef';
  const hr = new Date().getHours();
  const prefix = (hr >= 5 && hr < 12) ? 'Good morning' : (hr >= 12 && hr < 17) ? 'Good afternoon' : (hr >= 17 && hr < 23) ? 'Good evening' : 'Late night thoughts';
  h1.textContent = `${prefix}, ${name} ♡`;
}

function renderHearts() {
  const streakSnap = currentStreak();
  renderHomeGreeting();
  renderStreak(streakSnap);
  renderVibes();
  renderStatusNotes();
  renderStreakShield(streakSnap);
  renderMilestones();
  const select = $('[data-heart-side]'); if (select && select.value !== side) select.value = side;
  if (select) select.disabled = busy;
  const button = $('[data-send-heart]'); if (button) { button.disabled = !side || !isWritable(); button.setAttribute('aria-label', side === 'asechka' ? 'Send him a thinking-of-you heart' : 'Send Asechka a thinking-of-you heart'); }
  const invitation = $('[data-heart-invitation]'); if (invitation) invitation.textContent = !side ? 'Choose your side, then leave a little heart.' : side === 'asechka' ? 'A little heart, from you to him.' : 'A little heart, from you to Asechka.';
  const message = $('[data-heart-message]'), own = $('[data-own-heart]'); if (!message) return;
  message.replaceChildren();
  if (!side) { message.append(node('span', '', 'Your little hearts will wait here for each other.')); if (own) own.textContent = ''; return; }
  const partnerSide = side === 'me' ? 'asechka' : 'me';
  const incoming = shared?.hearts[partnerSide];
  const partnerVibe = activeVibeFor(partnerSide);
  const ownVibe = activeVibeFor(side);
  if (incoming) {
    message.append(node('span', '', side === 'me' ? 'Asnat was thinking of you. ♡ ' : 'Youssef was thinking of you. ♡ '));
    const time = node('time', '', timeText(incoming.sentAt)); time.dateTime = incoming.sentAt; message.append(time);
    if (partnerVibe) message.append(node('span', 'heart-vibe-badge', `${partnerVibe.symbol} ${partnerVibe.label}`));
  } else {
    message.append(node('span', '', side === 'me' ? 'A little place for a heart from Asnat.' : 'A little place for a heart from Youssef.'));
  }
  if (ownVibe) message.append(node('span', 'heart-vibe-badge is-own', `You: ${ownVibe.symbol} ${ownVibe.label}`));
  const pending = heartQueue.items.filter(item => item.from === side).reduce((sum, item) => sum + item.count, 0);
  const sent = shared?.hearts[side];
  if (own) own.textContent = sent || pending ? `Your last little heart: ${sent ? timeText(sent.sentAt) : 'just now'}${pending ? ' (' + pending + ' saved on this device)' : ''}` : '';
}

const heartSide = $('[data-heart-side]');
heartSide?.addEventListener('change', () => {
  side = heartSide.value;
  try { localStorage.setItem('asechka-heart-side', side); } catch {}
  const st = $('[data-heart-status]'); if (st) st.textContent = '';
  renderHearts(); renderDailyPrompt(); renderDigestBanner(); renderDateIdeas(); loadShared({ quiet: true });
});

$('[data-send-heart]')?.addEventListener('click', event => {
  if (!side || !isWritable()) return;
  floatHearts(event.currentTarget);
  const status = $('[data-heart-status]');
  try { heartQueue.tap(side); renderHearts(); status.textContent = 'Your little hearts are saved on this device. ♡'; queueHeartFlush(); }
  catch { status.textContent = 'This browser couldn’t save that heart. Please free some storage and try again.'; }
});

// --- Pinned Love Jar Note & Modal ---
let jarDialog;
function renderPinnedNote() {
  const host = $('[data-pinned-note]'); if (!host) return;
  host.replaceChildren();
  const pinned = shared?.pinnedNote;
  const unreadCount = (shared?.messages || []).filter(m => !m.closedAt && m.to === actorFromSide(side)).length;
  if (pinned) {
    host.append(
      node('p', 'pinned-note-quote', pinned.text),
      node('p', 'pinned-note-meta', `From ${personName(pinned.from)} · ${dateText(pinned.day)}${unreadCount ? ` · ${unreadCount} unread` : ''}`)
    );
  } else if (unreadCount > 0) {
    host.append(node('p', 'pinned-note-quote', `You have ${unreadCount} unread ${unreadCount === 1 ? 'note' : 'notes'} waiting in the Love Jar ♡`));
  } else {
    host.append(node('p', 'soft-loading', 'No pinned note yet. Open the Love Jar to leave a note that stays right here.'));
  }
}

function openLoveJar() {
  if (!jarDialog) {
    jarDialog = node('dialog', 'jar-dialog');
    jarDialog.setAttribute('aria-label', 'Our Love Jar');
    document.body.append(jarDialog);
  }
  fillJarDialog();
  if (!jarDialog.open) jarDialog.showModal();
}

function fillJarDialog() {
  if (!jarDialog) return;
  jarDialog.replaceChildren();
  const head = node('div', 'hub-card-top');
  head.append(node('h2', 'hub-card-heading', 'Our Love Jar ♡'));
  const close = node('button', 'quiet-link', 'Close'); close.type = 'button'; close.onclick = () => jarDialog.close(); head.append(close);
  jarDialog.append(head);

  const actor = actorFromSide(side);
  const statusLine = node('p', 'prompt-feedback', actor ? `Writing as ${personName(actor)}.` : 'Choose your side on the heart bar first.');
  const form = node('form', 'jar-form');
  const textarea = node('textarea', ''); textarea.maxLength = 1000; textarea.placeholder = 'Write a note to keep in our Love Jar…'; textarea.required = true;
  const quickRow = node('div', 'heart-vibe-bar');
  for (const preset of ['Thinking of you right now ♡', 'So proud of you always ✨', 'Miss you so much 🥺', 'Goodnight my love 🌙']) {
    const chip = node('button', 'heart-vibe-chip', preset);
    chip.type = 'button';
    chip.onclick = () => { textarea.value = preset; textarea.focus(); };
    quickRow.append(chip);
  }
  const modes = node('div', 'jar-mode-row');
  const jarRadio = Object.assign(document.createElement('input'), { type: 'radio', name: 'jar-mode', value: 'jar', checked: true });
  const onceRadio = Object.assign(document.createElement('input'), { type: 'radio', name: 'jar-mode', value: 'once' });
  const l1 = node('label', ''); l1.append(jarRadio, document.createTextNode(' Keep & pin on Home'));
  const l2 = node('label', ''); l2.append(onceRadio, document.createTextNode(' Read once (secret)'));
  modes.append(l1, l2);
  const submit = node('button', 'hub-action-btn', 'Drop into Love Jar ♡'); submit.type = 'submit'; submit.disabled = !actor || !isWritable();
  form.append(quickRow, textarea, modes, submit, statusLine);
  form.onsubmit = async event => {
    event.preventDefault();
    if (!actor || !textarea.value.trim()) return;
    submit.disabled = true; statusLine.textContent = 'Saving your note…';
    const mode = jarRadio.checked ? 'jar' : 'once';
    const payload = { action: 'sendMessage', actor, text: textarea.value.trim(), mode, pinned: mode === 'jar', operationId: uuid() };
    if (!navigator.onLine) {
      enqueueTogetherAction(payload);
      textarea.value = '';
      shared = projectTogetherOutbox(shared);
      renderPinnedNote();
      fillJarDialog();
      statusLine.textContent = 'Saved offline — will drop into our Love Jar automatically when connected ♡';
      submit.disabled = false;
      return;
    }
    try {
      const saved = await api('/api/together', payload);
      textarea.value = '';
      installState(saved);
      statusLine.textContent = mode === 'jar' ? 'Pinned to our Love Jar ♡' : 'Sealed for them to read once ♡';
    } catch (error) {
      if (error.status === 0 || !navigator.onLine) {
        enqueueTogetherAction(payload);
        textarea.value = '';
        shared = projectTogetherOutbox(shared);
        renderPinnedNote();
        fillJarDialog();
        statusLine.textContent = 'Connection slow — queued on device & will auto-send ♡';
      } else {
        statusLine.textContent = error.message;
      }
    }
    finally { submit.disabled = !actor || !isWritable(); }
  };
  jarDialog.append(form);

  const list = node('div', 'jar-list');
  const items = [...(shared?.messages || [])].reverse();
  if (!items.length) list.append(node('p', 'soft-loading', 'Your Love Jar notes will stay here.'));
  for (const m of items) {
    const card = node('div', 'jar-item');
    const h = node('div', 'jar-item-head');
    h.append(node('span', '', `${personName(m.from)} → ${personName(m.to)} · ${dateText(m.day)}`), node('span', '', m.pinned ? '📌 Pinned' : m.mode === 'jar' ? 'Love Jar' : m.closedAt ? 'Opened once' : 'Sealed'));
    card.append(h);
    if (m.mode === 'jar') revealSearchHit(card, 'note', m.id);
    const canReadFull = typeof m.text === 'string' && (m.mode === 'jar' || m.to === actor || m.from === actor);
    card.append(node('p', '', canReadFull ? m.text : (m.preview || 'A little note, kept in memory.')));
    const acts = node('div', 'jar-item-actions');
    if (m.mode === 'jar' && typeof m.text === 'string' && actor && isWritable()) {
      const pinBtn = node('button', 'quiet-link', m.pinned ? 'Unpin' : 'Pin to Home'); pinBtn.type = 'button';
      pinBtn.onclick = async () => {
        try { installState(await api('/api/together', { action: 'pinMessage', actor, id: m.id, pinned: !m.pinned, operationId: uuid() })); }
        catch (e) { statusLine.textContent = e.message; }
      };
      acts.append(pinBtn);
    }
    if (!m.closedAt && m.to === actor && isWritable()) {
      const ackBtn = node('button', 'quiet-link', m.mode === 'jar' ? 'Mark read ♡' : 'Close & seal preview'); ackBtn.type = 'button';
      ackBtn.onclick = async () => {
        try { installState(await api('/api/together', { action: 'closeMessage', actor, id: m.id, operationId: uuid() })); }
        catch (e) { statusLine.textContent = e.message; }
      };
      acts.append(ackBtn);
    }
    if (acts.childElementCount) card.append(acts);
    list.append(card);
  }
  jarDialog.append(list);

  // --- Short Encrypted Voice Notes (15-60s) ---
  const voiceBox = node('div', 'voice-recorder-box');
  voiceBox.append(node('strong', '', '🎙️ Voice Notes (up to 60s)'));
  const voiceCaption = node('input', '');
  voiceCaption.type = 'text';
  voiceCaption.maxLength = 120;
  voiceCaption.placeholder = 'Optional little title (e.g. Goodnight message)…';
  const voiceStatus = node('span', 'prompt-feedback', '');
  const voiceTimer = node('span', 'voice-timer', '0:00 / 1:00');
  const recBtn = node('button', 'hub-action-btn', '● Record voice note');
  recBtn.type = 'button';
  recBtn.disabled = !actor || !isWritable() || typeof MediaRecorder === 'undefined';
  if (typeof MediaRecorder === 'undefined') voiceStatus.textContent = 'Voice recording is not supported in this browser.';
  let activeRec = null, recStream = null, recTimerId = null, recStartMs = 0, recChunks = [];
  const stopTracks = () => { try { recStream?.getTracks()?.forEach(t => t.stop()); } catch {} recStream = null; clearInterval(recTimerId); recTimerId = null; };
  recBtn.onclick = async () => {
    if (activeRec && activeRec.state === 'recording') {
      activeRec.stop();
      return;
    }
    try {
      recStream = await navigator.mediaDevices.getUserMedia({ audio: true });
      const mimeCandidates = ['audio/webm;codecs=opus', 'audio/webm', 'audio/mp4', 'audio/ogg;codecs=opus'];
      const chosenMime = mimeCandidates.find(m => MediaRecorder.isTypeSupported?.(m)) || '';
      activeRec = new MediaRecorder(recStream, { ...(chosenMime ? { mimeType: chosenMime } : {}), audioBitsPerSecond: 32000 });
      recChunks = [];
      recStartMs = Date.now();
      recBtn.textContent = '■ Stop & send';
      voiceStatus.textContent = 'Recording…';
      recTimerId = setInterval(() => {
        const sec = Math.min(60, Math.floor((Date.now() - recStartMs) / 1000));
        voiceTimer.textContent = `${Math.floor(sec / 60)}:${String(sec % 60).padStart(2, '0')} / 1:00`;
        if (sec >= 60 && activeRec?.state === 'recording') activeRec.stop();
      }, 250);
      activeRec.ondataavailable = e => { if (e.data && e.data.size > 0) recChunks.push(e.data); };
      activeRec.onstop = async () => {
        const durationSec = Math.max(1, Math.min(60, Math.round((Date.now() - recStartMs) / 1000)));
        const rawType = (activeRec?.mimeType || chosenMime || 'audio/webm').split(';')[0];
        stopTracks();
        activeRec = null;
        recBtn.textContent = '● Record voice note';
        const blob = new Blob(recChunks, { type: rawType });
        if (blob.size < 64) { voiceStatus.textContent = 'Recording was too short — try again.'; return; }
        if (blob.size > 300000) { voiceStatus.textContent = 'Voice note was slightly over 300 KB — try a shorter clip.'; return; }
        voiceStatus.textContent = 'Encrypting & saving voice note…';
        recBtn.disabled = true;
        try {
          const dataUrl = await new Promise((resolve, reject) => {
            const r = new FileReader();
            r.onload = () => resolve(String(r.result || ''));
            r.onerror = () => reject(new Error('Could not read audio recording.'));
            r.readAsDataURL(blob);
          });
          const saved = await api('/api/together', {
            action: 'sendVoiceNote',
            actor,
            caption: voiceCaption.value.trim(),
            durationSec,
            audio: dataUrl,
            operationId: uuid(),
          });
          voiceCaption.value = '';
          installState(saved);
        } catch (err) {
          voiceStatus.textContent = err.message || 'Could not save voice note.';
          recBtn.disabled = !actor || !isWritable();
        }
      };
      activeRec.start();
    } catch {
      stopTracks();
      voiceStatus.textContent = 'Microphone permission was blocked.';
    }
  };
  const recRow = node('div', 'voice-controls');
  recRow.append(recBtn, voiceTimer);
  voiceBox.append(voiceCaption, recRow, voiceStatus);
  jarDialog.append(voiceBox);

  const voiceList = node('div', 'jar-list');
  const voices = [...(shared?.voiceNotes || [])].reverse();
  for (const v of voices) {
    const card = node('div', 'voice-note-card');
    const listened = Boolean(v.listenedBy?.[v.to]);
    const h = node('div', 'jar-item-head');
    h.append(
      node('span', '', `🎙️ ${personName(v.from)} → ${personName(v.to)} · ${v.durationSec}s`),
      node('span', '', listened ? 'Listened ♡' : (v.to === actor ? 'New ✨' : 'Sent'))
    );
    card.append(h);
    if (v.caption) card.append(node('p', '', v.caption));
    const audio = document.createElement('audio');
    audio.controls = true;
    audio.preload = 'none';
    audio.src = `/api/together?voiceNote=${encodeURIComponent(v.id)}`;
    if (actor === v.to && !listened && isWritable()) {
      audio.addEventListener('play', () => {
        api('/api/together', { action: 'markVoiceNoteListened', actor, id: v.id, operationId: uuid() })
          .then(installState).catch(() => {});
      }, { once: true });
    }
    card.append(audio);
    if (actor && isWritable()) {
      const acts = node('div', 'jar-item-actions');
      const del = node('button', 'quiet-link', 'Remove');
      del.type = 'button';
      del.onclick = async () => {
        try { installState(await api('/api/together', { action: 'removeVoiceNote', actor, id: v.id, operationId: uuid() })); }
        catch (e) { voiceStatus.textContent = e.message; }
      };
      acts.append(del);
      card.append(acts);
    }
    revealSearchHit(card, 'voice', v.id);
    voiceList.append(card);
  }
  if (voices.length) jarDialog.append(voiceList);
}
$$('[data-open-jar]').forEach(btn => btn.addEventListener('click', openLoveJar));

// --- Daily Question / Prompt Card ---
function renderDailyPrompt() {
  const qEl = $('[data-prompt-question]'), body = $('[data-prompt-body]'), form = $('[data-prompt-form]'), pill = $('[data-prompt-pill]');
  if (!qEl || !body || !form) return;
  const dp = shared?.dailyPrompt;
  if (!dp) { qEl.textContent = 'Loading today’s question…'; return; }
  qEl.textContent = dp.prompt;
  const actor = actorFromSide(side);
  const partner = actor === 'asnat' ? 'youssef' : 'asnat';
  const mine = actor ? dp.answers?.[actor] : null;
  const theirs = actor ? dp.answers?.[partner] : null;

  if (pill) {
    pill.classList.toggle('is-revealed', Boolean(dp.revealed));
    const customTag = dp.customBy ? ` · Asked by ${personName(dp.customBy)}` : '';
    pill.textContent = (dp.revealed ? 'Revealed ♡' : (mine?.answered || theirs?.answered) ? `Waiting for ${personName(mine?.answered ? partner : actor)}` : 'New today') + customTag;
  }

  body.replaceChildren();
  if (dp.revealed) {
    const list = node('div', 'prompt-answers');
    for (const who of ['asnat', 'youssef']) {
      const row = node('div', 'prompt-answer-row');
      row.append(node('strong', '', personName(who)), node('p', '', dp.answers[who]?.text || ''));
      list.append(row);
    }
    const saveQuoteBtn = node('button', 'quiet-link', 'Save both answers to Quotes ♡'); saveQuoteBtn.type = 'button';
    saveQuoteBtn.onclick = async () => {
      saveQuoteBtn.disabled = true; saveQuoteBtn.textContent = 'Saving to Quotes…';
      try {
        const text = `${dp.prompt}\nAsnat: ${dp.answers.asnat.text}\nYoussef: ${dp.answers.youssef.text}`;
        const res = await fetch('/api/memories', { method: 'POST', credentials: 'same-origin', headers: { 'Content-Type': 'application/json', 'X-Asechka-Memories': '1' }, body: JSON.stringify({ action: 'addQuote', operationId: uuid(), date: dp.day, text, note: 'From Today’s Question', ...(actor ? { author: actor } : {}) }) });
        if (!res.ok) throw new Error('Could not save quote right now.');
        saveQuoteBtn.textContent = 'Saved to Quotes ♡';
      } catch (e) { saveQuoteBtn.textContent = e.message; saveQuoteBtn.disabled = false; }
    };
    body.append(list, saveQuoteBtn);
    form.hidden = true;
    appendPromptHistoryFooter(body, dp);
    return;
  }

  if (actor && mine?.answered) {
    const list = node('div', 'prompt-answers');
    const mineRow = node('div', 'prompt-answer-row'); mineRow.append(node('strong', '', `${personName(actor)} (you)`), node('p', '', mine.text || 'Saved ♡'));
    const waitRow = node('div', 'prompt-answer-row is-blurred'); waitRow.append(node('strong', '', personName(partner)), node('p', '', 'Waiting for their reply to unlock both answers together…'));
    list.append(mineRow, waitRow);
    body.append(list);
    form.hidden = true;
    appendPromptHistoryFooter(body, dp);
    return;
  }

  if (actor && theirs?.answered) {
    const hint = node('div', 'prompt-answer-row is-blurred');
    hint.append(node('strong', '', `${personName(partner)} already replied!`), node('p', '', 'Answer below to reveal what they wrote for you today.'));
    body.append(hint);
  } else if (!actor) {
    body.append(node('p', 'soft-loading', 'Choose your side on the heart card to answer today’s question.'));
  }
  form.hidden = !actor || !isWritable();
  appendPromptHistoryFooter(body, dp);
}

let promptHistoryDialog;
function appendPromptHistoryFooter(body, dp) {
  const history = Array.isArray(dp?.history) ? dp.history : [];
  const queued = Array.isArray(dp?.customQueue) ? dp.customQueue.length : 0;
  const footer = node('div', 'prompt-card-actions');
  const btn = node('button', 'quiet-link', history.length ? `Archive (${history.length}) & Custom Q${queued ? ` (${queued})` : ''} ↗` : 'Ask a custom question & archive ↗');
  btn.type = 'button';
  btn.onclick = () => openPromptHistory();
  footer.append(node('span', 'pinned-note-meta', 'New at midnight Eastern · Last 60 entries'), btn);
  body.append(footer);
}

function openPromptHistory() {
  if (!promptHistoryDialog) {
    promptHistoryDialog = node('dialog', 'jar-dialog');
    promptHistoryDialog.setAttribute('aria-label', 'Our Daily Question Archive');
    document.body.append(promptHistoryDialog);
  }
  fillPromptHistoryDialog();
  if (!promptHistoryDialog.open) promptHistoryDialog.showModal();
}

function fillPromptHistoryDialog() {
  if (!promptHistoryDialog) return;
  promptHistoryDialog.replaceChildren();
  const head = node('div', 'hub-card-top');
  head.append(node('h2', 'hub-card-heading', 'Our Question Archive ♡'));
  const close = node('button', 'quiet-link', 'Close'); close.type = 'button'; close.onclick = () => promptHistoryDialog.close();
  head.append(close);
  promptHistoryDialog.append(head);

  const actor = actorFromSide(side);
  const customBox = node('form', 'custom-prompt-box');
  customBox.append(node('strong', '', '✨ Ask a custom question for our daily prompt'));
  const qInput = node('textarea', '');
  qInput.rows = 2; qInput.maxLength = 240; qInput.required = true;
  qInput.placeholder = 'Write a question you want both of us to answer…';
  const forTodayLabel = node('label', 'jar-mode-row');
  const forTodayCheck = Object.assign(document.createElement('input'), { type: 'checkbox' });
  forTodayLabel.append(forTodayCheck, document.createTextNode(' Use for today right now (if unanswered)'));
  const qRow = node('div', 'prompt-form-row');
  const qStatus = node('span', 'prompt-feedback', actor ? '' : 'Choose your side on Home first.');
  const qBtn = node('button', 'hub-action-btn', 'Add question ♡');
  qBtn.type = 'submit'; qBtn.disabled = !actor || !isWritable();
  qRow.append(qStatus, qBtn);
  qInput.setAttribute('aria-label', 'Custom daily question');
  customBox.append(node('p', 'pinned-note-meta', 'Keep up to 30 upcoming questions. The archive holds the last 60 entries.'), qInput, forTodayLabel, qRow);
  customBox.onsubmit = async e => {
    e.preventDefault();
    if (!actor || !qInput.value.trim()) return;
    qBtn.disabled = true; qStatus.textContent = 'Adding…';
    try {
      const saved = await api('/api/together', { action: 'addCustomPrompt', actor, text: qInput.value.trim(), forToday: forTodayCheck.checked, operationId: uuid() });
      qInput.value = '';
      installState(saved);
    } catch (err) { qStatus.textContent = err.message; qBtn.disabled = false; }
  };
  promptHistoryDialog.append(customBox);

  const queue = Array.isArray(shared?.dailyPrompt?.customQueue) ? shared.dailyPrompt.customQueue : [];
  if (queue.length) {
    const qList = node('div', 'jar-list');
    qList.append(node('strong', '', `Upcoming custom questions (${queue.length})`));
    for (const q of queue) {
      const row = node('div', 'jar-item');
      const h = node('div', 'jar-item-head');
      h.append(node('span', '', `Asked by ${personName(q.by)}`), node('span', '', 'Queued'));
      row.append(h, node('p', '', q.text));
      if (actor && isWritable()) {
        const rm = node('button', 'quiet-link', 'Remove'); rm.type = 'button';
        rm.onclick = async () => {
          try { installState(await api('/api/together', { action: 'removeCustomPrompt', actor, id: q.id, operationId: uuid() })); }
          catch (err) { qStatus.textContent = err.message; }
        };
        const acts = node('div', 'jar-item-actions'); acts.append(rm); row.append(acts);
      }
      qList.append(row);
    }
    promptHistoryDialog.append(qList);
  }

  const history = Array.isArray(shared?.dailyPrompt?.history) ? shared.dailyPrompt.history : [];
  const list = node('div', 'prompt-history-list');
  if (!history.length) {
    list.append(node('p', 'soft-loading', 'As we answer daily questions together, our past answers will collect here.'));
  } else {
    for (const item of history) {
      const asnatAns = item.asnat || item.answers?.asnat || '';
      const youssefAns = item.youssef || item.answers?.youssef || '';
      const card = node('div', 'prompt-history-item');
      revealSearchHit(card, 'question', item.day);
      const h = node('div', 'prompt-history-head');
      h.append(node('span', '', dateText(item.day)), node('span', '', asnatAns && youssefAns ? 'Both answered ♡' : 'Saved'));
      card.append(h, node('p', 'prompt-history-question', item.prompt));
      const answers = node('div', 'prompt-answers');
      if (asnatAns) {
        const r = node('div', 'prompt-answer-row');
        r.append(node('strong', '', 'Asnat'), node('p', '', asnatAns));
        answers.append(r);
      }
      if (youssefAns) {
        const r = node('div', 'prompt-answer-row');
        r.append(node('strong', '', 'Youssef'), node('p', '', youssefAns));
        answers.append(r);
      }
      card.append(answers);
      list.append(card);
    }
  }
  promptHistoryDialog.append(list);
}

$('[data-prompt-form]')?.addEventListener('submit', async event => {
  event.preventDefault();
  const actor = actorFromSide(side), input = $('[data-prompt-input]'), fb = $('[data-prompt-feedback]'), btn = $('[data-prompt-submit]');
  if (!actor || !input?.value.trim()) return;
  btn.disabled = true; fb.textContent = 'Saving…';
  const payload = { action: 'answerPrompt', actor, text: input.value.trim(), day: shared?.dailyPrompt?.day, operationId: uuid() };
  if (!navigator.onLine) {
    enqueueTogetherAction(payload);
    input.value = '';
    fb.textContent = 'Saved offline — will sync automatically ♡';
    shared = projectTogetherOutbox(shared);
    renderDailyPrompt();
    btn.disabled = false;
    return;
  }
  try {
    const saved = await api('/api/together', payload);
    input.value = ''; fb.textContent = '';
    installState(saved);
  } catch (e) {
    if (e.status === 0 || !navigator.onLine) {
      enqueueTogetherAction(payload);
      input.value = '';
      fb.textContent = 'Queued on device — will auto-send ♡';
      shared = projectTogetherOutbox(shared);
      renderDailyPrompt();
    } else {
      fb.textContent = e.message;
    }
  }
  finally { btn.disabled = false; }
});

// --- Song of the Moment on Home ---
async function loadMomentSong() {
  const host = $('[data-moment-song]'); if (!host) return;
  try {
    const data = await api('/api/music');
    const song = data.moment || data.tracks?.[0] || null;
    host.replaceChildren();
    if (!song) { host.append(node('p', 'soft-loading', 'Pick a song that feels like today on Music.')); return; }
    const row = node('div', 'moment-song-row');
    if (song.artworkUrl && /^https:\/\/[^/]+\.mzstatic\.com\//.test(song.artworkUrl)) {
      const img = node('img', 'moment-song-art'); img.src = song.artworkUrl; img.alt = song.title; img.loading = 'lazy'; row.append(img);
    }
    const meta = node('div', 'moment-song-meta');
    meta.append(node('strong', '', song.title), node('span', '', `${song.artist}${song.actor ? ` · picked by ${personName(song.actor)}` : data.moment ? '' : ' · #1 in soundtrack'}`));
    row.append(meta);
    host.append(row);
    if (song.note) host.append(node('p', 'moment-song-note', song.note));
    const links = node('div', 'moment-song-links');
    if (song.trackUrl && /^https:\/\/(?:music|itunes)\.apple\.com\//.test(song.trackUrl)) {
      const a = node('a', 'daily-link', 'Apple Music ↗'); a.href = song.trackUrl; a.target = '_blank'; a.rel = 'noopener noreferrer'; links.append(a);
    }
    const sp = node('a', 'daily-link', 'Spotify ↗'); sp.href = 'https://open.spotify.com/search/' + encodeURIComponent(`${song.title} ${song.artist}`); sp.target = '_blank'; sp.rel = 'noopener noreferrer'; links.append(sp);
    host.append(links);
  } catch {
    // Quietly keep fallback copy.
  }
}

// --- Camera partner-shot badge on Home ---
async function loadCameraBadge() {
  const badge = $('[data-camera-badge]'); if (!badge) return;
  try {
    const cam = await api('/api/camera');
    const roll = cam.rolls?.find(r => !r.developedAt);
    if (!roll) { cameraDigestInfo = null; badge.hidden = true; renderDigestBanner(); return; }
    const cap = roll.capacity || 8;
    const actor = actorFromSide(side);
    cameraDigestInfo = {
      id: roll.id, shots: roll.shots.length,
      cap,
      ready: Boolean(roll.shots.length >= cap || roll.sundayReady),
      lastShotActor: roll.lastShotActor || null,
    };
    if (cameraDigestInfo.ready) {
      badge.textContent = 'Ready!'; badge.hidden = false;
    } else if (actor && roll.lastShotActor && roll.lastShotActor !== actor) {
      badge.textContent = `${roll.shots.length}/${cap}`; badge.hidden = false;
    } else if (roll.shots.length > 0) {
      badge.textContent = `${roll.shots.length}/${cap}`; badge.hidden = false;
    } else {
      badge.hidden = true;
    }
    renderDigestBanner();
  } catch { badge.hidden = true; }
}

// --- Since You Were Last Here Digest ---
function renderDigestBanner() {
  const host = $('[data-digest-banner]');
  if (!host || !shared) { if (host) host.hidden = true; return; }
  const actor = actorFromSide(side);
  const partner = actor === 'asnat' ? 'youssef' : actor === 'youssef' ? 'asnat' : '';
  const partnerSide = side === 'me' ? 'asechka' : side === 'asechka' ? 'me' : '';
  const chips = [];

  const unreadNotes = (shared.messages || []).filter(m => !m.closedAt && (!actor || m.to === actor)).length;
  if (unreadNotes > 0) {
    const btn = node('button', 'digest-chip', `💌 ${unreadNotes} Love Jar ${unreadNotes === 1 ? 'note' : 'notes'}`);
    btn.type = 'button'; btn.onclick = openLoveJar; chips.push(btn);
  }
  const unlistenedVoices = (shared.voiceNotes || []).filter(v => actor ? (v.to === actor && !v.listenedBy?.[actor]) : !Object.keys(v.listenedBy || {}).length).length;
  if (unlistenedVoices > 0) {
    const btn = node('button', 'digest-chip', `🎙️ ${unlistenedVoices} new voice ${unlistenedVoices === 1 ? 'note' : 'notes'}`);
    btn.type = 'button'; btn.onclick = openLoveJar; chips.push(btn);
  }
  if (partner && shared.dailyPrompt?.answers?.[partner]?.answered && !shared.dailyPrompt?.answers?.[actor]?.answered) {
    const a = node('a', 'digest-chip', `💭 ${personName(partner)} answered today’s question`);
    a.href = '#daily-prompt-card'; chips.push(a);
  }
  if (cameraDigestInfo?.ready) {
    const a = node('a', 'digest-chip', '📷 Film roll ready to develop!');
    a.href = '/camera.html'; chips.push(a);
  } else if (cameraDigestInfo?.shots && actor && cameraDigestInfo.lastShotActor === partner) {
    const a = node('a', 'digest-chip', `📷 ${personName(partner)} took a shot (${cameraDigestInfo.shots}/${cameraDigestInfo.cap})`);
    a.href = '/camera.html'; chips.push(a);
  }
  if (shared.dateSpin && shared.dateSpin.pickedAt && (Date.now() - Date.parse(shared.dateSpin.pickedAt)) < 36 * 3600 * 1000) {
    const a = node('a', 'digest-chip', `🎲 Tonight’s pick: ${shared.dateSpin.title}`);
    a.href = '/together.html#date-night'; chips.push(a);
  }
  if (partnerSide && lastVisitMs > 0) {
    const sentMs = Date.parse(shared.hearts?.[partnerSide]?.sentAt || '');
    if (Number.isFinite(sentMs) && sentMs > lastVisitMs) {
      const a = node('a', 'digest-chip', `♡ ${personName(partner)} left you a heart`);
      a.href = '#our-days'; chips.push(a);
    }
  }
  const digestKey = DIGEST_KEY + side;
  const signature = JSON.stringify([
    side, shared.messages?.filter(m => !m.closedAt && (!actor || m.to === actor)).map(m => m.id) || [],
    shared.voiceNotes?.filter(v => !actor || (v.to === actor && !v.listenedBy?.[actor])).map(v => v.id) || [],
    shared.dailyPrompt?.answers?.[partner]?.answeredAt, shared.dateSpin?.id, shared.hearts?.[partnerSide]?.sentAt,
    cameraDigestInfo?.id, cameraDigestInfo?.shots, cameraDigestInfo?.ready,
  ]);
  try { digestDismissed = localStorage.getItem(digestKey); } catch {}
  if (!chips.length || signature === digestDismissed) { host.hidden = true; return; }
  host.hidden = false;
  host.replaceChildren();
  const group = node('div', 'digest-items');
  group.append(node('strong', '', 'Since you were last here:'), ...chips);
  const doneBtn = node('button', 'quiet-link', 'Caught up ✓');
  doneBtn.type = 'button';
  doneBtn.onclick = () => {
    digestDismissed = signature;
    try { localStorage.setItem(digestKey, signature); } catch {}
    lastVisitMs = Date.now();
    try { localStorage.setItem(LAST_VISIT_KEY, String(lastVisitMs)); } catch {}
    host.hidden = true;
  };
  host.append(group, doneBtn);
}

// --- Our Month Monthly Recap ---
function renderMonthlyRecap() {
  const host = $('[data-monthly-recap]');
  const pill = $('[data-monthly-month]');
  if (!host) return;
  const recap = shared?.monthlyRecap;
  if (!recap) return;
  if (pill) pill.textContent = recap.label || recap.month || 'This month';
  host.replaceChildren();
  const grid = node('div', 'monthly-recap-stats');
  const stats = [
    { v: (recap.hearts?.total || 0).toLocaleString(), l: `Hearts (${recap.bothDays || 0} days together)` },
    { v: String(recap.activeDays || 0), l: 'Active days this month' },
    { v: String(recap.promptDays || 0), l: 'Daily questions answered' },
    { v: String((recap.loveNotes || 0) + (recap.voiceNotes || 0)), l: `Love notes & ${recap.voiceNotes || 0} voice` },
    { v: String((recap.completedPlans || 0) + (recap.completedDates || 0)), l: 'Wishes & dates done ♡' },
  ];
  for (const s of stats) {
    const box = node('div', 'monthly-stat');
    box.append(node('strong', '', s.v), node('span', '', s.l));
    grid.append(box);
  }
  host.append(grid);
  if (recap.bestDay) {
    host.append(node('p', 'pinned-note-meta', `Biggest day in ${recap.label}: ${dateText(recap.bestDay.day)} (${Number(recap.bestDay.total || 0).toLocaleString()} ♡)`));
  }
}

// --- Date Night & Watchlist + Spinner (together.html) ---
const DATE_CAT_LABELS = { movie: '🎬 Movie', show: '📺 Show', date: '🌙 Date', food: '🍜 Food', cozy: '🕯 Cozy' };
let dateIdeaDialog = null;
let lastDateView = '';
function renderDateIdeas() {
  const host = $('#date-ideas-list');
  if (!host) return;
  const ideas = Array.isArray(shared?.dateIdeas) ? shared.dateIdeas : [];
  const spinBanner = $('[data-date-spin-result]');
  if (spinBanner) {
    const sp = shared?.dateSpin;
    if (sp && sp.title) {
      spinBanner.hidden = false;
      spinBanner.textContent = `🎲 Tonight’s spin: ${DATE_CAT_LABELS[sp.category] || '✧'} “${sp.title}”${sp.note ? ` — ${sp.note}` : ''} · spun by ${personName(sp.pickedBy)}`;
    } else {
      spinBanner.hidden = true;
    }
  }
  // Cached items paint first. Skip an identical refresh to retain the user's
  // focused card, scroll position and keyboard selection.
  const viewKey = JSON.stringify([ideas, dateFilter, isWritable(), side]);
  if (viewKey === lastDateView) return;
  const activeCard = document.activeElement?.closest('.date-idea-card');
  const focusedId = host.contains(activeCard) ? activeCard.dataset.ideaId : null;
  const activeButton = activeCard ? [...activeCard.querySelectorAll('button')].indexOf(document.activeElement) : -1;
  host.replaceChildren();
  lastDateView = viewKey;
  const filtered = ideas.filter(item => dateFilter === 'all' || item.category === dateFilter);
  if (!filtered.length) {
    host.append(node('p', 'bucket-filter-empty', ideas.length ? 'No ideas in this category yet — add one or view All.' : 'Add movies, shows, food spots, or cozy date nights and spin for tonight! ♡'));
    return;
  }
  const actor = actorFromSide(side) || 'youssef';
  for (const item of [...filtered].sort((a, b) => Number(a.done) - Number(b.done))) {
    const card = node('article', `date-idea-card${item.done ? ' is-done' : ''}`);
    card.dataset.ideaId = item.id;
    revealSearchHit(card, 'date', item.id);
    const h = node('div', 'date-idea-head');
    h.append(node('span', '', DATE_CAT_LABELS[item.category] || item.category), node('span', '', item.done ? 'Done ♡' : 'Up next'));
    card.append(h, node('h3', '', item.title));
    if (item.note) card.append(node('p', 'date-idea-note', item.note));
    if (item.done) {
      for (const who of ['asnat', 'youssef']) {
        const row = node('div', 'star-row');
        row.append(node('span', '', `${personName(who)}:`));
        const current = Number(item.ratings?.[who] || 0);
        for (let s = 1; s <= 5; s++) {
          const sb = node('button', `star-btn${s <= current ? ' is-on' : ''}`, '★');
          sb.type = 'button';
          sb.disabled = !isWritable();
          sb.setAttribute('aria-label', `Rate ${item.title} ${s} stars for ${personName(who)}`);
          sb.onclick = async () => {
            try {
              installState(await api('/api/together', {
                action: 'saveDateIdea', actor: who, id: item.id, title: item.title, category: item.category,
                note: item.note || '', done: true, ratings: { [who]: s }, operationId: uuid(),
              }));
            } catch (e) { notice(e.message, e); }
          };
          row.append(sb);
        }
        card.append(row);
      }
    }
    const acts = node('div', 'jar-item-actions');
    const toggleBtn = node('button', 'quiet-link', item.done ? 'Move to up next' : 'Mark done & rate ★');
    toggleBtn.type = 'button'; toggleBtn.disabled = !isWritable();
    toggleBtn.onclick = async () => {
      try {
        installState(await api('/api/together', {
          action: 'saveDateIdea', actor, id: item.id, title: item.title, category: item.category,
          note: item.note || '', done: !item.done, operationId: uuid(),
        }));
      } catch (e) { notice(e.message, e); }
    };
    const editBtn = node('button', 'quiet-link', 'Edit'); editBtn.type = 'button'; editBtn.disabled = !isWritable();
    editBtn.onclick = () => openDateIdeaDialog(item);
    const rmBtn = node('button', 'quiet-link', 'Remove'); rmBtn.type = 'button'; rmBtn.disabled = !isWritable();
    rmBtn.onclick = async () => {
      try { installState(await api('/api/together', { action: 'removeDateIdea', actor, id: item.id, operationId: uuid() })); }
      catch (e) { notice(e.message, e); }
    };
    acts.append(toggleBtn, editBtn, rmBtn);
    card.append(acts);
    host.append(card);
    if (focusedId === String(item.id)) {
      card.tabIndex = -1;
      const focus = card.querySelectorAll('button')[activeButton];
      (focus && !focus.disabled ? focus : card).focus({ preventScroll: true });
    }
  }
}

function openDateIdeaDialog(item = null) {
  if (!dateIdeaDialog) {
    dateIdeaDialog = node('dialog', 'jar-dialog');
    dateIdeaDialog.setAttribute('aria-label', 'Date night idea');
    document.body.append(dateIdeaDialog);
  }
  dateIdeaDialog.replaceChildren();
  const head = node('div', 'hub-card-top');
  head.append(node('h2', 'hub-card-heading', item ? 'Edit date night idea' : 'Add a date night or watchlist idea'));
  const close = node('button', 'quiet-link', 'Close'); close.type = 'button'; close.onclick = () => dateIdeaDialog.close(); head.append(close);
  dateIdeaDialog.append(head);
  const form = node('form', 'jar-form');
  const titleIn = Object.assign(document.createElement('input'), { type: 'text', maxLength: 120, required: true, placeholder: 'e.g. Studio Ghibli movie marathon, ramen spot…', value: item?.title || '' });
  const catSel = document.createElement('select');
  for (const [val, label] of Object.entries(DATE_CAT_LABELS)) {
    const opt = document.createElement('option'); opt.value = val; opt.textContent = label; catSel.append(opt);
  }
  catSel.value = item?.category || 'date';
  const noteIn = Object.assign(document.createElement('textarea'), { rows: 2, maxLength: 400, placeholder: 'Optional note, link, or vibe…', value: item?.note || '' });
  const status = node('p', 'prompt-feedback', '');
  const submit = node('button', 'hub-action-btn', item ? 'Save changes ♡' : 'Add to our list ♡'); submit.type = 'submit';
  form.append(titleIn, catSel, noteIn, submit, status);
  form.onsubmit = async e => {
    e.preventDefault();
    submit.disabled = true; status.textContent = 'Saving…';
    try {
      const saved = await api('/api/together', {
        action: 'saveDateIdea', actor: actorFromSide(side) || 'youssef',
        ...(item?.id ? { id: item.id } : {}),
        title: titleIn.value.trim(), category: catSel.value, note: noteIn.value.trim(),
        done: Boolean(item?.done), operationId: uuid(),
      });
      installState(saved);
      dateIdeaDialog.close();
    } catch (err) { status.textContent = err.message; submit.disabled = false; }
  };
  dateIdeaDialog.append(form);
  if (!dateIdeaDialog.open) dateIdeaDialog.showModal();
  titleIn.focus();
}

$$('[data-date-filter]').forEach(btn => btn.addEventListener('click', () => {
  dateFilter = btn.dataset.dateFilter || 'all';
  $$('[data-date-filter]').forEach(other => other.setAttribute('aria-pressed', String(other === btn)));
  renderDateIdeas();
}));
$$('[data-add-date-idea]').forEach(btn => btn.addEventListener('click', () => openDateIdeaDialog(null)));
$$('[data-date-spin-btn]').forEach(btn => btn.addEventListener('click', async () => {
  if (!isWritable()) return;
  btn.disabled = true;
  try {
    const saved = await api('/api/together', { action: 'pickDateIdea', actor: actorFromSide(side) || 'youssef', category: dateFilter, operationId: uuid() });
    installState(saved);
  } catch (err) { notice(err.message, err); }
  finally { btn.disabled = !isWritable(); }
}));

// --- Opt-in Web Notifications + Web Push (VAPID) ---
function b64uToUint8(base64url) {
  const pad = '='.repeat((4 - (base64url.length % 4)) % 4);
  const raw = atob((base64url + pad).replace(/-/g, '+').replace(/_/g, '/'));
  const out = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) out[i] = raw.charCodeAt(i);
  return out;
}
async function syncWebPushSubscription(enable) {
  if (!('serviceWorker' in navigator) || !('PushManager' in window)) return;
  try {
    const reg = await navigator.serviceWorker.ready;
    const existing = await reg.pushManager.getSubscription();
    if (!enable) {
      if (existing) {
        const endpoint = existing.endpoint;
        await existing.unsubscribe().catch(() => {});
        await fetch('/api/push', {
          method: 'POST',
          credentials: 'same-origin',
          headers: { 'Content-Type': 'application/json', 'X-Asechka-Push': '1', Accept: 'application/json' },
          body: JSON.stringify({ action: 'unsubscribe', endpoint }),
        }).catch(() => {});
      }
      return;
    }
    const statusRes = await fetch('/api/push', { credentials: 'same-origin', headers: { Accept: 'application/json' } });
    if (!statusRes.ok) return;
    const status = await statusRes.json();
    if (!status?.enabled || !status?.vapidPublicKey) return;
    const sub = existing || await reg.pushManager.subscribe({
      userVisibleOnly: true,
      applicationServerKey: b64uToUint8(status.vapidPublicKey),
    });
    const actor = actorFromSide(side) || 'asnat';
    await fetch('/api/push', {
      method: 'POST',
      credentials: 'same-origin',
      headers: { 'Content-Type': 'application/json', 'X-Asechka-Push': '1', Accept: 'application/json' },
      body: JSON.stringify({ action: 'subscribe', actor, subscription: sub.toJSON() }),
    });
  } catch {
    // Fall back gracefully to foreground notifications if PushManager is unsupported.
  }
}
const notifyBtn = $('[data-notify-toggle]');
if (notifyBtn && typeof Notification !== 'undefined') {
  notifyBtn.hidden = false;
  const syncNotifyBtn = () => {
    const active = notifyEnabled && Notification.permission === 'granted';
    notifyBtn.setAttribute('aria-pressed', String(active));
    notifyBtn.textContent = active ? 'Alerts on' : 'Alerts';
  };
  syncNotifyBtn();
  notifyBtn.addEventListener('click', async () => {
    if (notifyEnabled && Notification.permission === 'granted') {
      notifyEnabled = false; try { localStorage.setItem('asechka-web-notify', '0'); } catch {}
      syncNotifyBtn();
      await syncWebPushSubscription(false);
      return;
    }
    const perm = Notification.permission === 'granted' ? 'granted' : await Notification.requestPermission();
    notifyEnabled = perm === 'granted';
    try { localStorage.setItem('asechka-web-notify', notifyEnabled ? '1' : '0'); } catch {}
    syncNotifyBtn();
    if (notifyEnabled) await syncWebPushSubscription(true);
  });
}

$$('[data-retry-shared]').forEach(button => button.addEventListener('click', () => { loadShared(); loadMemory(); }));

async function loadMemory() {
  const host = $('[data-daily-memory]'); if (!host) return;
  try {
    const data = await api('/api/daily-memory');
    const memory = data.throwback || data.memory;
    const kicker = $('[data-throwback-kicker]');
    if (kicker) kicker.textContent = data.throwback?.throwbackLabel ? `${data.throwback.throwbackLabel.toUpperCase()} · THROWBACK` : 'A LITTLE MEMORY, JUST FOR TODAY';
    const date = $('[data-memory-day]'); if (date) date.textContent = dateText(memory?.date || data.day);
    if (host.dataset.memoryKey === `${data.day}:${memory?.id}`) return;
    host.dataset.memoryKey = `${data.day}:${memory?.id}`; host.replaceChildren();
    if (!memory) { host.append(node('p', 'soft-loading', 'A little room for the memories we’re about to make. ♡')); return; }
    if (memory.kind === 'quote') {
      host.append(node('blockquote', 'daily-quote', memory.text)); if (memory.note) host.append(node('p', 'daily-note', memory.note));
      const link = node('a', 'daily-link', 'Find it in our quotes ↗'); link.href = '/quotes.html'; host.append(link);
    } else if (memory.kind === 'photo') {
      const photo = node('a', 'daily-photo'); photo.href = '/pictures.html'; const image = node('img'); image.src = memory.image; image.alt = memory.caption || 'A picture from our saved memories'; image.decoding = 'async';
      image.addEventListener('error', () => { image.hidden = true; photo.append(node('p', '', 'This little picture is waiting in our album.')); }, { once: true }); photo.append(image, node('p', '', memory.caption || 'one of our little moments ♡')); host.append(photo);
      const link = node('a', 'daily-link', 'Revisit our pictures ↗'); link.href = '/pictures.html'; host.append(link);
    } else if (memory.kind === 'song') {
      const song = node('div', 'daily-song'), art = node('div', 'daily-song-art'), copy = node('div');
      const validLink = typeof memory.url === 'string' && /^https:\/\/(?:music|itunes)\.apple\.com\//.test(memory.url);
      if (memory.artwork && /^https:\/\/[^/]+\.mzstatic\.com\//.test(memory.artwork) && validLink) { const image = node('img'); image.src = memory.artwork; image.alt = `${memory.album} album artwork`; art.append(image); image.addEventListener('error', () => { image.replaceWith(node('span', 'daily-song-empty', '♫')); }, { once: true }); }
      else art.append(node('span', 'daily-song-empty', '♫'));
      if (validLink) { const badge = node('a', 'itunes-badge'); badge.href = memory.url; badge.target = '_blank'; badge.rel = 'noopener noreferrer'; badge.setAttribute('aria-label', `Get ${memory.title} on iTunes Store (opens in a new tab)`); const image = node('img'); image.src = '/assets/itunes-badge.svg'; image.alt = 'Get it on iTunes Store'; badge.append(image); art.append(badge); }
      copy.append(node('h4', '', memory.title), node('p', '', memory.artist), node('p', '', memory.album)); if (validLink) { const listen = node('a', 'daily-link', 'Listen in Apple Music ↗'); listen.href = memory.url; listen.target = '_blank'; listen.rel = 'noopener noreferrer'; copy.append(listen); } song.append(art, copy); host.append(song); if (memory.note) host.append(node('p', 'daily-note', memory.note)); const link = node('a', 'daily-link', 'See our shared soundtrack ↗'); link.href = '/music.html'; host.append(link);
    }
  } catch (error) { host.dataset.memoryKey = ''; host.replaceChildren(node('p', 'soft-loading', error.status === 401 ? 'Unlock our little door to see today’s memory.' : error.message)); const retry = node('button', 'quiet-link', 'Try today’s memory again'); retry.type = 'button'; retry.addEventListener('click', loadMemory); host.append(retry); }
  finally { host.setAttribute('aria-busy', 'false'); }
}

function photoButton(item) {
  const button = node('button', 'bucket-photo-button'); button.type = 'button'; button.setAttribute('aria-label', `Open our photo for ${item.title}`);
  const image = node('img'); image.src = `/api/together-photo?kind=bucket&id=${item.photoId}`; image.alt = `Our memory: ${item.title}`; image.loading = 'lazy'; image.decoding = 'async'; button.append(image);
  image.addEventListener('error', () => { button.replaceChildren(node('span', 'bucket-photo-fallback', 'This photo is taking a little longer. Tap to try again.')); }, { once: true });
  button.addEventListener('click', () => openPhoto(item)); return button;
}
function renderList() {
  const host = $('#bucket-list'); if (!host) return;
  const active = document.activeElement, restore = active?.closest('[data-item-id]') ? { id: active.closest('[data-item-id]').dataset.itemId, action: active.dataset.planAction } : null;
  host.replaceChildren(); const list = shared?.bucketList || [];
  const empty = $('#bucket-empty'); empty.hidden = list.length !== 0;
  if (!list.length) return;
  const shown = list.filter(item => filter === 'all' || (filter === 'done' ? item.completed : !item.completed));
  if (!shown.length) { host.append(node('p', 'bucket-filter-empty', filter === 'done' ? 'Our first “we did it” moment is still ahead of us. ♡' : 'Every little wish here became a memory. Time for our next one?')); return; }
  for (const item of shown) {
    const card = node('article', 'bucket-card'); card.dataset.itemId = item.id;
    revealSearchHit(card, 'wish', item.id);
    if (item.completed && item.photoId) card.append(photoButton(item));
    const content = node('div', 'bucket-card-content'), top = node('div', 'bucket-card-top'); top.append(node('span', `plan-state${item.completed ? ' done' : ''}`, item.completed ? 'We did it ♡' : 'Still dreaming'), node('span', 'plan-index', String(list.indexOf(item) + 1).padStart(2, '0')));
    content.append(top, node('h3', '', item.title)); if (item.place) { const place = node('p', 'bucket-place'); place.append(node('span', '', '⌁'), node('span', '', item.place)); content.append(place); } if (item.note) content.append(node('p', 'bucket-note', item.note));
    if (item.completedAt) content.append(node('p', 'bucket-done-date', `Made into a memory · ${dateText(item.completedAt)}`));
    const actions = node('div', 'bucket-card-actions');
    const complete = node('button', 'button button-outline', item.completed ? 'Still dreaming again' : 'We did it ♡'); complete.type = 'button'; complete.dataset.planAction = 'complete'; complete.disabled = !isWritable() || busy; complete.setAttribute('aria-label', item.completed ? `Move ${item.title} back to still dreaming` : `Complete ${item.title}`); complete.addEventListener('click', () => item.completed ? toggleItem(item, false) : openPlan(item, { complete: true })); actions.append(complete);
    const edit = node('button', 'bucket-edit', item.completed && !item.photoId ? 'Add a picture ↗' : 'Edit'); edit.type = 'button'; edit.dataset.planAction = 'edit'; edit.disabled = !isWritable() || busy; edit.setAttribute('aria-label', `Edit ${item.title}`); edit.addEventListener('click', () => openPlan(item)); actions.append(edit);
    const remove = node('button', 'bucket-remove', 'Remove'); remove.type = 'button'; remove.dataset.planAction = 'remove'; remove.disabled = !isWritable() || busy; remove.setAttribute('aria-label', `Remove ${item.title}`); remove.addEventListener('click', () => openPlan(item, { remove: true })); actions.append(remove); content.append(actions); card.append(content); host.append(card);
  }
  if (restore) host.querySelector(`[data-item-id="${restore.id}"] [data-plan-action="${restore.action}"]`)?.focus({ preventScroll: true });
}
$$('[data-filter]').forEach(button => button.addEventListener('click', () => { filter = button.dataset.filter; $$('[data-filter]').forEach(other => other.setAttribute('aria-pressed', String(other === button))); renderList(); }));
async function toggleItem(item, completed) {
  if (busy) return; busy = true; renderList();
  try { installState(await api('/api/together', { action: 'toggleItem', id: item.id, expectedRevision: item.revision, completed, operationId: uuid() })); notice('A little wish to look forward to again.'); }
  catch (error) { notice(error.message, error); if (error.status === 409) await loadAfterConflict(); }
  finally { busy = false; renderList(); renderHearts(); }
}
async function loadAfterConflict() { try { installState(await api('/api/together')); } catch {} }
const dialog = $('#plan-dialog'), form = $('#plan-form');
function syncPhotoField() {
  const completed = $('#plan-completed').checked; $('#plan-photo-field').hidden = !completed;
  const preview = $('#plan-photo-preview'); const source = chosenPhoto || (editing?.item?.photoId ? `/api/together-photo?kind=bucket&id=${editing.item.photoId}` : null);
  preview.hidden = !source; if (source) $('#plan-photo-preview-image').src = source;
  $('#clear-chosen-photo').hidden = !chosenPhoto;
  $('#save-plan').textContent = completed ? 'Save our memory' : 'Save our wish';
}
function openPlan(item, { complete = false, remove = false } = {}) {
  if (!dialog || busy || !isWritable()) return;
  returnFocus = document.activeElement; editing = { id: item?.id || uuid(), item: item ? structuredClone(item) : null, remove }; chosenPhoto = null; photoBusy = false; form.reset();
  $('#plan-dialog-title').textContent = remove ? 'Make room for another wish.' : item ? 'Our little plan.' : 'Add a little wish.';
  $('#plan-dialog-description').textContent = remove ? '' : 'It doesn’t have to be grand. It just has to be ours.';
  form.hidden = remove; $('#delete-plan-confirmation').hidden = !remove;
  $('#delete-plan-description').textContent = remove ? `Remove “${item.title}” from our list?` : '';
  $('#plan-title').value = item?.title || ''; $('#plan-place').value = item?.place || ''; $('#plan-note').value = item?.note || '';
  $('#plan-completed').checked = complete || item?.completed || false; $('#plan-form-status').textContent = ''; $('#review-latest-plan').hidden = true; $('#plan-login').hidden = true; $('#plan-photo-help').textContent = 'Keep a picture with this completed wish.';
  $('#save-plan').disabled = false; $('#confirm-delete-plan').disabled = false; syncPhotoField();
  dialog.showModal(); document.body.classList.add('shared-dialog-open'); (remove ? $('#confirm-delete-plan') : $('#plan-title')).focus();
}
function closePlan() { if (busy || photoBusy) return; dialog.close(); }
dialog?.addEventListener('close', () => { document.body.classList.remove('shared-dialog-open'); chosenPhoto = null; editing = null; returnFocus?.focus({ preventScroll: true }); });
dialog?.addEventListener('cancel', event => { if (busy || photoBusy) event.preventDefault(); });
$$('[data-close-plan]').forEach(button => button.addEventListener('click', closePlan));
$$('[data-add-plan]').forEach(button => { button.disabled = true; button.addEventListener('click', () => openPlan(null)); });
$('#plan-completed')?.addEventListener('change', syncPhotoField);
$('#clear-chosen-photo')?.addEventListener('click', () => { chosenPhoto = null; $('#plan-photo').value = ''; $('#plan-photo-help').textContent = 'Keep a picture with this completed wish.'; syncPhotoField(); });
async function compressPhoto(file) {
  if (!['image/jpeg', 'image/png', 'image/webp'].includes(file.type)) throw new Error('Choose a JPG, PNG, or WebP photo.');
  if (file.size > 25000000) throw new Error('Choose a photo smaller than 25 MB.');
  let bitmap;
  try { bitmap = await createImageBitmap(file); } catch { throw new Error('This photo couldn’t be opened. Try a JPG, PNG, or WebP picture.'); }
  try {
    const scale = Math.min(1, 1600 / Math.max(bitmap.width, bitmap.height)); const canvas = document.createElement('canvas'); canvas.width = Math.max(1, Math.round(bitmap.width * scale)); canvas.height = Math.max(1, Math.round(bitmap.height * scale)); const ctx = canvas.getContext('2d'); ctx.fillStyle = '#fff'; ctx.fillRect(0, 0, canvas.width, canvas.height); ctx.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    let quality = .86, data = canvas.toDataURL('image/jpeg', quality);
    while (data.length > 420000 && quality > .34) { quality -= .08; data = canvas.toDataURL('image/jpeg', quality); }
    if (data.length > 420000) { const small = document.createElement('canvas'); small.width = Math.round(canvas.width * .65); small.height = Math.round(canvas.height * .65); small.getContext('2d').drawImage(canvas, 0, 0, small.width, small.height); data = small.toDataURL('image/jpeg', .72); }
    if (data.length > 420000) throw new Error('This picture is still a little too big. Choose a smaller version.'); return data;
  } finally { bitmap.close(); }
}
$('#plan-photo')?.addEventListener('change', async event => {
  const file = event.target.files[0]; if (!file) return;
  photoBusy = true; $('#save-plan').disabled = true; $('#plan-photo-help').textContent = 'Getting your picture ready…';
  try { chosenPhoto = await compressPhoto(file); $('#plan-photo-help').textContent = 'Your picture is ready to save with this memory. ♡'; syncPhotoField(); }
  catch (error) { $('#plan-photo-help').textContent = error.message; event.target.value = ''; }
  finally { photoBusy = false; $('#save-plan').disabled = busy; }
});
async function savePlan(remove = false) {
  if (busy || photoBusy || !editing) return;
  const snapshot = editing;
  const input = { action: remove ? 'removeItem' : 'saveItem', id: snapshot.id, expectedRevision: snapshot.item?.revision || null, operationId: uuid() };
  if (!remove) Object.assign(input, { title: $('#plan-title').value, place: $('#plan-place').value, note: $('#plan-note').value, completed: $('#plan-completed').checked, ...(chosenPhoto && $('#plan-completed').checked ? { photo: chosenPhoto } : {}) });
  busy = true; $('#save-plan').disabled = true; $('#confirm-delete-plan').disabled = true; $('#plan-form-status').textContent = remove ? 'Making a little space…' : 'Keeping this little plan for both of us…'; $('#review-latest-plan').hidden = true;
  try { installState(await api('/api/together', input)); busy = false; dialog.close(); notice(remove ? 'A little space for our next wish.' : input.completed ? 'One more little memory, kept for us. ♡' : 'Our little wish is saved. ♡'); }
  catch (error) { $('#plan-form-status').textContent = error.message; $('#plan-login').hidden = error.status !== 401; if (error.status === 409) { await loadAfterConflict(); $('#review-latest-plan').hidden = false; } }
  finally { busy = false; $('#save-plan').disabled = false; $('#confirm-delete-plan').disabled = false; renderHearts(); renderList(); }
}
form?.addEventListener('submit', event => { event.preventDefault(); savePlan(); });
$('#confirm-delete-plan')?.addEventListener('click', () => savePlan(true));
$('#review-latest-plan')?.addEventListener('click', () => { const current = shared?.bucketList.find(item => item.id === editing?.id); const removing = editing?.remove; dialog.close(); if (current) openPlan(current, { remove: removing }); else notice('This little wish was removed on the other screen.'); });
function openPhoto(item) {
  const lightbox = $('#bucket-lightbox'); if (!lightbox) return; returnFocus = document.activeElement;
  $('#bucket-lightbox-image').src = `/api/together-photo?kind=bucket&id=${item.photoId}`; $('#bucket-lightbox-image').alt = `Our memory: ${item.title}`; $('#bucket-lightbox-caption').textContent = item.title; lightbox.showModal(); document.body.classList.add('shared-dialog-open');
}
$('#close-bucket-photo')?.addEventListener('click', () => $('#bucket-lightbox').close());
$('#bucket-lightbox')?.addEventListener('close', () => { document.body.classList.remove('shared-dialog-open'); returnFocus?.focus({ preventScroll: true }); });

renderSyncPill(); connectLiveSync(); loadShared(); loadMemory(); loadMomentSong(); loadCameraBadge(); renderHearts(); renderPinnedNote(); renderDailyPrompt(); renderDigestBanner(); renderMonthlyRecap(); renderDateIdeas(); queueHeartFlush(); flushTogetherOutbox();
setInterval(() => { if (!document.hidden && !busy && !heartSending && !dialog?.open) { loadShared({ quiet: true }); queueHeartFlush(); flushTogetherOutbox(); } }, 8000);
setInterval(() => { if (!document.hidden && !busy) { loadMemory(); loadMomentSong(); loadCameraBadge(); } }, 120000);
window.addEventListener('focus', () => { if (!busy && !dialog?.open) { connectLiveSync(); loadShared({ quiet: true }); queueHeartFlush(40); flushTogetherOutbox(); loadMemory(); loadMomentSong(); loadCameraBadge(); } });
