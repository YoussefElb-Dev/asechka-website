import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { existsSync } from 'node:fs';
import { createRequire } from 'node:module';

const asset = path => readFile(new URL('../dist/' + path, import.meta.url));
test('primary collection navigation names Photos consistently and includes Words', async () => {
  for (const page of ['index', 'pictures', 'quotes', 'games', 'journal', 'together', 'translation', 'music', 'us']) {
    const html = (await asset(`${page}.html`)).toString();
    const nav = html.match(/<nav\b[^>]*>([\s\S]+?)<\/nav>/)[1];
    for (const [route, title] of [['pictures', 'Photos'], ['translation', 'Words'], ['together', 'Our days']]) {
      const links = [...nav.matchAll(new RegExp(`<a [^>]*href="/${route}.html"[^>]*>([^<]+)`, 'g'))];
      assert.deepEqual(links.map(match => match[1]), [title], page);
    }
  }
});

// Set ASECHKA_PLAYWRIGHT_CORE to a local playwright-core directory for the interactive suite.
// Every request is fulfilled in memory or aborted; no server, saved collections or network access.
const pw = process.env.ASECHKA_PLAYWRIGHT_CORE;
let browser;
before(async () => {
  if (!pw) return;
  const executablePath = [process.env.CHROME_PATH, 'C:/Program Files/Google/Chrome/Application/chrome.exe',
    'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe', '/usr/bin/chromium'].find(p => p && existsSync(p));
  browser = await createRequire(import.meta.url)(pw).chromium.launch({ executablePath, headless: true,
    args: ['--disable-background-networking', '--disable-sync', '--disable-component-update', '--no-first-run',
      '--host-resolver-rules=MAP * ~NOTFOUND', '--use-fake-device-for-media-stream', '--use-fake-ui-for-media-stream'] });
});
after(async () => browser?.close());
const origin = 'https://asechka.test';
const fixture = () => ({
  together: { version: 1, writable: true, bucketList: [], hearts: {}, messages: [], voiceNotes: [], dateIdeas: [],
    dailyPrompt: { day: '2026-11-21', prompt: 'Morning or evening?', answers: {}, history: [] },
    monthlyRecap: { month: '2026-11', label: 'November' } },
  memories: { version: 1, quotes: [], photos: [], writable: true },
  music: { version: 1, tracks: [], writable: true },
  journal: { version: 1, jokes: [], writable: true },
  keepsakes: { version: 1, letters: [], littleThings: [], writable: true },
  camera: { version: 1, rolls: [], writable: true }, location: { people: [] },
});
function interactive(name, fn) {
  if (!pw) return;
  test(name, async t => {
    const context = await browser.newContext({ viewport: { width: 390, height: 844 }, serviceWorkers: 'block', reducedMotion: 'reduce' });
    const data = fixture(), errors = [], posts = [];
    await context.routeWebSocket('**/*', ws => ws.close());
    await context.route('**/*', async route => {
      const req = route.request(), url = new URL(req.url()), path = url.pathname;
      if (url.origin !== origin) return route.abort();
      if (path.startsWith('/api/')) {
        const body = req.method() === 'POST' ? req.postDataJSON() : null;
        if (body) posts.push(body);
        const entry = data[path.slice(5)];
        const json = typeof entry === 'function' ? await entry(body, url) : entry;
        return route.fulfill({ status: json?.error ? 503 : json ? 200 : 404, json: json ?? {} });
      }
      if (!/^\/(vendor\/)?[\w-]+\.(html|css|js)$/.test(path)) return route.abort();
      const contentType = { html: 'text/html; charset=utf-8', js: 'text/javascript', css: 'text/css' }[path.split('.').pop()];
      return route.fulfill({ body: await asset(path.slice(1)), contentType });
    });
    const page = await context.newPage();
    page.setDefaultTimeout(2400);
    page.on('pageerror', e => errors.push(e.message));
    await page.addInitScript(() => localStorage.setItem('asechka-heart-side', 'me'));
    const go = path => page.goto(origin + '/' + path);
    t.after(async () => {
      if (process.env.ASECHKA_QA_DIR) await page.screenshot({ path: `${process.env.ASECHKA_QA_DIR}/${name.split(' ')[0]}.png` });
      await context.close();
      assert.deepEqual(errors, []);
    });
    await fn({ page, go, data, posts, context });
  });
}

interactive('Home prioritizes the heart and question, preserving digest dismissal only for the same update', async ({ page, go, data }) => {
  const message = { id: 'a', from: 'asnat', to: 'youssef', mode: 'jar', day: '2026-11-21', text: 'A test' };
  data.together.messages = [message];
  await go('index.html');
  const digest = page.locator('[data-digest-banner]');
  await digest.waitFor();
  for (const selector of ['[data-send-heart]', '[data-prompt-question]']) {
    const box = await page.locator(selector).boundingBox();
    assert.ok(box.y + box.height < 844, `${selector}: ${box.y}`);
  }
  assert.equal(await page.locator('[data-monthly-recap]').isVisible(), false);
  await digest.getByRole('button', { name: /Caught up/ }).click();
  await page.reload();
  await page.locator('[data-send-heart]:enabled').waitFor();
  assert.equal(await digest.isVisible(), false);
  data.together.messages = [{ ...message, id: 'b' }];
  await page.reload();
  await digest.waitFor();
});

