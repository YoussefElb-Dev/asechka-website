import { gatePage } from './gate.js';

const COOKIE = 'asechka_session';
const LIFETIME = 7 * 24 * 60 * 60;
const encoder = new TextEncoder();

const CONTENT_SECURITY_POLICY = [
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

export const privateAssetHeaders = {
  ...privateHeaders,
  'Cache-Control': 'private, max-age=3600',
};

const CACHEABLE_ASSET = /\.(?:js|css|png|jpe?g|webp|avif|gif|svg|ico|woff2?|ttf|otf)$/i;
const PUBLIC_UNAUTH = new Set(['/gate.css', '/gate.js', '/assets/favicon.svg', '/manifest.webmanifest', '/sw.js']);

let cachedSecretId = '';
let cachedHmacKey = null;

function toBase64Url(bytes) {
  let binary = '';
  for (let i = 0; i < bytes.length; i++) binary += String.fromCharCode(bytes[i]);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
}

async function sha256(text) {
  return new Uint8Array(await crypto.subtle.digest('SHA-256', encoder.encode(text)));
}

async function equal(a, b) {
  const [ha, hb] = await Promise.all([sha256(a), sha256(b)]);
  let diff = 0;
  for (let i = 0; i < ha.length; i++) diff |= ha[i] ^ hb[i];
  return diff === 0;
}

async function settings() {
  const password = process.env.SITE_PASSWORD;
  const secret = process.env.SESSION_SECRET;
  if (!password || !secret || secret.length < 32) return null;
  const id = `${secret.length}:${secret}\0${password}`;
  if (id !== cachedSecretId || !cachedHmacKey) {
    const rawKey = await sha256(secret + '\0' + password);
    cachedHmacKey = await crypto.subtle.importKey('raw', rawKey, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
    cachedSecretId = id;
  }
  return { password, key: cachedHmacKey };
}

async function signature(payload, key) {
  const sig = await crypto.subtle.sign('HMAC', key, encoder.encode(payload));
  return toBase64Url(new Uint8Array(sig));
}

async function sessionToken(key, now = Date.now()) {
  const nonce = toBase64Url(crypto.getRandomValues(new Uint8Array(18)));
  const payload = `${Math.floor(now / 1000) + LIFETIME}.${nonce}`;
  return `${payload}.${await signature(payload, key)}`;
}

async function validSession(cookieHeader, key, now = Date.now()) {
  const cookie = (cookieHeader || '').split(';').map(part => part.trim()).find(part => part.startsWith(COOKIE + '='));
  if (!cookie) return false;
  const token = cookie.slice(COOKIE.length + 1);
  if (!/^\d{10}\.[\w-]{24}\.[\w-]{43}$/.test(token)) return false;
  const [expiry, nonce, signed] = token.split('.');
  const seconds = Math.floor(now / 1000);
  if (!(Number(expiry) > seconds && Number(expiry) <= seconds + LIFETIME)) return false;
  return equal(signed, await signature(`${expiry}.${nonce}`, key));
}

function cookieValue(token, request, expires = LIFETIME) {
  const secure = new URL(request.url).protocol === 'https:' || process.env.CLOUDFLARE_WORKERS || process.env.VERCEL;
  return `${COOKIE}=${token}; Path=/; HttpOnly; SameSite=Strict; Max-Age=${expires}${secure ? '; Secure' : ''}`;
}

function response(body, status = 200, extra = {}) {
  return new Response(body, { status, headers: { ...privateHeaders, ...extra } });
}

function redirect(path, extra = {}) {
  return response(null, 303, { Location: path, ...extra });
}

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

export function headersForNext(request) {
  try {
    const path = decodeURIComponent(new URL(request.url).pathname);
    if (!PUBLIC_UNAUTH.has(path) && CACHEABLE_ASSET.test(path)) return privateAssetHeaders;
  } catch {}
  return privateHeaders;
}

export async function edgeAuthorize(request) {
  let path;
  try { path = decodeURIComponent(new URL(request.url).pathname); }
  catch { return response('Bad request', 400); }
  const json = request.headers.get('accept')?.includes('application/json');
  const auth = await settings();
  if (path === '/api/games-socket' && request.method === 'GET' && request.headers.get('upgrade')?.toLowerCase() === 'websocket') return null;
  const signedIn = auth ? await validSession(request.headers.get('cookie'), auth.key) : false;
  if (PUBLIC_UNAUTH.has(path)) return null;
  if (path === '/robots.txt') return response('User-agent: *\nDisallow: /\n', 200, { 'Content-Type': 'text/plain' });
  if (path === '/api/session' || path === '/api/logout') {
    const problem = (message, status, extra = {}) => response(json ? JSON.stringify({ error: message }) : message, status, { 'Content-Type': json ? 'application/json' : 'text/plain; charset=utf-8', ...extra });
    if (request.method !== 'POST') return problem('Method not allowed', 405, { Allow: 'POST' });
    if (!sameOrigin(request)) return problem('Forbidden', 403);
    if (path === '/api/logout') return redirect('/login', { 'Set-Cookie': cookieValue('', request, 0) });
    if (!auth) return response(json ? JSON.stringify({ error: 'Our little door isn’t ready yet. Try again soon.' }) : gatePage('login', 'Our little door isn’t ready yet. Try again soon.'), 503, { 'Content-Type': json ? 'application/json' : 'text/html; charset=utf-8' });
    if (!allowedAttempt(request)) return response(json ? JSON.stringify({ error: 'A few too many guesses. Give it a minute, love.' }) : gatePage('login', 'A few too many guesses. Give it a minute, love.'), 429, { 'Content-Type': json ? 'application/json' : 'text/html; charset=utf-8', 'Retry-After': '60' });
    if (Number(request.headers.get('content-length') || 0) > 1024) return problem('Too much data', 413);
    let input;
    try {
      const raw = await request.text();
      if (raw.length > 1024) return problem('Too much data', 413);
      input = new URLSearchParams(raw).get('password') || '';
    } catch { return problem('Bad request', 400); }
    if (!(await equal(input, auth.password))) {
      await new Promise(resolve => setTimeout(resolve, 600));
      const error = 'Not quite, love. Try our little code again.';
      return response(json ? JSON.stringify({ error }) : gatePage('login', error), 401, { 'Content-Type': json ? 'application/json' : 'text/html; charset=utf-8' });
    }
    const cookie = cookieValue(await sessionToken(auth.key), request);
    return json ? response(JSON.stringify({ location: '/welcome' }), 200, { 'Content-Type': 'application/json', 'Set-Cookie': cookie }) : redirect('/welcome', { 'Set-Cookie': cookie });
  }
  if (path === '/login' || path === '/login.html') {
    if (signedIn) return redirect('/welcome');
    return response(gatePage('login'), 200, { 'Content-Type': 'text/html; charset=utf-8' });
  }
  if (!auth) return response(gatePage('login', 'Our little door isn’t ready yet. Try again soon.'), 503, { 'Content-Type': 'text/html; charset=utf-8' });
  if (!signedIn) return redirect('/login');
  if (path === '/welcome') return response(gatePage('welcome'), 200, { 'Content-Type': 'text/html; charset=utf-8' });
  if (request.method !== 'GET' && request.method !== 'HEAD') return response('Method not allowed', 405, { Allow: 'GET, HEAD' });
  return null;
}
