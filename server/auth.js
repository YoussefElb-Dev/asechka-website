import { createHmac, createHash, randomBytes, timingSafeEqual } from 'node:crypto';
import { gatePage } from './gate.js';

const COOKIE = 'asechka_session';
const LIFETIME = 7 * 24 * 60 * 60;
const WIDGET_LIFETIME = 90 * 24 * 60 * 60;
export const CONTENT_SECURITY_POLICY = [
  "default-src 'self'",
  "script-src 'self' https://unpkg.com",
  "style-src 'self' 'unsafe-inline' https://fonts.googleapis.com https://unpkg.com",
  "font-src 'self' https://fonts.gstatic.com data:",
  "img-src 'self' data: blob: https://*.mzstatic.com https://*.tile.openstreetmap.org https://tile.openstreetmap.org https://unpkg.com",
  "media-src 'self' blob: https://*.apple.com https://*.mzstatic.com",
  "connect-src 'self' wss: ws: https://*.tile.openstreetmap.org",
  "frame-ancestors 'none'",
  "base-uri 'self'",
  "form-action 'self'",
  "object-src 'none'",
].join('; ');
export const privateHeaders = {
  'Cache-Control': 'private, no-store, max-age=0',
  'CDN-Cache-Control': 'no-store',
  'Vercel-CDN-Cache-Control': 'no-store',
  'X-Robots-Tag': 'noindex, nofollow, noarchive',
  'Referrer-Policy': 'same-origin',
  'X-Content-Type-Options': 'nosniff',
  'X-Frame-Options': 'DENY',
  'Strict-Transport-Security': 'max-age=63072000; includeSubDomains',
  'Permissions-Policy': 'camera=(self), geolocation=(self), microphone=(), payment=(), usb=(), interest-cohort=()',
  'Content-Security-Policy': CONTENT_SECURITY_POLICY,
};
function settings() {
  const password = process.env.SITE_PASSWORD;
  const secret = process.env.SESSION_SECRET;
  if (!password || !secret || secret.length < 32) return null;
  const asnatPassword = process.env.SITE_PASSWORD_ASNAT || '';
  const youssefPassword = process.env.SITE_PASSWORD_YOUSSEF || '';
  const keyInput = asnatPassword || youssefPassword
    ? `${secret}\0${password}\0${asnatPassword}\0${youssefPassword}`
    : `${secret}\0${password}`;
  return {
    password,
    asnatPassword,
    youssefPassword,
    key: createHash('sha256').update(keyInput).digest(),
  };
}
function signature(payload, key) { return createHmac('sha256', key).update(payload).digest('base64url'); }
function equal(a, b) {
  return timingSafeEqual(createHash('sha256').update(a).digest(), createHash('sha256').update(b).digest());
}
function widgetSigningKey(authKey) {
  return createHash('sha256').update('asechka-widget-v1\0').update(authKey).digest();
}
export function sessionToken(key, now = Date.now()) {
  const payload = `${Math.floor(now / 1000) + LIFETIME}.${randomBytes(18).toString('base64url')}`;
  return `${payload}.${signature(payload, key)}`;
}
export function parseSession(cookieHeader, key, now = Date.now()) {
  const cookie = (cookieHeader || '').split(';').map(part => part.trim()).find(part => part.startsWith(COOKIE + '='));
  if (!cookie) return null;
  const token = cookie.slice(COOKIE.length + 1);
  if (!/^\d{10}\.[\w-]{24}\.[\w-]{43}$/.test(token)) return null;
  const [expiry, nonce, signed] = token.split('.');
  const seconds = Math.floor(now / 1000);
  const expNum = Number(expiry);
  if (!(expNum > seconds && expNum <= seconds + LIFETIME)) return null;
  if (!equal(signed, signature(`${expiry}.${nonce}`, key))) return null;
  return { expiry: expNum, remaining: expNum - seconds };
}
export function validSession(cookieHeader, key, now = Date.now()) {
  return parseSession(cookieHeader, key, now) !== null;
}
export function maybeRenewSessionCookie(request, now = Date.now()) {
  const auth = settings();
  if (!auth) return null;
  const parsed = parseSession(request.headers.get('cookie'), auth.key, now);
  if (!parsed || parsed.remaining > LIFETIME / 2) return null;
  return cookieValue(sessionToken(auth.key, now), request);
}
export function widgetToken(key, actor = 'asnat', now = Date.now()) {
  const cleanActor = actor === 'youssef' ? 'youssef' : 'asnat';
  const payload = `w1.${cleanActor}.${Math.floor(now / 1000) + WIDGET_LIFETIME}.${randomBytes(16).toString('base64url')}`;
  return `${payload}.${signature(payload, widgetSigningKey(key))}`;
}
export function validWidgetToken(token, key, now = Date.now()) {
  if (typeof token !== 'string') return null;
  if (!/^w1\.(asnat|youssef)\.\d{10}\.[\w-]{22}\.[\w-]{43}$/.test(token)) return null;
  const parts = token.split('.');
  const [ver, actor, expiry, nonce, signed] = parts;
  const seconds = Math.floor(now / 1000);
  const expNum = Number(expiry);
  if (!(expNum > seconds && expNum <= seconds + WIDGET_LIFETIME)) return null;
  if (!equal(signed, signature(`${ver}.${actor}.${expiry}.${nonce}`, widgetSigningKey(key)))) return null;
  return { actor, expiry: expNum };
}
export function currentWidgetToken(actor = 'asnat', now = Date.now()) {
  const auth = settings();
  if (!auth) return null;
  return widgetToken(auth.key, actor, now);
}
export function verifyWidgetRequest(request, now = Date.now()) {
  const auth = settings();
  if (!auth) return null;
  const token = request.headers.get('x-asechka-widget-token') || '';
  if (!token) return null;
  return validWidgetToken(token, auth.key, now);
}
function cookieValue(token, request, expires = LIFETIME) {
  const secure = new URL(request.url).protocol === 'https:' || process.env.CLOUDFLARE_WORKERS || process.env.VERCEL;
  return `${COOKIE}=${token}; Path=/; HttpOnly; SameSite=Strict; Max-Age=${expires}${secure ? '; Secure' : ''}`;
}
function response(body, status = 200, extra = {}) {
  return new Response(body, { status, headers: { ...privateHeaders, ...extra } });
}
function redirect(path, extra = {}) { return response(null, 303, { Location: path, ...extra }); }

