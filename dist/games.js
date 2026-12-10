const $ = s => document.querySelector(s);
const el = (tag, cls, text) => { const n = document.createElement(tag); if (cls) n.className = cls; if (text !== undefined) n.textContent = text; return n; };
const uuid = () => crypto.randomUUID();
const actorName = a => a === 'asnat' ? 'Asnat' : 'Youssef';

const CATALOG = [
  { id: 'tictactoe', name: 'Tic-Tac-Toe', icon: '✕○', desc: 'Quick classic 3×3 rounds.' },
  { id: 'connect4', name: 'Connect Four', icon: '◉', desc: 'Drop discs and line up four in a row.' },
  { id: 'checkers', name: 'Checkers', icon: '⛃', desc: 'American checkers with mandatory jumps & kings.' },
  { id: 'hangman', name: 'Hangman', icon: 'Aa', desc: 'Pick a secret word or category and guess together.' },
  { id: 'battleship', name: 'Battleship', icon: '⚓', desc: 'Place your 5-ship fleet and hunt on a 10×10 radar.' },
  { id: 'pool', name: '8-Ball Pool', icon: '🎱', desc: 'Authoritative physics table with cue aim & power.' },
  { id: 'drawing', name: 'Draw & Guess', icon: '🎨', desc: 'Live canvas sketching with timed word guesses.' },
];
const DRAW_COLORS = ['#263451', '#a292cf', '#cd8ca7', '#76b4ab', '#c5a576', '#8cb4d5', '#ffffff'];
const HANGMAN_CATEGORIES = ['romance', 'movies', 'animals', 'science', 'geography', 'food', 'technology', 'general'];
const REACTIONS = ['♡', '😂', '🔥', '🥹', '👏', '✨'];

let actor = 'asnat';
try {
  const storedSide = localStorage.getItem('asechka-heart-side');
  if (storedSide === 'me') actor = 'youssef';
  else if (storedSide === 'asechka') actor = 'asnat';
  const savedActor = localStorage.getItem('asechka-games-actor');
  if (savedActor === 'asnat' || savedActor === 'youssef') actor = savedActor;
} catch {}

let socket = null;
let connected = false;
let rooms = [];
let presence = { asnat: false, youssef: false };
let activeRoomId = null;
let reconnectTimer = null;
let reactionTimer = null;
let lastReactionText = '';
let checkersSelected = null;
let poolAimAngle = 0;
let poolPower = 0.55;
let poolCallPocket = 0;
let drawColor = DRAW_COLORS[0];
let drawTool = 'pen';
let drawWidth = 0.014;

const actorSelect = $('#games-actor');
if (actorSelect) {
  actorSelect.value = actor;
  actorSelect.addEventListener('change', () => {
    actor = actorSelect.value === 'youssef' ? 'youssef' : 'asnat';
    try { localStorage.setItem('asechka-games-actor', actor); } catch {}
    activeRoomId = null;
    connectSocket();
  });
}

function setConn(text) {
  const node = $('#games-connection');
  if (node) node.textContent = text;
}

function renderPresence() {
  const host = $('#games-presence');
  if (!host) return;
  host.replaceChildren();
  for (const who of ['asnat', 'youssef']) {
    const pill = el('span', 'presence-pill');
    const dot = el('span', `presence-dot${presence?.[who] ? ' is-online' : ''}`);
    pill.append(dot, document.createTextNode(`${actorName(who)} · ${presence?.[who] ? 'Online' : 'Away'}`));
    host.append(pill);
  }
}

function sendCmd(payload) {
  if (!socket || socket.readyState !== WebSocket.OPEN) {
    setConn('Reconnecting to Games Hub…');
    return false;
  }
  socket.send(JSON.stringify({ id: uuid(), ...payload }));
  return true;
}