interactive('Search selects the correct result with duplicate titles, supports Back and restores focus', async ({ page, go, data }) => {
  data.journal.jokes = ['one', 'two'].map((id, i) => ({ id, revision: id, title: 'Same', meaning: `Bird number ${i}`, story: '', createdAt: `2026-04-0${i+1}T00:00:00Z` }));
  await go('index.html');
  const open = page.locator('[data-global-search]');
  await open.click();
  const search = page.locator('.asechka-search-input');
  await search.fill('bird number 0');
  const link = page.locator('.asechka-search-item');
  await link.waitFor();
  assert.match(await link.innerText(), /2026-04-01/);
  await search.press('ArrowDown');
  assert.ok(await link.evaluate(el => el === document.activeElement));
  await page.keyboard.press('Enter');
  await page.waitForURL('**/journal.html?*');
  await page.locator('.journal-card:focus').waitFor();
  assert.match(await page.locator('.journal-card:focus').innerText(), /Bird number 0/);
  await page.goBack();
  await search.waitFor();
  assert.equal(await search.inputValue(), 'bird number 0');
  await page.getByRole('button', { name: 'Close', exact: true }).click();
  assert.ok(await open.evaluate(el => el === document.activeElement));
});

interactive('Keepsakes searches letter text and opens the selected little thing without leaking content into links', async ({ page, go, data }) => {
  data.keepsakes = { version: 1, since: { startedAt: '2025-10-10T15:00:00Z', timeZone: 'America/New_York' },
    letters: [{ id: 'l', revision: 'r', title: 'It rains', text: 'Violet cloud' }],
    things: [{ id: 't1', revision: 'r', text: 'Bluebell' }, { id: 't2', revision: 'r', text: 'Violet flower' }] };
  data.together.messages = [{ id: 's', text: 'Violet secret', mode: 'once' }];
  data.camera = { error: 'Not available' };
  await go('quotes.html');
  await page.keyboard.press('Control+k');
  await page.locator('.asechka-search-input').fill('violet');
  const link = page.locator('.asechka-search-item');
  await page.getByText(/unavailable.*camera|camera.*unavailable/i).first().waitFor();
  assert.equal(await link.count(), 2);
  assert.ok(!(await link.evaluateAll(links => links.map(a => a.href).join())).toLowerCase().includes('violet'));
  await link.filter({hasText: 'Violet flower'}).click();
  await page.locator('[data-thing-text]:focus').waitFor();
  assert.equal(await page.locator('[data-thing-text]').innerText(), 'Violet flower');
});

interactive('Destinations open exact records across supported collections, including a developed roll, archive and Jar', async ({ page, go, data }) => {
  const track = { id: 't', title: 'Demo', artist: 'Local', rank: 3, album: 'Blue', note: '', trackId: 25, artworkUrl: '', trackUrl: 'https://music.apple.com/example' };
  data.music.tracks = [track];
  data.music.moment = { ...track, id: 'm', note: 'Now' };
  data.memories.quotes = [{ id: 'q', text: 'A light' }];
  data.together.bucketList = [{ id: 'b', title: 'First' }];
  data.together.dateIdeas = [{ id: 'd', title: 'Date', category: 'food' }];
  data.together.messages = [{ id: 'j', mode: 'jar', text: 'Hello', from: 'asnat', to: 'youssef' }];
  data.together.voiceNotes = [{ id: 'v', durationSec: 4, from: 'asnat', to: 'youssef' }];
  data.together.dailyPrompt.history = [{ day: '2026-01-02', prompt: 'When?', asnat: 'Now', youssef: 'Soon' }];
  data.camera.rolls = [{ id: 'r', shots: [{id: 'shot'}], title: 'Film', developedAt: '2026-02-01' }];
  for (const [path, key, selector] of [
    ['quotes', 'quote:q', '.quote-item'], ['music', 'track:t', '.ranked-slot'], ['music', 'moment:m', '[data-search-hit]'],
    ['together', 'wish:b', '.bucket-card'], ['together', 'date:d', '.date-idea-card'], ['index', 'note:j', 'dialog[open] .jar-item'],
    ['index', 'voice:v', 'dialog[open] .voice-note-card'], ['index', 'question:2026-01-02', 'dialog[open] .prompt-history-item'],
    ['camera', 'roll:r', '.album-card'],
  ]) {
    await go(`${path}.html?highlight=${key}`);
    await page.locator(`${selector}:focus`).first().waitFor();
  }
});

test('the search index uses shipped fields, never indexes sealed items and routes by identity', async () => {
  const { buildSearchIndex } = await import('../dist/search-index.js');
  const entries = buildSearchIndex({
    keepsakes: { things: [{ id: 'a', text: 'Lilac' }], letters: [{ id: 'b', title: 'Evening', text: 'Daylight' }] },
    music: { tracks: [{ id: 'c', title: 'Bird', artist: 'Crow', album: 'Sky', note: 'Nest' }] },
    together: { messages: [{ id: 'd', mode: 'once', text: 'Secret' }] },
    camera: { rolls: [{ id: 'e', title: 'Hidden', developedAt: null }] },
    memories: { photos: [{ id: 'f', caption: 'Park', date: '2026-04-03', alt: 'Hill', src: 'file.jpg' }] },
  });
  assert.equal(entries.length, 4);
  const find = key => entries.find(e => decodeURIComponent(e.href).includes(`highlight=${key}`));
  assert.equal(find('thing:a').title, 'Lilac');
  assert.match(find('letter:b').sub, /Daylight/);
  assert.match(find('track:c').sub, /Sky.*Nest/);
  assert.match(find('photo:f').sub, /2026-04-03.*Hill/);
});
