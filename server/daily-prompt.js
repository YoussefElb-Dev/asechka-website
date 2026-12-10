import { createHash } from 'node:crypto';
import { heartDay, validHeartDay } from './heart-counts.js';
import { UUID } from './daily-memory.js';

const PEOPLE = ['asnat', 'youssef'];
const HISTORY_LIMIT = 60;
const CUSTOM_QUEUE_LIMIT = 30;

export const DAILY_PROMPTS = [
  'What little moment with me made you smile recently?',
  'If we had an unplanned Sunday together tomorrow, how would it start?',
  'What is one small thing I do that always makes you feel loved?',
  'Which song instantly makes you think of us right now?',
  'What is a cozy date night you want us to have soon?',
  'What is one memory of us that you replay when you miss me?',
  'If we could teleport anywhere for dinner tonight, where are we going?',
  'What is something new you want to learn or try together this year?',
  'What did you notice about me this week that you really loved?',
  'What is your favorite time of day to talk with me?',
  'If you had to describe our vibe in three words today, what are they?',
  'What is one place you cannot wait to show me or go back to with me?',
  'What made you feel proud of yourself or of us lately?',
  'What tiny habit of mine secretly makes you laugh?',
  'If we made a movie about us, what would the opening scene be?',
  'What is one thing you are looking forward to with me this month?',
  'What comfort food should we cook or order on our next lazy night?',
  'When did you last think, I wish you were right here?',
  'What is a photo of us you would definitely frame?',
  'What kind of morning person do you want us to be on vacation?',
  'What is a compliment you have been meaning to give me?',
  'If we spent a whole day offline together, what would we do?',
  'What is something I said that stayed with you?',
  'What season feels the most like us, and why?',
  'What is one tiny adventure we can fit into a regular weeknight?',
  'What makes our conversations feel different from anyone else?',
  'What is a dream trip we should definitely put on our list?',
  'What is your favorite way for me to say goodnight?',
  'What is something silly you want to do together soon?',
  'What part of today do you want to tell me about first?',
  'What makes you feel most peaceful when we are together?',
  'If you could bottle one smell or sound from our memories, which one?',
  'What is a little ritual you want us to keep forever?',
  'What is one thing I can do this week to make your days lighter?',
  'What moment made you realize how close we are?',
  'If we hosted a two-person movie marathon tonight, what is on first?',
  'What is a small detail about how we started that you never want to forget?',
  'What are you most grateful for about us right now?',
  'What is a future ordinary day with me that you imagine sometimes?',
  'What is one question you have been wanting to ask me lately?',
  'What makes you feel instantly cheered up when we talk?',
  'If we wrote a postcard to ourselves a year from now, what would it say?',
  'What is a cozy cafe, park, or corner we should explore next?',
  'What is something we are really good at as a team?',
  'What little surprise would make your whole week?',
  'What is a laugh we shared that you still remember vividly?',
  'What is your favorite kind of message to wake up to from me?',
  'If we had a slow rainy afternoon together, how would we spend it?',
  'What is something you admire about how the other handles hard days?',
  'What is one memory we have not made yet that excites you most?',
  'What is a tiny tradition we should start for our monthly anniversaries?',
  'What is the softest or sweetest thing you felt this week?',
  'If we took a spontaneous road trip, who is DJ and where are we headed?',
  'What makes you feel truly understood by me?',
  'What is a late-night snack we should always keep around?',
  'What is one thing you want to celebrate together soon?',
  'What is a tiny photo you wish you had taken of us?',
  'What does home feel like when you picture us?',
  'What is one promise or wish you want to tuck into today?',
  'What is your favorite thing about who we are becoming together?',
  'What is a tiny detail about my voice or laugh that you love?',
  'If we opened a tiny neighborhood cafe together, what would we name it?',
  'What is one thing we used to be shy about that feels completely natural now?',
  'If you could replay one afternoon of ours in slow motion, which one?',
  'What is a skill or hobby you would love to cheer me on while I learn?',
  'What kind of weather makes you want to curl up and talk for hours?',
  'What is one inside joke of ours that will never stop being funny?',
  'If we had a secret handshake, what move would definitely be in it?',
  'What is something small in your room or bag that reminds you of me?',
  'What is a meal you would love for us to cook from scratch together?',
  'When do you feel the bravest or happiest around me?',
  'If we built a blanket fort tonight, what three things are coming inside?',
  'What is one song lyric that secretly describes us?',
  'What is a compliment you love hearing from me?',
  'If we had a free afternoon with zero chores, how would we spend it?',
  'What is one thing you want to thank me for from this past week?',
  'What book, show, or movie world would we survive best as a duo?',
  'What little habit of ours feels like pure comfort?',
  'What is a color or scent that immediately makes you think of me?',
  'If we planned a surprise day for each other, what clue would you leave?',
  'What is one boundary or promise we keep that makes us stronger?',
  'What is the funniest misunderstanding or blooper we have ever had?',
  'If we planted a garden together, what is the very first thing we grow?',
  'What is something you noticed yourself smiling about today?',
  'What is one dream for five years from now that feels warm to imagine?',
  'If we could watch the sunset anywhere in the world tonight, where?',
  'What is a tiny kindness you saw or felt lately that you want to share?',
  'What makes our quiet moments together just as good as our loud ones?',
  'If you could leave a sticky note on my mirror right now, what would it say?',
  'What is one wish you are making for the two of us this week?',
];

