import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import {existsSync} from 'node:fs';
import {createServer} from 'node:net';
import {once} from 'node:events';
import {setTimeout as pause} from 'node:timers/promises';
import {chromium} from 'playwright-core';

// Always run on a clean checkout with isolated, throwaway settings.
assert(!existsSync('.env'), 'Do not run this check with a project .env');
for (const k of Object.keys(process.env)) {
  if (/TOKEN|^GAMES_|VAPID|VERCEL|REDIS|CLOUDFLARE|GEMINI|^SITE_PASSWORD|DATA_ENCRYPTION|SESSION_SECRET/i.test(k)) delete process.env[k];
}
const probe = createServer().listen(0, '127.0.0.1');
await once(probe, 'listening');
const {port} = probe.address();
await new Promise(done => probe.close(done));
const origin = `http://127.0.0.1:${port}`;
const password = randomBytes(24).toString('hex');
Object.assign(process.env, {PORT: String(port), SITE_PASSWORD: password, SESSION_SECRET: randomBytes(48).toString('hex')});
const nativeFetch = globalThis.fetch;
globalThis.fetch = (request, options) => {
  if (new URL(request.url || request).origin !== origin) return Promise.reject(new Error('Offline fixture'));
  return nativeFetch(request, {...options,redirect:'manual'});
};
let browser;
const failures = [];
const pages = ['/', '/camera.html', '/games.html', '/journal.html', '/music.html', '/pictures.html', '/quotes.html', '/together.html', '/translation.html', '/us.html', '/vault.html'];
const widths = [320,375,390,430,768,1366];
try {
  await import('../serve.mjs');
  await pause(200);
  const exe = [process.env.ASECHKA_CHROME, 'C:/Program Files/Google/Chrome/Application/chrome.exe','C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe','/usr/bin/google-chrome','/usr/bin/chromium'].find(x => x && existsSync(x));
  browser = await chromium.launch({executablePath:exe,headless:true,args:['--disable-background-networking','--disable-sync','--no-first-run','--host-resolver-rules=MAP * ~NOTFOUND,EXCLUDE 127.0.0.1']});
  const context = await browser.newContext({viewport:{width:390,height:844}, reducedMotion:'reduce',serviceWorkers:'block'});
  await context.route('**/*',route => {
    const r=route.request(), url=new URL(r.url());
    if (url.origin !== origin || !['GET','HEAD'].includes(r.method())) return route.abort();
    return route.continue();
  });
  await context.routeWebSocket('**/*', socket => socket.close());
  const page = await context.newPage();
  page.setDefaultTimeout(2300);
  let current = '/login';
  page.on('pageerror', err => failures.push([current,err.name,err.stack?.match(/[\w-]+\.js:\d+:\d+/)?.[0]]));
  await page.goto(origin+'/login',{waitUntil:'domcontentloaded'});
  assert.equal(await page.locator('input[type=password]').count(),1);
  const login=await context.request.post(origin+'/api/session',{headers:{origin,accept:'application/json'},form:{password},maxRedirects:0});
  assert.equal(login.status(),200,'Temporary local sign-in');
  for (const path of pages) {
    current=path;
    const res=await page.goto(origin+path,{waitUntil:'domcontentloaded'});
    assert.equal(res.status(),200,path);
    assert.equal(new URL(page.url()).pathname,path);
    await page.waitForTimeout(230);
    for (const width of widths) {
      await page.setViewportSize({width,height:844});
      await page.waitForTimeout(80);
      const delta=await page.evaluate(()=>document.documentElement.scrollWidth - innerWidth);
      if (delta>1) failures.push([path,'horizontal-overflow',width,delta]);
    }
    if (path==='/') {
      const motion=page.locator('#motion-toggle');
      const opener=page.locator('[data-open-letter]').first();
      const dialog=page.locator('#letter-dialog');
      for(const day of ['2026-10-12T00:00:00Z','2026-12-18T00:00:00Z']) {
        await page.clock.setFixedTime(new Date(day));
        await page.reload({waitUntil:'domcontentloaded'});
        await opener.click();
        if (!await dialog.isVisible()) failures.push([path,day,'letter did not open']);
        else {
          await page.keyboard.press('Escape');
          await dialog.waitFor({state:'hidden'});
          if(!await opener.evaluate(el=>el===document.activeElement)) failures.push([path,day,'focus not restored']);
        }
        const before=await motion.getAttribute('aria-pressed');
        await motion.click();
        if(before===await motion.getAttribute('aria-pressed'))failures.push([path,day,'motion did not change']);
        await page.keyboard.press('Control+k');
        if(!await page.locator('dialog[open], [role=dialog]:visible').count()) failures.push([path,day,'search did not open']);
        await page.keyboard.press('Escape');
      }
    }
  }
  console.log(JSON.stringify({pages:pages.length,widths,failures}));
  assert.equal(failures.length,0,'Browser regression');
} catch (error) {
  console.error(error.name, error.message.replaceAll(password, '[local]').split('\n')[0].slice(0,145));
  process.exitCode=1;
} finally {
  if(browser)await browser.close();
  process.exit(process.exitCode || 0);
}