async function connectSocket() {
  clearTimeout(reconnectTimer);
  if (socket) { try { socket.close(); } catch {} socket = null; }
  connected = false;
  setConn(`Connecting as ${actorName(actor)}…`);
  try {
    const res = await fetch('/api/games-session', {
      method: 'POST',
      credentials: 'same-origin',
      headers: { 'Content-Type': 'application/json', Accept: 'application/json', 'X-Asechka-Games': '1' },
      body: JSON.stringify({ actor }),
    });
    const data = await res.json();
    if (!res.ok) {
      setConn(data.error || 'Games service is unavailable right now.');
      return;
    }
    const wsUrl = data.url;
    const ws = new WebSocket(wsUrl);
    socket = ws;
    ws.addEventListener('open', () => {
      ws.send(JSON.stringify({ type: 'auth', ticket: data.ticket }));
    });
    ws.addEventListener('message', event => {
      let msg;
      try { msg = JSON.parse(event.data); } catch { return; }
      if (msg.type === 'welcome') {
        connected = true;
        rooms = Array.isArray(msg.rooms) ? msg.rooms : [];
        presence = msg.presence || presence;
        setConn(`Live as ${actorName(actor)}`);
        renderPresence();
        renderRooms();
        const invite = new URLSearchParams(location.search).get('code');
        if (invite) sendCmd({ type: 'join', code: invite.trim().toUpperCase() });
        if (activeRoomId) sendCmd({ type: 'sync', room: activeRoomId });
        renderStage();
      } else if (msg.type === 'rooms') {
        rooms = Array.isArray(msg.rooms) ? msg.rooms : rooms;
        if (msg.presence) presence = msg.presence;
        renderPresence();
        renderRooms();
        renderStage();
      } else if (msg.type === 'room' && msg.room) {
        const idx = rooms.findIndex(r => r.id === msg.room.id);
        if (idx >= 0) rooms[idx] = msg.room;
        else rooms.unshift(msg.room);
        if (!activeRoomId || activeRoomId === msg.room.id) activeRoomId = msg.room.id;
        renderRooms();
        renderStage();
      } else if (msg.type === 'reaction') {
        lastReactionText = `${actorName(msg.actor)} reacted ${msg.emoji}`;
        clearTimeout(reactionTimer);
        reactionTimer = setTimeout(() => { lastReactionText = ''; const r = $('.games-react-toast'); if (r) r.textContent = ''; }, 3500);
        const r = $('.games-react-toast');
        if (r) r.textContent = lastReactionText;
      } else if (msg.type === 'error') {
        setConn(msg.error || 'Move could not be applied.');
      }
    });
    ws.addEventListener('close', () => {
      if (socket !== ws) return;
      connected = false;
      setConn('Disconnected · reconnecting…');
      reconnectTimer = setTimeout(connectSocket, 2500);
    });
  } catch {
    setConn('Could not reach Games Hub · retrying…');
    reconnectTimer = setTimeout(connectSocket, 3500);
  }
}

function activeRoom() {
  return rooms.find(r => r.id === activeRoomId) || null;
}

function mySeat(room) {
  return room?.players?.findIndex(p => p.actor === actor) ?? -1;
}

function renderCatalog() {
  const host = $('#games-catalog');
  if (!host) return;
  host.replaceChildren();
  for (const item of CATALOG) {
    const card = el('div', 'games-card');
    card.append(el('span', 'games-card-icon', item.icon), el('h3', '', item.name), el('p', '', item.desc));
    const btn = el('button', 'button button-primary', `Create ${item.name}`);
    btn.type = 'button';
    btn.style.minHeight = '40px';
    btn.addEventListener('click', () => sendCmd({ type: 'create', game: item.id, settings: {} }));
    card.append(btn);
    host.append(card);
  }
}