const cycleCache = new Map();

function cycleOrder(cycle) {
  if (cycleCache.has(cycle)) return cycleCache.get(cycle);
  const n = DAILY_PROMPTS.length;
  const order = Array.from({ length: n }, (_, i) => i);
  let digest = createHash('sha256').update(`asechka:prompt-cycle:${cycle}:0`).digest();
  let round = 0;
  let offset = 0;
  for (let i = n - 1; i > 0; i--) {
    if (offset + 4 > digest.length) {
      round += 1;
      digest = createHash('sha256').update(`asechka:prompt-cycle:${cycle}:${round}`).digest();
      offset = 0;
    }
    const r = digest.readUInt32BE(offset);
    offset += 4;
    const j = r % (i + 1);
    const tmp = order[i];
    order[i] = order[j];
    order[j] = tmp;
  }
  if (cycleCache.size > 16) cycleCache.delete(cycleCache.keys().next().value);
  cycleCache.set(cycle, order);
  return order;
}

export function promptForDay(day) {
  const parsed = Date.parse(`${day}T12:00:00Z`);
  if (!Number.isFinite(parsed)) {
    const digest = createHash('sha256').update(`asechka:prompt:${day}`).digest();
    return DAILY_PROMPTS[digest.readUInt32BE(0) % DAILY_PROMPTS.length];
  }
  const dayNumber = Math.floor(parsed / 86400000);
  const n = DAILY_PROMPTS.length;
  const cycle = Math.floor(dayNumber / n);
  const pos = ((dayNumber % n) + n) % n;
  const order = cycleOrder(cycle);
  return DAILY_PROMPTS[order[pos]];
}

export function checkedCustomPrompts(list) {
  if (list === undefined) return true;
  if (!Array.isArray(list) || list.length > 60) return false;
  const seen = new Set();
  for (const item of list) {
    if (!item || !UUID.test(item.id || '') || seen.has(item.id)) return false;
    if (!PEOPLE.includes(item.by) || typeof item.text !== 'string' || !item.text.trim() || item.text.length > 240) return false;
    if (typeof item.createdAt !== 'string' || !Number.isFinite(Date.parse(item.createdAt))) return false;
    if (item.usedDay !== null && item.usedDay !== undefined && !validHeartDay(item.usedDay)) return false;
    seen.add(item.id);
  }
  return true;
}

