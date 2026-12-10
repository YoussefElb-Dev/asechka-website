const $ = s => document.querySelector(s);
const el = (tag, cls, text) => { const n = document.createElement(tag); if (cls) n.className = cls; if (text !== undefined) n.textContent = text; return n; };

const STATS_KEY = 'asechka-cozy-stats';
function loadStats() {
  try { return JSON.parse(localStorage.getItem(STATS_KEY) || '{}'); } catch { return {}; }
}
function saveStats(patch) {
  const next = { ...loadStats(), ...patch };
  try { localStorage.setItem(STATS_KEY, JSON.stringify(next)); } catch {}
  window.dispatchEvent(new CustomEvent('asechka:cozy-stats', { detail: next }));
  return next;
}

const FALLBACK_ICONS = ['♡', '✦', '🌙', '☕', '🎧', '📷', '💌', '🍓'];
const COUPLE_WORDS = [
  'HEART', 'SWEET', 'STARS', 'BLOOM', 'HONEY', 'SMILE', 'DREAM', 'COZYX',
  'LAUGH', 'SPARK', 'MAGIC', 'PEACH', 'LILAC', 'CLOUD', 'MUSIC', 'LIGHT',
  'CHARM', 'ANGEL', 'DANCE', 'PEACE', 'BLISS', 'ADORE', 'TRULY', 'YOURS',
].filter(w => /^[A-Z]{5}$/.test(w) && w !== 'COZYX');

let activeCozy = null;

const COZY_CATALOG = [
  { id: 'memory', icon: '🖼️', name: 'Photo Memory Match', desc: 'Flip & match pairs made from our own saved album photos.' },
  { id: 'quiz', icon: '💭', name: 'How Well Do You Know Us?', desc: 'Trivia generated from our quotes, secret vocab, prompts & songs.' },
  { id: 'wordle', icon: '🟩', name: 'Wordle Duel', desc: 'Solve today’s couple word or set a secret 5-letter word for your partner.' },
];

async function safeJson(url) {
  try {
    const r = await fetch(url, { credentials: 'same-origin', headers: { Accept: 'application/json' } });
    return r.ok ? await r.json() : null;
  } catch { return null; }
}

function shuffle(list) {
  const arr = [...list];
  for (let i = arr.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1));
    [arr[i], arr[j]] = [arr[j], arr[i]];
  }
  return arr;
}

function renderCozyCatalog() {
  const host = $('#cozy-games-catalog');
  if (!host) return;
  host.replaceChildren();
  for (const item of COZY_CATALOG) {
    const card = el('div', 'games-card');
    card.append(el('span', 'games-card-icon', item.icon), el('h3', '', item.name), el('p', '', item.desc));
    const btn = el('button', 'button button-outline', activeCozy === item.id ? 'Playing…' : `Play ${item.name}`);
    btn.type = 'button';
    btn.style.margin = '0';
    btn.style.minHeight = '40px';
    btn.addEventListener('click', () => openCozyGame(item.id));
    card.append(btn);
    host.append(card);
  }
}

async function openCozyGame(id) {
  activeCozy = id;
  renderCozyCatalog();
  const stage = $('#cozy-game-stage');
  if (!stage) return;
  stage.hidden = false;
  stage.className = 'cozy-stage';
  stage.replaceChildren(el('p', 'games-hero-sub', 'Setting up our little game…'));
  if (id === 'memory') await startPhotoMemory(stage);
  else if (id === 'quiz') await startKnowUsQuiz(stage);
  else if (id === 'wordle') startWordleDuel(stage);
  stage.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
}

function stageHeader(stage, title, onReset) {
  const top = el('div', 'games-stage-top');
  top.append(el('strong', '', title));
  const right = el('div', 'games-controls');
  if (onReset) {
    const again = el('button', 'shell-chip', 'New round');
    again.type = 'button';
    again.onclick = onReset;
    right.append(again);
  }
  const close = el('button', 'shell-chip', 'Close');
  close.type = 'button';
  close.onclick = () => { activeCozy = null; stage.hidden = true; renderCozyCatalog(); };
  right.append(close);
  top.append(right);
  stage.replaceChildren(top);
}