function renderHeadToHead() {
  const host = $('#games-h2h-banner');
  if (!host) return;
  let asnatWins = 0, youssefWins = 0, draws = 0;
  for (const room of rooms) {
    if (Array.isArray(room.players) && Array.isArray(room.scores) && room.players.length === 2) {
      for (let i = 0; i < 2; i++) {
        const sc = Number(room.scores[i] || 0);
        if (room.players[i]?.actor === 'asnat') asnatWins += sc;
        else if (room.players[i]?.actor === 'youssef') youssefWins += sc;
      }
    }
    if (room.status === 'finished' && (room.result === 'draw' || room.state?.winner === 'draw')) draws += 1;
  }
  let cozyStats = { memoryBest: null, quizBest: null, wordleWins: 0 };
  try { cozyStats = { ...cozyStats, ...JSON.parse(localStorage.getItem('asechka-cozy-stats') || '{}') }; } catch {}
  const total = asnatWins + youssefWins + draws;
  if (!total && !cozyStats.memoryBest && !cozyStats.quizBest && !cozyStats.wordleWins) {
    host.hidden = true;
    return;
  }
  host.hidden = false;
  host.replaceChildren();
  const left = el('span', '', `🏆 Head-to-Head · Asnat ${asnatWins} — ${youssefWins} Youssef${draws ? ` (${draws} draws)` : ''}`);
  const extras = [];
  if (cozyStats.memoryBest) extras.push(`Memory best: ${cozyStats.memoryBest} moves`);
  if (cozyStats.quizBest !== null && cozyStats.quizBest !== undefined) extras.push(`Quiz best: ${cozyStats.quizBest}`);
  if (cozyStats.wordleWins) extras.push(`Wordle wins: ${cozyStats.wordleWins}`);
  const right = el('span', 'games-hero-sub', extras.join(' · ') || 'Every finished match updates our score');
  host.append(left, right);
}
window.addEventListener('asechka:cozy-stats', renderHeadToHead);

function renderRooms() {
  renderHeadToHead();
  const host = $('#games-rooms');
  if (!host) return;
  host.replaceChildren();
  if (!rooms.length) {
    host.append(el('p', 'games-hero-sub', 'No active rooms yet — pick any game above to start one together.'));
    return;
  }
  for (const room of rooms) {
    const info = CATALOG.find(c => c.id === room.game) || { name: room.game, icon: '✦' };
    const row = el('div', 'games-room-row');
    const meta = el('div', 'games-room-meta');
    const playersLabel = (room.players || []).map(p => `${actorName(p.actor)}${p.online ? ' ●' : ''}`).join(' vs ');
    meta.append(
      el('strong', '', `${info.icon} ${info.name} · Code ${room.code}`),
      el('span', '', `${room.status.toUpperCase()} · ${playersLabel || 'Waiting for partner'} · Score ${(room.scores || [0, 0]).join('–')}`)
    );
    const openBtn = el('button', 'button button-outline', activeRoomId === room.id ? 'Viewing' : 'Open');
    openBtn.type = 'button';
    openBtn.style.margin = '0';
    openBtn.style.minHeight = '38px';
    openBtn.addEventListener('click', () => {
      activeRoomId = room.id;
      sendCmd({ type: 'sync', room: room.id });
      renderRooms();
      renderStage();
      $('#games-stage-panel')?.scrollIntoView({ behavior: 'smooth', block: 'start' });
    });
    row.append(meta, openBtn);
    host.append(row);
  }
}

function sendMove(room, action) {
  sendCmd({ type: 'move', room: room.id, seq: room.seq, action });
}

function randomFleet() {
  const lengths = [5, 4, 3, 3, 2];
  const used = new Set();
  const ships = [];
  for (const len of lengths) {
    let placed = false;
    for (let tries = 0; tries < 200 && !placed; tries++) {
      const horiz = Math.random() < 0.5;
      const r = Math.floor(Math.random() * (horiz ? 10 : 11 - len));
      const c = Math.floor(Math.random() * (horiz ? 11 - len : 10));
      const cells = [];
      let ok = true;
      for (let i = 0; i < len; i++) {
        const idx = (horiz ? r : r + i) * 10 + (horiz ? c + i : c);
        if (used.has(idx)) { ok = false; break; }
        cells.push(idx);
      }
      if (ok) {
        cells.forEach(idx => used.add(idx));
        ships.push({ cells });
        placed = true;
      }
    }
  }
  return ships;
}