export function checkedPromptChange(input) {
  const fail = (message, status = 400) => { throw Object.assign(new Error(message), { status }); };
  if (!input || input.action !== 'answerPrompt' || !UUID.test(input.operationId || '') || !PEOPLE.includes(input.actor)) {
    fail('Choose your profile before answering today’s question.');
  }
  if (typeof input.text !== 'string' || !input.text.trim() || input.text.length > 400) {
    fail('Write an answer between 1 and 400 characters.');
  }
  if (input.day !== undefined && !validHeartDay(input.day)) {
    fail('Check today’s date and try again.');
  }
  return {
    action: 'answerPrompt',
    operationId: input.operationId,
    actor: input.actor,
    text: input.text.trim(),
    ...(input.day ? { day: input.day } : {}),
  };
}

export function checkedCustomPromptChange(input) {
  const fail = (message, status = 400) => { throw Object.assign(new Error(message), { status }); };
  if (!input || !['addCustomPrompt', 'removeCustomPrompt'].includes(input.action) || !UUID.test(input.operationId || '') || !PEOPLE.includes(input.actor)) {
    fail('Choose your profile before editing custom questions.');
  }
  if (input.action === 'removeCustomPrompt') {
    if (!UUID.test(input.id || '')) fail('Choose a custom question to remove.');
    return { action: 'removeCustomPrompt', operationId: input.operationId, actor: input.actor, id: input.id };
  }
  const text = typeof input.text === 'string' ? input.text.trim() : '';
  if (text.length < 3 || text.length > 240) {
    fail('Write a custom question between 3 and 240 characters.');
  }
  return {
    action: 'addCustomPrompt',
    operationId: input.operationId,
    actor: input.actor,
    text,
    forToday: Boolean(input.forToday),
  };
}

function pickQueuedCustomPrompt(data, today) {
  const queue = Array.isArray(data?.customPrompts) ? data.customPrompts : [];
  const forToday = queue.find(item => item && item.usedDay === today);
  if (forToday) return forToday;
  return queue.find(item => item && !item.usedDay) || null;
}

export function applyCustomPrompt(data, change, now = new Date()) {
  const today = heartDay(now);
  data.customPrompts = Array.isArray(data.customPrompts) ? data.customPrompts : [];
  data.dailyPrompts ||= {};
  if (change.action === 'removeCustomPrompt') {
    const idx = data.customPrompts.findIndex(item => item.id === change.id);
    if (idx === -1) return false;
    const [removed] = data.customPrompts.splice(idx, 1);
    const todayEntry = data.dailyPrompts[today];
    const hasAnswers = Boolean(todayEntry?.answers?.asnat || todayEntry?.answers?.youssef);
    if (removed?.usedDay === today && todayEntry && !hasAnswers) {
      delete data.dailyPrompts[today];
    }
    return true;
  }
  if (data.customPrompts.some(item => item.id === change.operationId)) return false;
  const pending = data.customPrompts.filter(item => !item.usedDay);
  if (pending.length >= CUSTOM_QUEUE_LIMIT) {
    throw Object.assign(new Error('Your custom question queue already has 30 questions waiting.'), { status: 400 });
  }
  const item = {
    id: change.operationId,
    text: change.text,
    by: change.actor,
    createdAt: now.toISOString(),
    usedDay: null,
  };
  const todayEntry = data.dailyPrompts[today];
  const hasAnswers = Boolean(todayEntry?.answers?.asnat || todayEntry?.answers?.youssef);
  if (change.forToday && !hasAnswers) {
    for (const prev of data.customPrompts) {
      if (prev.usedDay === today) prev.usedDay = null;
    }
    item.usedDay = today;
    data.dailyPrompts[today] = {
      prompt: item.text,
      customBy: item.by,
      customId: item.id,
      answers: {},
    };
  }
  data.customPrompts.push(item);
  if (data.customPrompts.length > 60) {
    const used = data.customPrompts.filter(p => p.usedDay && p.usedDay < today);
    if (used.length) {
      const dropId = used[0].id;
      data.customPrompts = data.customPrompts.filter(p => p.id !== dropId);
    }
  }
  return true;
}