async function startPhotoMemory(stage) {
  const mem = await safeJson('/api/memories');
  const photos = (mem?.photos || []).filter(p => p && p.image);
  const usePhotos = photos.length >= 4;
  const pairCount = usePhotos ? Math.min(8, photos.length) : 6;
  const seeds = usePhotos
    ? shuffle(photos).slice(0, pairCount).map(p => ({ key: p.id || p.image, image: p.image, label: p.caption || 'Memory' }))
    : FALLBACK_ICONS.slice(0, pairCount).map((icon, i) => ({ key: `i${i}`, icon, label: icon }));

  const deck = shuffle([...seeds, ...seeds].map((s, idx) => ({ ...s, idx, open: false, matched: false })));
  let flipped = [], moves = 0, locked = false;

  const render = () => {
    stageHeader(stage, '🖼️ Photo Memory Match', () => startPhotoMemory(stage));
    const matchedPairs = deck.filter(c => c.matched).length / 2;
    const banner = el('div', 'games-banner', matchedPairs === pairCount
      ? `You matched all ${pairCount} pairs in ${moves} moves! ♡`
      : `Pairs found: ${matchedPairs}/${pairCount} · Moves: ${moves}${usePhotos ? ' · Using our album photos' : ''}`);
    const board = el('div', 'memory-board');
    for (const card of deck) {
      const btn = el('button', `memory-tile${card.open ? ' is-open' : ''}${card.matched ? ' is-matched' : ''}`);
      btn.type = 'button';
      btn.disabled = locked || card.open || card.matched;
      if (card.open || card.matched) {
        if (card.image) {
          const img = document.createElement('img');
          img.src = card.image;
          img.alt = card.label;
          btn.append(img);
        } else {
          btn.textContent = card.icon;
        }
      } else {
        btn.textContent = '♡';
      }
      btn.addEventListener('click', () => {
        if (locked || card.open || card.matched) return;
        card.open = true;
        flipped.push(card);
        render();
        if (flipped.length === 2) {
          moves += 1;
          const [a, b] = flipped;
          if (a.key === b.key) {
            a.matched = b.matched = true;
            flipped = [];
            if (deck.every(c => c.matched)) {
              const prev = loadStats().memoryBest;
              if (!prev || moves < prev) saveStats({ memoryBest: moves });
            }
            render();
          } else {
            locked = true;
            setTimeout(() => {
              a.open = b.open = false;
              flipped = [];
              locked = false;
              render();
            }, 680);
          }
        }
      });
      board.append(btn);
    }
    stage.append(banner, board);
  };
  render();
}

async function startKnowUsQuiz(stage) {
  const [memories, journal, together, music] = await Promise.all([
    safeJson('/api/memories'),
    safeJson('/api/journal'),
    safeJson('/api/together'),
    safeJson('/api/music'),
  ]);
  const questions = [];
  const quotes = (memories?.quotes || []).filter(q => q && (q.text || typeof q === 'string'));
  const vocab = (journal?.jokes || []).filter(j => j && (j.title || j.phrase) && j.meaning);
  const tracks = (music?.tracks || []).filter(t => t && t.title && t.artist);
  const history = (together?.dailyPrompt?.history || []).filter(h => h && h.asnat && h.youssef);

  for (const j of shuffle(vocab).slice(0, 3)) {
    const phrase = j.title || j.phrase;
    const distractors = shuffle(vocab.filter(x => x !== j).map(x => x.meaning)).slice(0, 3);
    while (distractors.length < 3) distractors.push(['A secret coffee order', 'Our rainy day nickname', 'A late-night inside joke'][distractors.length]);
    questions.push({
      q: `What does our secret vocab phrase “${phrase}” mean?`,
      answer: j.meaning,
      options: shuffle([j.meaning, ...distractors]),
    });
  }
  for (const t of shuffle(tracks).slice(0, 3)) {
    const distractors = shuffle([...new Set(tracks.filter(x => x.artist !== t.artist).map(x => x.artist))]).slice(0, 3);
    while (distractors.length < 3) distractors.push(['Laufey', 'Cigarettes After Sex', 'Frank Ocean'][distractors.length]);
    questions.push({
      q: `Who sings “${t.title}” from our shared soundtrack?`,
      answer: t.artist,
      options: shuffle([t.artist, ...distractors]),
    });
  }
  for (const h of shuffle(history).slice(0, 3)) {
    const askAsnat = Math.random() < 0.5;
    const who = askAsnat ? 'Asnat' : 'Youssef';
    const correct = askAsnat ? h.asnat : h.youssef;
    const other = askAsnat ? h.youssef : h.asnat;
    const pool = shuffle([other, 'Still thinking about it ♡', 'Save it for our next date!']).slice(0, 3);
    questions.push({
      q: `On ${h.day}, how did ${who} answer: “${h.prompt}”?`,
      answer: correct,
      options: shuffle([correct, ...pool]),
    });
  }
  for (const q of shuffle(quotes).slice(0, 2)) {
    const txt = typeof q === 'string' ? q : q.text;
    if (q.note) {
      questions.push({
        q: `Which quote had the note “${q.note}”?`,
        answer: txt.slice(0, 90),
        options: shuffle([txt.slice(0, 90), ...shuffle(quotes.filter(x => x !== q).map(x => (typeof x === 'string' ? x : x.text).slice(0, 90))).slice(0, 3), 'A quiet moment we kept ♡'].slice(0, 4)),
      });
    }
  }
  if (!questions.length) {
    questions.push(
      { q: 'When did our little universe begin?', answer: 'October 16, 2026', options: shuffle(['October 16, 2026', 'October 12, 2026', 'November 1, 2026', 'September 16, 2026']) },
      { q: 'How many frames fill our shared disposable camera roll?', answer: '8 frames', options: shuffle(['8 frames', '12 frames', '24 frames', '6 frames']) },
      { q: 'When does a shared camera roll auto-develop?', answer: 'Sunday at 8 PM Eastern', options: shuffle(['Sunday at 8 PM Eastern', 'Friday at 9 PM Eastern', 'Monday morning', 'Midnight every night']) }
    );
  }
  const deck = shuffle(questions).slice(0, 8);
  let index = 0, score = 0, picked = null;

  const render = () => {
    stageHeader(stage, '💭 How Well Do You Know Us?', () => startKnowUsQuiz(stage));
    if (index >= deck.length) {
      const label = `${score}/${deck.length}`;
      const prev = loadStats().quizBest;
      if (!prev || score >= Number(String(prev).split('/')[0] || 0)) saveStats({ quizBest: label });
      stage.append(el('div', 'games-banner', `Finished! You scored ${score} out of ${deck.length} ♡`));
      return;
    }
    const cur = deck[index];
    stage.append(
      el('div', 'games-banner', `Question ${index + 1} of ${deck.length} · Score: ${score}`),
      el('h3', '', cur.q)
    );
    const opts = el('div', 'quiz-options');
    for (const opt of cur.options) {
      const cls = picked === null ? 'quiz-opt' : opt === cur.answer ? 'quiz-opt is-right' : opt === picked ? 'quiz-opt is-wrong' : 'quiz-opt';
      const btn = el('button', cls, opt);
      btn.type = 'button';
      btn.disabled = picked !== null;
      btn.onclick = () => {
        picked = opt;
        if (opt === cur.answer) score += 1;
        render();
      };
      opts.append(btn);
    }
    stage.append(opts);
    if (picked !== null) {
      const nextBtn = el('button', 'button button-primary', index + 1 < deck.length ? 'Next question →' : 'See final score ♡');
      nextBtn.type = 'button';
      nextBtn.style.width = 'fit-content';
      nextBtn.onclick = () => { index += 1; picked = null; render(); };
      stage.append(nextBtn);
    }
  };
  render();
}