function renderStage() {
  const panel = $('#games-stage-panel');
  const host = $('#games-stage');
  const room = activeRoom();
  if (!panel || !host) return;
  if (!room) { panel.hidden = true; return; }
  panel.hidden = false;
  host.replaceChildren();

  const info = CATALOG.find(c => c.id === room.game) || { name: room.game, icon: '✦' };
  const seat = mySeat(room);
  const inRoom = seat >= 0;

  const top = el('div', 'games-stage-top');
  const left = el('div', 'games-controls');
  left.append(el('strong', '', `${info.icon} ${info.name}`), el('span', 'games-code-badge', `CODE: ${room.code}`));
  const copyBtn = el('button', 'shell-chip', 'Copy invite link');
  copyBtn.type = 'button';
  copyBtn.addEventListener('click', () => {
    navigator.clipboard?.writeText(`${location.origin}/games.html?code=${room.code}`).catch(() => {});
    copyBtn.textContent = 'Copied ♡';
    setTimeout(() => { copyBtn.textContent = 'Copy invite link'; }, 1800);
  });
  left.append(copyBtn);

  const right = el('div', 'games-controls');
  if (!inRoom && room.players.length < 2) {
    const joinBtn = el('button', 'button button-primary', 'Join match');
    joinBtn.type = 'button';
    joinBtn.addEventListener('click', () => sendCmd({ type: 'join', code: room.code }));
    right.append(joinBtn);
  }
  if (room.status === 'lobby' && inRoom) {
    const me = room.players[seat];
    const readyBtn = el('button', 'button button-outline', me.ready ? 'Unready' : 'Ready ♡');
    readyBtn.type = 'button';
    readyBtn.style.margin = '0';
    readyBtn.addEventListener('click', () => sendCmd({ type: 'ready', room: room.id, ready: !me.ready }));
    right.append(readyBtn);
    if (room.players.length === 2 && room.players.every(p => p.ready)) {
      const startBtn = el('button', 'button button-primary', 'Start game');
      startBtn.type = 'button';
      startBtn.addEventListener('click', () => sendCmd({ type: 'start', room: room.id }));
      right.append(startBtn);
    }
  }
  if (room.status === 'finished' && inRoom) {
    const rematchBtn = el('button', 'button button-primary', 'Rematch ♡');
    rematchBtn.type = 'button';
    rematchBtn.addEventListener('click', () => sendCmd({ type: 'rematch', room: room.id }));
    right.append(rematchBtn);
  }
  const closeBtn = el('button', 'shell-chip', 'Close');
  closeBtn.type = 'button';
  closeBtn.addEventListener('click', () => { activeRoomId = null; renderRooms(); renderStage(); });
  right.append(closeBtn);
  top.append(left, right);
  host.append(top);

  // Status banner
  const state = room.state;
  let bannerText = '';
  if (room.status === 'lobby') {
    const statusParts = room.players.map(p => `${actorName(p.actor)} (${p.ready ? 'Ready' : 'Not ready'})`);
    bannerText = room.players.length < 2
      ? `Waiting for partner to join with code ${room.code}… (${statusParts.join(' · ')})`
      : `Lobby: ${statusParts.join(' vs ')} — both press Ready, then Start.`;
  } else if (room.status === 'finished' || (state && state.winner !== null && state.winner !== undefined)) {
    const w = room.result !== null && room.result !== undefined ? room.result : state?.winner;
    bannerText = w === 'draw' ? 'It’s a draw! ♡' : `${actorName(room.players[w]?.actor)} wins! · Score ${(room.scores || [0, 0]).join('–')}`;
  } else if (state) {
    const turnActor = room.players[state.turn]?.actor;
    bannerText = turnActor === actor ? 'Your turn ♡' : `Waiting for ${actorName(turnActor)}…`;
  }
  host.append(el('div', 'games-banner', bannerText));

  if (room.status !== 'lobby' && state) {
    const boardWrap = el('div');
    if (room.game === 'tictactoe') renderTicTacToe(boardWrap, room, state, seat);
    else if (room.game === 'connect4') renderConnect4(boardWrap, room, state, seat);
    else if (room.game === 'checkers') renderCheckers(boardWrap, room, state, seat);
    else if (room.game === 'hangman') renderHangman(boardWrap, room, state, seat);
    else if (room.game === 'battleship') renderBattleship(boardWrap, room, state, seat);
    else if (room.game === 'pool') renderPool(boardWrap, room, state, seat);
    else if (room.game === 'drawing') renderDrawing(boardWrap, room, state, seat);
    host.append(boardWrap);
  }

  // Reactions bar
  const reactBar = el('div', 'games-reactions');
  for (const emoji of REACTIONS) {
    const rb = el('button', 'games-react-btn', emoji);
    rb.type = 'button';
    rb.addEventListener('click', () => sendCmd({ type: 'react', room: room.id, emoji }));
    reactBar.append(rb);
  }
  reactBar.append(el('span', 'games-react-toast', lastReactionText));
  host.append(reactBar);
}