export function applyPromptAnswer(data, change, now = new Date()) {
  const today = heartDay(now);
  const day = change.day || today;
  if (day !== today) {
    throw Object.assign(new Error('Today’s question has already rolled over. Refresh to see the new one.'), { status: 409 });
  }
  data.dailyPrompts ||= {};
  let entry = data.dailyPrompts[day];
  if (!entry) {
    const queued = pickQueuedCustomPrompt(data, day);
    if (queued) {
      queued.usedDay = day;
      entry = { prompt: queued.text, customBy: queued.by, customId: queued.id, answers: {} };
    } else {
      entry = { prompt: promptForDay(day), answers: {} };
    }
    data.dailyPrompts[day] = entry;
  }
  entry.prompt ||= promptForDay(day);
  entry.answers ||= {};
  const existing = entry.answers[change.actor];
  if (existing?.id === change.operationId) {
    if (existing.text !== change.text) {
      throw Object.assign(new Error('That answer was already saved with different text.'), { status: 409 });
    }
    return false;
  }
  entry.answers[change.actor] = {
    id: change.operationId,
    text: change.text,
    answeredAt: now.toISOString(),
  };
  // Keep the most recent 60 days bounded in storage.
  const days = Object.keys(data.dailyPrompts).sort();
  if (days.length > HISTORY_LIMIT) {
    for (const oldDay of days.slice(0, days.length - HISTORY_LIMIT)) delete data.dailyPrompts[oldDay];
  }
  return true;
}

export function publicDailyPrompt(data, now = new Date(), viewer = '') {
  const today = heartDay(now);
  const viewerActor = PEOPLE.includes(viewer) ? viewer : '';
  const entry = data?.dailyPrompts?.[today];
  const queued = !entry ? pickQueuedCustomPrompt(data, today) : null;
  const activePrompt = entry?.prompt || queued?.text || promptForDay(today);
  const customBy = entry?.customBy || queued?.by || null;
  const rawAsnat = entry?.answers?.asnat || null;
  const rawYoussef = entry?.answers?.youssef || null;
  const revealed = Boolean(rawAsnat && rawYoussef);

  const formatAnswer = (actor, raw) => {
    if (!raw) return { answered: false, answeredAt: null, text: null };
    const canRead = revealed || viewerActor === actor;
    return {
      answered: true,
      answeredAt: raw.answeredAt || null,
      text: canRead ? raw.text : null,
    };
  };

  const history = Object.entries(data?.dailyPrompts || {})
    .filter(([day, item]) => day < today && (item?.answers?.asnat?.text || item?.answers?.youssef?.text))
    .sort(([a], [b]) => b.localeCompare(a))
    .slice(0, HISTORY_LIMIT)
    .map(([day, item]) => ({
      day,
      prompt: item.prompt || promptForDay(day),
      customBy: item.customBy || null,
      asnat: item.answers?.asnat?.text || null,
      youssef: item.answers?.youssef?.text || null,
      answers: {
        asnat: item.answers?.asnat?.text || null,
        youssef: item.answers?.youssef?.text || null,
      },
    }));

  const customQueue = (Array.isArray(data?.customPrompts) ? data.customPrompts : [])
    .filter(item => item && (!item.usedDay || item.usedDay === today))
    .map(item => ({
      id: item.id,
      text: item.text,
      by: item.by,
      createdAt: item.createdAt,
      activeToday: item.usedDay === today || (queued && queued.id === item.id),
    }));

  return {
    day: today,
    prompt: activePrompt,
    customBy,
    revealed,
    answers: {
      asnat: formatAnswer('asnat', rawAsnat),
      youssef: formatAnswer('youssef', rawYoussef),
    },
    history,
    customQueue,
  };
}