function dailyWord() {
  const dayNum = Math.floor(Date.now() / 86400000);
  return COUPLE_WORDS[dayNum % COUPLE_WORDS.length];
}

function scoreWordle(guess, target) {
  const res = Array(5).fill('miss');
  const rem = target.split('');
  for (let i = 0; i < 5; i++) {
    if (guess[i] === target[i]) { res[i] = 'hit'; rem[i] = null; }
  }
  for (let i = 0; i < 5; i++) {
    if (res[i] !== 'miss') continue;
    const idx = rem.indexOf(guess[i]);
    if (idx >= 0) { res[i] = 'near'; rem[idx] = null; }
  }
  return res;
}

function startWordleDuel(stage, customSecret = null) {
  let secret = customSecret || dailyWord();
  let guesses = [];
  let done = false;
  let won = false;

  const render = () => {
    stageHeader(stage, '🟩 Wordle Duel', () => startWordleDuel(stage, null));
    const modeBar = el('form', 'games-controls');
    const customIn = el('input', 'games-input');
    customIn.type = 'password';
    customIn.maxLength = 5;
    customIn.placeholder = 'Secret 5-letter word…';
    const setBtn = el('button', 'shell-chip', 'Set duel word for partner');
    setBtn.type = 'submit';
    modeBar.onsubmit = e => {
      e.preventDefault();
      const w = customIn.value.trim().toUpperCase();
      if (/^[A-Z]{5}$/.test(w)) startWordleDuel(stage, w);
    };
    modeBar.append(customIn, setBtn);

    const banner = el('div', 'games-banner', done
      ? (won ? `Solved “${secret}” in ${guesses.length}/6! ♡` : `Out of tries — the word was “${secret}”.`)
      : (customSecret ? 'Custom Partner Duel · Guess their 5-letter word in 6 tries!' : 'Daily Couple Wordle · Guess today’s 5-letter word in 6 tries!'));

    const grid = el('div', 'wordle-grid');
    for (let r = 0; r < 6; r++) {
      const row = el('div', 'wordle-row');
      const g = guesses[r] || '';
      const marks = g ? scoreWordle(g, secret) : [];
      for (let c = 0; c < 5; c++) {
        row.append(el('div', `wordle-cell${marks[c] ? ' ' + marks[c] : ''}`, g[c] || ''));
      }
      grid.append(row);
    }
    stage.append(modeBar, banner, grid);

    if (!done) {
      const form = el('form', 'games-controls');
      const input = el('input', 'games-input');
      input.maxLength = 5;
      input.placeholder = 'Type 5-letter guess…';
      input.autocomplete = 'off';
      const btn = el('button', 'button button-primary', 'Guess');
      btn.type = 'submit';
      form.onsubmit = e => {
        e.preventDefault();
        const g = input.value.trim().toUpperCase();
        if (!/^[A-Z]{5}$/.test(g)) return;
        guesses.push(g);
        if (g === secret) {
          done = true; won = true;
          saveStats({ wordleWins: (loadStats().wordleWins || 0) + 1 });
        } else if (guesses.length >= 6) {
          done = true;
        }
        render();
      };
      form.append(input, btn);
      stage.append(form);
      input.focus();
    }
  };
  render();
}

renderCozyCatalog();