function renderTicTacToe(host, room, state, seat) {
  const board = el('div', 'ttt-board');
  const winSet = new Set(state.line || []);
  const myTurn = state.winner === null && state.turn === seat;
  (state.board || []).forEach((val, idx) => {
    const cell = el('button', `ttt-cell${winSet.has(idx) ? ' is-win' : ''}`, val === 0 ? '✕' : val === 1 ? '○' : '');
    cell.type = 'button';
    cell.disabled = !myTurn || val !== null;
    cell.addEventListener('click', () => sendMove(room, { type: 'place', cell: idx }));
    board.append(cell);
  });
  host.append(board);
}

function renderConnect4(host, room, state, seat) {
  const board = el('div', 'c4-board');
  const winSet = new Set(state.line || []);
  const myTurn = state.winner === null && state.turn === seat;
  (state.board || []).forEach((val, idx) => {
    const col = idx % 7;
    const cell = el('button', `c4-cell${val === 0 ? ' p0' : val === 1 ? ' p1' : ''}${winSet.has(idx) ? ' is-win' : ''}`);
    cell.type = 'button';
    cell.disabled = !myTurn;
    cell.setAttribute('aria-label', `Column ${col + 1}`);
    cell.addEventListener('click', () => sendMove(room, { type: 'drop', column: col }));
    board.append(cell);
  });
  host.append(board);
}

function renderCheckers(host, room, state, seat) {
  const board = el('div', 'checkers-board');
  const legal = Array.isArray(state.legal) ? state.legal : [];
  const myTurn = state.winner === null && state.turn === seat;
  const targets = checkersSelected !== null ? new Set(legal.filter(m => m.from === checkersSelected).map(m => m.to)) : new Set();
  for (let i = 0; i < 64; i++) {
    const r = Math.floor(i / 8), c = i % 8;
    const isDark = (r + c) % 2 === 1;
    const sq = el('button', `checkers-sq ${isDark ? 'dark' : 'light'}${checkersSelected === i ? ' is-selected' : ''}${targets.has(i) ? ' is-target' : ''}`);
    sq.type = 'button';
    const piece = state.board?.[i];
    if (piece) {
      sq.append(el('span', `checker-piece p${piece.player}`, piece.king ? '♛' : ''));
    }
    sq.addEventListener('click', () => {
      if (!myTurn) return;
      if (targets.has(i)) {
        const from = checkersSelected;
        checkersSelected = null;
        sendMove(room, { type: 'move', from, to: i });
      } else if (piece && piece.player === seat && legal.some(m => m.from === i)) {
        checkersSelected = i;
        renderStage();
      } else {
        checkersSelected = null;
        renderStage();
      }
    });
    board.append(sq);
  }
  host.append(board);
}