// A per-instance throttle supplements the failed-attempt delay.
// This is not a distributed rate limiter.
const attempts = new Map();
function allowedAttempt(request) {
  const ip = request.headers.get('cf-connecting-ip') || request.headers.get('x-real-ip') || request.headers.get('x-forwarded-for')?.split(',')[0] || 'local';
  const now = Date.now();
  for (const [key, entry] of attempts) if (entry.until <= now) attempts.delete(key);
  if (attempts.size > 2000) attempts.clear();
  const entry = attempts.get(ip) || { count: 0, until: now + 60_000 };
  entry.count++;
  attempts.set(ip, entry);
  return entry.count <= 10;
}
function sameOrigin(request) {
  const origin = request.headers.get('origin');
  if (request.headers.get('sec-fetch-site') === 'cross-site') return false;
  return !origin || origin === new URL(request.url).origin;
}

// Null means the request may proceed to static files. All paths are checked.
function clientIp(request) {
  return request.headers.get('cf-connecting-ip') || request.headers.get('x-real-ip') || request.headers.get('x-forwarded-for')?.split(',')[0] || 'local';
}
export async function authorize(request, options = {}) {
  let path;
  try { path = decodeURIComponent(new URL(request.url).pathname); }
  catch { return response('Bad request', 400); }
  const json = request.headers.get('accept')?.includes('application/json');
  const auth = settings();
  // The socket endpoint authenticates a scoped ticket as its first bounded frame.
  // Native clients intentionally never forward the website cookie to sockets.
  if(path==='/api/games-socket' && request.method==='GET' && request.headers.get('upgrade')?.toLowerCase()==='websocket')return null;
  const signedIn = auth && validSession(request.headers.get('cookie'), auth.key);
  if (path === '/gate.css' || path === '/gate.js' || path === '/assets/favicon.svg') return null;
  if (path === '/robots.txt') return response('User-agent: *\nDisallow: /\n', 200, { 'Content-Type': 'text/plain' });
  if (path === '/api/session' || path === '/api/logout') {
    const problem = (message, status, extra = {}) => response(json ? JSON.stringify({ error: message }) : message, status, { 'Content-Type': json ? 'application/json' : 'text/plain; charset=utf-8', ...extra });
    if (request.method !== 'POST') return problem('Method not allowed', 405, { Allow: 'POST' });
    if (!sameOrigin(request)) return problem('Forbidden', 403);
    if (path === '/api/logout') return redirect('/login', { 'Set-Cookie': cookieValue('', request, 0) });
    if (!auth) return response(json ? JSON.stringify({ error: 'Our little door isn’t ready yet. Try again soon.' }) : gatePage('login', 'Our little door isn’t ready yet. Try again soon.'), 503, { 'Content-Type': json ? 'application/json' : 'text/html; charset=utf-8' });
    let allowed;
    if (typeof options.rateLimiter === 'function') {
      try { allowed = await options.rateLimiter(`login:${clientIp(request)}`, 60, 10); }
      catch { allowed = allowedAttempt(request); }
    } else {
      allowed = allowedAttempt(request);
    }
    if (!allowed) return response(json ? JSON.stringify({ error: 'A few too many guesses. Give it a minute, love.' }) : gatePage('login', 'A few too many guesses. Give it a minute, love.'), 429, { 'Content-Type': json ? 'application/json' : 'text/html; charset=utf-8', 'Retry-After': '60' });
    if (Number(request.headers.get('content-length') || 0) > 1024) return problem('Too much data', 413);
    let input;
    try {
      const raw = await request.text();
      if (raw.length > 1024) return problem('Too much data', 413);
      input = new URLSearchParams(raw).get('password') || '';
    } catch { return problem('Bad request', 400); }
    let matched = equal(input, auth.password);
    let matchedActor = '';
    if (!matched && auth.asnatPassword && equal(input, auth.asnatPassword)) { matched = true; matchedActor = 'asnat'; }
    if (!matched && auth.youssefPassword && equal(input, auth.youssefPassword)) { matched = true; matchedActor = 'youssef'; }
    if (!matched) {
      await new Promise(resolve => setTimeout(resolve, 600));
      const error = 'Not quite, love. Try our little code again.';
      return response(json ? JSON.stringify({ error }) : gatePage('login', error), 401, { 'Content-Type': json ? 'application/json' : 'text/html; charset=utf-8' });
    }
    const cookie = cookieValue(sessionToken(auth.key), request);
    return json
      ? response(JSON.stringify({ location: '/welcome', ...(matchedActor ? { actor: matchedActor } : {}) }), 200, { 'Content-Type': 'application/json', 'Set-Cookie': cookie })
      : redirect('/welcome', { 'Set-Cookie': cookie });
  }
  if (path === '/login' || path === '/login.html') {
    if (signedIn) return redirect('/welcome');
    return response(gatePage('login'), 200, { 'Content-Type': 'text/html; charset=utf-8' });
  }
  if (!auth && ['/api/shakespeare','/api/games-session'].includes(path)) return response(JSON.stringify({ error: 'Asechka login is unavailable. Please try again later.' }), 503, { 'Content-Type': 'application/json' });
  if (!auth) return response(gatePage('login', 'Our little door isn’t ready yet. Try again soon.'), 503, { 'Content-Type': 'text/html; charset=utf-8' });
  if (!signedIn) return ['/api/vault','/api/location','/api/camera','/api/games-session','/api/shakespeare','/api/journal','/api/keepsakes','/api/memories','/api/music','/api/music-search','/api/together','/api/together-photo','/api/daily-memory','/api/translation','/api/push','/api/backup'].includes(path) ? response(JSON.stringify({ error: 'Unlock our little door again to see our memories.' }), 401, { 'Content-Type': 'application/json' }) : redirect('/login');
  if (path === '/welcome') return response(gatePage('welcome'), 200, { 'Content-Type': 'text/html; charset=utf-8' });
  const isJson = req => req.headers.get('content-type')?.split(';')[0].trim().toLowerCase() === 'application/json';
  if (path === '/api/games-session' && request.method === 'POST') {
    if (!sameOrigin(request) || request.headers.get('origin') !== new URL(request.url).origin || request.headers.get('x-asechka-games') !== '1' || !isJson(request)) return response(JSON.stringify({error:'Please connect from Asechka.'}),403,{'Content-Type':'application/json'});
    return null;
  }
  if (path === '/api/shakespeare') {
    if (request.method !== 'POST') return response(JSON.stringify({ error: 'Use POST to keep a selected quote.' }), 405, { 'Content-Type': 'application/json', Allow: 'POST' });
    if (!sameOrigin(request) || request.headers.get('origin') !== new URL(request.url).origin || request.headers.get('x-asechka-shakespeare') !== '1' || !isJson(request)) return response(JSON.stringify({ error: 'Please send this quote from Shakespeare.' }), 403, { 'Content-Type': 'application/json' });
    return null;
  }
  if (path === '/api/vault' && request.method === 'POST') {
    if (!sameOrigin(request) || request.headers.get('origin') !== new URL(request.url).origin || request.headers.get('x-asechka-vault') !== '1' || !isJson(request)) return response(JSON.stringify({error:'Please use our time vault.'}),403,{'Content-Type':'application/json'});
    return null;
  }
  if (path === '/api/location' && request.method === 'POST') {
    if (!sameOrigin(request) || request.headers.get('origin') !== new URL(request.url).origin || request.headers.get('x-asechka-location') !== '1' || !isJson(request)) return response(JSON.stringify({error:'Please share from Asechka.'}),403,{'Content-Type':'application/json'});
    return null;
  }
  if (path === '/api/camera' && request.method === 'POST') {
    if (!sameOrigin(request) || request.headers.get('origin') !== new URL(request.url).origin || request.headers.get('x-asechka-camera') !== '1' || !isJson(request)) return response(JSON.stringify({ error: 'Please use our shared camera.' }), 403, { 'Content-Type': 'application/json' });
    return null;
  }
  if (path === '/api/journal' && request.method === 'POST') {
    if (!sameOrigin(request) || request.headers.get('origin') !== new URL(request.url).origin || request.headers.get('x-asechka-journal') !== '1' || !isJson(request)) return response(JSON.stringify({ error: 'Please save our little book from the website.' }), 403, { 'Content-Type': 'application/json' });
    return null;
  }
  if (path === '/api/keepsakes' && request.method === 'POST') {
    if (!sameOrigin(request) || request.headers.get('origin') !== new URL(request.url).origin || request.headers.get('x-asechka-keepsakes') !== '1' || !isJson(request)) return response(JSON.stringify({ error: 'Please save our little notes from the website.' }), 403, { 'Content-Type': 'application/json' });
    return null;
  }
  if (path === '/api/memories' && request.method === 'POST') {
    if (!sameOrigin(request) || request.headers.get('origin') !== new URL(request.url).origin || request.headers.get('x-asechka-memories') !== '1' || !isJson(request)) return response(JSON.stringify({ error: 'Please save memories from our website or app.' }), 403, { 'Content-Type': 'application/json' });
    return null;
  }
  if (path === '/api/music' && request.method === 'POST') {
    if (!sameOrigin(request) || request.headers.get('origin') !== new URL(request.url).origin || request.headers.get('x-asechka-music') !== '1' || !isJson(request)) return response(JSON.stringify({ error: 'Please choose our songs from the music page.' }), 403, { 'Content-Type': 'application/json' });
    return null;
  }
  if (path === '/api/together' && request.method === 'POST') {
    if (!sameOrigin(request) || request.headers.get('origin') !== new URL(request.url).origin || request.headers.get('x-asechka-together') !== '1' || !isJson(request)) return response(JSON.stringify({ error: 'Please save our little plans from the website.' }), 403, { 'Content-Type': 'application/json' });
    return null;
  }
  if (path === '/api/translation' && request.method === 'POST') {
    if (!sameOrigin(request) || request.headers.get('origin') !== new URL(request.url).origin || request.headers.get('x-asechka-translation') !== '1' || !isJson(request)) return response(JSON.stringify({ error: 'Please translate our words from the website.' }), 403, { 'Content-Type': 'application/json' });
    return null;
  }
  if (path === '/api/push' && request.method === 'POST') {
    if (!sameOrigin(request) || request.headers.get('origin') !== new URL(request.url).origin || request.headers.get('x-asechka-push') !== '1' || !isJson(request)) return response(JSON.stringify({ error: 'Please manage notifications from Asechka.' }), 403, { 'Content-Type': 'application/json' });
    return null;
  }
  if (request.method !== 'GET' && request.method !== 'HEAD') return response('Method not allowed', 405, { Allow: 'GET, HEAD' });
  return null;
}