function renderHangman(host, room, state, seat) {
  if (state.phase === 'choose') {
    if (state.setter !== seat) {
      host.append(el('p', 'games-hero-sub', `${actorName(room.players[state.setter]?.actor)} is picking a secret word…`));
      return;
    }
    const form = el('form', 'games-controls');
    const wordInput = el('input', 'games-input');
    wordInput.placeholder = 'Secret word or phrase';
    const catSelect = el('select', 'games-select');
    HANGMAN_CATEGORIES.forEach(c => { const o = el('option', '', c); o.value = c; catSelect.append(o); });
    const setBtn = el('button', 'button button-primary', 'Set custom word');
    setBtn.type = 'submit';
    const randBtn = el('button', 'button button-outline', 'Use server word');
    randBtn.type = 'button';
    randBtn.style.margin = '0';
    randBtn.addEventListener('click', () => sendMove(room, { type: 'category', category: catSelect.value }));
    form.addEventListener('submit', e => {
      e.preventDefault();
      if (wordInput.value.trim()) sendMove(room, { type: 'word', word: wordInput.value.trim(), category: catSelect.value });
    });
    form.append(wordInput, catSelect, setBtn, randBtn);
    host.append(form);
    return;
  }
  host.append(
    el('p', 'games-hero-sub', `Category: ${state.category || 'general'} · Mistakes left: ${state.remaining ?? 0}${state.hint ? ` · Hint: ${state.hint}` : ''}`),
    el('div', 'hangman-word', (state.pattern || '').split('').join(' '))
  );
  if (state.word) host.append(el('p', 'games-hero-sub', `Word: ${state.word}`));
  const canGuess = state.phase === 'guess' && state.setter !== seat && state.winner === null;
  if (canGuess) {
    const guessed = new Set((state.guesses || []).map(g => String(g).toUpperCase()));
    const keys = el('div', 'hangman-keys');
    for (const ch of 'ABCDEFGHIJKLMNOPQRSTUVWXYZ') {
      const btn = el('button', 'hangman-key', ch);
      btn.type = 'button';
      btn.disabled = guessed.has(ch);
      btn.addEventListener('click', () => sendMove(room, { type: 'guess', letter: ch }));
      keys.append(btn);
    }
    host.append(keys);
    const hintBtn = el('button', 'shell-chip', 'Use free hint');
    hintBtn.type = 'button';
    hintBtn.addEventListener('click', () => sendMove(room, { type: 'hint' }));
    host.append(hintBtn);
  }
}

function renderBattleship(host, room, state, seat) {
  const ownFleet = state.fleets?.[seat];
  if (state.phase === 'placement') {
    if (ownFleet && ownFleet.length) {
      host.append(el('p', 'games-hero-sub', 'Your fleet is locked in! Waiting for partner to deploy…'));
    } else {
      const deployBtn = el('button', 'button button-primary', 'Auto-deploy my 5 ships ⚓');
      deployBtn.type = 'button';
      deployBtn.addEventListener('click', () => sendMove(room, { type: 'fleet', ships: randomFleet() }));
      host.append(deployBtn);
    }
    return;
  }
  const wrap = el('div', 'fleet-wrap');
  const myShots = new Set(state.shots?.[seat] || []);
  const myHits = new Set(state.hits?.[seat] || []);
  const enemyShots = new Set(state.shots?.[1 - seat] || []);
  const enemyHits = new Set(state.hits?.[1 - seat] || []);
  const myShipCells = new Set((ownFleet || []).flatMap(s => s.cells || []));
  const myTurn = state.winner === null && state.turn === seat;

  const radarBox = el('div');
  radarBox.append(el('h3', '', 'Partner Radar (click to fire)'));
  const radar = el('div', 'fleet-grid');
  for (let i = 0; i < 100; i++) {
    const isHit = myHits.has(i);
    const isMiss = myShots.has(i) && !isHit;
    const c = el('button', `fleet-cell${isHit ? ' hit' : isMiss ? ' miss' : ''}`, isHit ? '✕' : isMiss ? '•' : '');
    c.type = 'button';
    c.disabled = !myTurn || myShots.has(i);
    c.addEventListener('click', () => sendMove(room, { type: 'fire', cell: i }));
    radar.append(c);
  }
  radarBox.append(radar);

  const ownBox = el('div');
  ownBox.append(el('h3', '', 'Your Fleet'));
  const ownGrid = el('div', 'fleet-grid');
  for (let i = 0; i < 100; i++) {
    const isHit = enemyHits.has(i);
    const isMiss = enemyShots.has(i) && !isHit;
    const isShip = myShipCells.has(i);
    const c = el('div', `fleet-cell${isHit ? ' hit' : isShip ? ' ship' : isMiss ? ' miss' : ''}`, isHit ? '✕' : isMiss ? '•' : '');
    ownGrid.append(c);
  }
  ownBox.append(ownGrid);
  wrap.append(radarBox, ownBox);
  host.append(wrap);
}

function renderPool(host, room, state, seat) {
  const canvas = el('canvas', 'pool-canvas');
  canvas.width = 1000;
  canvas.height = 500;
  const ctx = canvas.getContext('2d');
  const myTurn = state.winner === null && state.turn === seat;

  const drawTable = balls => {
    ctx.fillStyle = '#1f6f54';
    ctx.fillRect(0, 0, 1000, 500);
    const pockets = [[16, 16], [500, 12], [984, 16], [16, 484], [500, 488], [984, 484]];
    ctx.fillStyle = '#101414';
    for (const [px, py] of pockets) { ctx.beginPath(); ctx.arc(px, py, 22, 0, Math.PI * 2); ctx.fill(); }
    for (const b of balls || []) {
      if (b.pocketed) continue;
      ctx.beginPath();
      ctx.arc(b.x, b.y, 11, 0, Math.PI * 2);
      ctx.fillStyle = b.id === 0 ? '#ffffff' : b.id === 8 ? '#181a1f' : b.id < 8 ? '#e56b6f' : '#f4c95d';
      ctx.fill();
      ctx.strokeStyle = '#00000044';
      ctx.lineWidth = 1.5;
      ctx.stroke();
    }
    const cue = (balls || []).find(b => b.id === 0 && !b.pocketed);
    if (cue && myTurn && !state.ballInHand) {
      ctx.strokeStyle = '#ffffffcc';
      ctx.setLineDash([6, 6]);
      ctx.beginPath();
      ctx.moveTo(cue.x, cue.y);
      ctx.lineTo(cue.x + Math.cos(poolAimAngle) * 160, cue.y + Math.sin(poolAimAngle) * 160);
      ctx.stroke();
      ctx.setLineDash([]);
    }
  };
  drawTable(state.balls);

  canvas.addEventListener('pointerdown', e => {
    if (!myTurn) return;
    const rect = canvas.getBoundingClientRect();
    const x = ((e.clientX - rect.left) / rect.width) * 1000;
    const y = ((e.clientY - rect.top) / rect.height) * 500;
    if (state.ballInHand) {
      sendMove(room, { type: 'place', x: Math.round(x), y: Math.round(y) });
      return;
    }
    const cue = (state.balls || []).find(b => b.id === 0 && !b.pocketed);
    if (cue) {
      poolAimAngle = Math.atan2(y - cue.y, x - cue.x);
      drawTable(state.balls);
    }
  });

  const controls = el('div', 'pool-controls');
  const infoText = el('span', 'games-hero-sub', `${state.foul ? `Foul: ${state.foul} · ` : ''}${state.ballInHand ? 'Ball in hand: tap table to place cue ball.' : 'Tap table to aim cue line, then shoot.'} Group: ${state.groups?.[seat] || 'Open'}`);
  const power = el('input');
  power.type = 'range'; power.min = '0.1'; power.max = '1'; power.step = '0.05'; power.value = String(poolPower);
  power.addEventListener('input', () => { poolPower = Number(power.value); });
  const shootBtn = el('button', 'button button-primary', 'Shoot 🎱');
  shootBtn.type = 'button';
  shootBtn.disabled = !myTurn || Boolean(state.ballInHand);
  shootBtn.addEventListener('click', () => sendMove(room, { type: 'shot', angle: poolAimAngle, power: poolPower, callPocket: poolCallPocket }));
  controls.append(infoText, power, shootBtn);
  host.append(canvas, controls);
}

function renderDrawing(host, room, state, seat) {
  const isDrawer = state.drawer === seat;
  if (state.phase === 'choose') {
    if (!isDrawer) {
      host.append(el('p', 'games-hero-sub', `${actorName(room.players[state.drawer]?.actor)} is choosing a word to draw…`));
      return;
    }
    const bar = el('div', 'games-controls');
    (state.choices || []).forEach((w, idx) => {
      const btn = el('button', 'button button-primary', w);
      btn.type = 'button';
      btn.addEventListener('click', () => sendMove(room, { type: 'choose', index: idx }));
      bar.append(btn);
    });
    host.append(el('p', 'games-hero-sub', 'Choose a word to sketch:'), bar);
    return;
  }
  host.append(el('div', 'hangman-word', isDrawer && state.word ? state.word : (state.pattern || '').split('').join(' ')));
  const canvas = el('canvas', 'draw-canvas');
  canvas.width = 640;
  canvas.height = 480;
  const ctx = canvas.getContext('2d');
  const paint = strokes => {
    ctx.fillStyle = '#ffffff';
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    for (const s of strokes || []) {
      if (!s.points?.length) continue;
      ctx.strokeStyle = s.tool === 'eraser' ? '#ffffff' : s.color;
      ctx.lineWidth = Math.max(2, s.width * canvas.width);
      ctx.lineCap = 'round';
      ctx.lineJoin = 'round';
      ctx.beginPath();
      s.points.forEach(([nx, ny], idx) => {
        const px = nx * canvas.width, py = ny * canvas.height;
        if (idx === 0) ctx.moveTo(px, py); else ctx.lineTo(px, py);
      });
      ctx.stroke();
    }
  };
  paint(state.strokes);

  if (isDrawer && state.phase === 'draw') {
    let currentPoints = null;
    const pointOf = e => {
      const r = canvas.getBoundingClientRect();
      return [Math.min(1, Math.max(0, (e.clientX - r.left) / r.width)), Math.min(1, Math.max(0, (e.clientY - r.top) / r.height))];
    };
    canvas.addEventListener('pointerdown', e => { canvas.setPointerCapture(e.pointerId); currentPoints = [pointOf(e)]; });
    canvas.addEventListener('pointermove', e => {
      if (!currentPoints) return;
      if (currentPoints.length < 140) currentPoints.push(pointOf(e));
      paint([...(state.strokes || []), { tool: drawTool, color: drawColor, width: drawWidth, points: currentPoints }]);
    });
    const finish = () => {
      if (!currentPoints) return;
      const pts = currentPoints; currentPoints = null;
      sendMove(room, { type: 'stroke', tool: drawTool, color: drawColor, width: drawWidth, points: pts });
    };
    canvas.addEventListener('pointerup', finish);
    canvas.addEventListener('pointercancel', finish);

    const tools = el('div', 'draw-toolbar');
    for (const c of DRAW_COLORS) {
      const sw = el('button', `draw-swatch${drawColor === c && drawTool === 'pen' ? ' is-active' : ''}`);
      sw.type = 'button'; sw.style.background = c;
      sw.addEventListener('click', () => { drawColor = c; drawTool = 'pen'; renderStage(); });
      tools.append(sw);
    }
    const eraser = el('button', 'shell-chip', drawTool === 'eraser' ? 'Eraser (on)' : 'Eraser');
    eraser.type = 'button'; eraser.addEventListener('click', () => { drawTool = drawTool === 'eraser' ? 'pen' : 'eraser'; renderStage(); });
    const undo = el('button', 'shell-chip', 'Undo');
    undo.type = 'button'; undo.addEventListener('click', () => sendMove(room, { type: 'undo' }));
    const clear = el('button', 'shell-chip', 'Clear');
    clear.type = 'button'; clear.addEventListener('click', () => sendMove(room, { type: 'clear' }));
    tools.append(eraser, undo, clear);
    host.append(canvas, tools);
  } else {
    host.append(canvas);
  }

  const chatWrap = el('div', 'draw-chat');
  const log = el('div', 'draw-chat-log');
  for (const item of state.chat || []) {
    log.append(el('div', '', `${actorName(room.players[item.player]?.actor)}: ${item.text}${item.kind === 'close' ? ' (close!)' : ''}`));
  }
  chatWrap.append(log);
  if (!isDrawer && state.phase === 'draw') {
    const form = el('form', 'draw-chat-form');
    const input = el('input', 'games-input');
    input.placeholder = 'Type your guess…'; input.maxLength = 80;
    const btn = el('button', 'button button-primary', 'Guess'); btn.type = 'submit';
    form.addEventListener('submit', e => {
      e.preventDefault();
      if (input.value.trim()) { sendMove(room, { type: 'guess', text: input.value.trim() }); input.value = ''; }
    });
    form.append(input, btn);
    chatWrap.append(form);
  }
  host.append(chatWrap);
}

$('#games-join-form')?.addEventListener('submit', e => {
  e.preventDefault();
  const code = $('#games-join-code')?.value.trim().toUpperCase();
  if (code) sendCmd({ type: 'join', code });
});
$('#games-refresh')?.addEventListener('click', () => sendCmd({ type: 'list' }));

renderCatalog();
renderPresence();
connectSocket();
