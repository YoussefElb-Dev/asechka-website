import { createCipheriv, createDecipheriv, createHash, randomBytes } from 'node:crypto';
import { deriveDomainKeys } from './crypto-keys.js';
import { logInfo, logWarn } from './logger.js';

const SUBS_KEY = 'asechka:push:v1:subs';
const DEVICES_KEY = 'asechka:push:v1:devices';
const AAD = Buffer.from('ASECHKA-PUSH-V1');
const encoder = new TextEncoder();

function b64u(input) {
  const buf = input instanceof Uint8Array ? Buffer.from(input) : Buffer.from(input, 'utf8');
  return buf.toString('base64url');
}

function fromB64u(str) {
  return new Uint8Array(Buffer.from(String(str || ''), 'base64url'));
}

function concatBytes(...arrays) {
  const total = arrays.reduce((sum, a) => sum + a.length, 0);
  const out = new Uint8Array(total);
  let offset = 0;
  for (const a of arrays) { out.set(a, offset); offset += a.length; }
  return out;
}

async function hkdf(salt, ikm, info, length) {
  const key = await crypto.subtle.importKey('raw', salt.length ? salt : new Uint8Array(32), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const prk = new Uint8Array(await crypto.subtle.sign('HMAC', key, ikm));
  const prkKey = await crypto.subtle.importKey('raw', prk, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const t1 = new Uint8Array(await crypto.subtle.sign('HMAC', prkKey, concatBytes(info, new Uint8Array([1]))));
  return t1.slice(0, length);
}

/**
 * Builds a RFC 8292 VAPID ES256 JWT using native Web Crypto (zero external packages, $0).
 * Accepts either a raw 32-byte base64url private scalar 'd' (paired with 65-byte uncompressed
 * base64url VAPID_PUBLIC_KEY) or a PKCS8 base64/base64url private key.
 */
export async function signVapidJwt({ audience, subject, publicKey, privateKey, now = Date.now() }) {
  if (!publicKey || !privateKey) throw new Error('VAPID keys not configured');
  const pubBytes = fromB64u(publicKey);
  const privBytes = fromB64u(privateKey);
  let cryptoKey;
  if (privBytes.length === 32 && pubBytes.length === 65 && pubBytes[0] === 0x04) {
    const x = b64u(pubBytes.slice(1, 33));
    const y = b64u(pubBytes.slice(33, 65));
    cryptoKey = await crypto.subtle.importKey(
      'jwk',
      { kty: 'EC', crv: 'P-256', x, y, d: b64u(privBytes), ext: false },
      { name: 'ECDSA', namedCurve: 'P-256' },
      false,
      ['sign']
    );
  } else {
    cryptoKey = await crypto.subtle.importKey(
      'pkcs8',
      privBytes,
      { name: 'ECDSA', namedCurve: 'P-256' },
      false,
      ['sign']
    );
  }
  const header = b64u(JSON.stringify({ typ: 'JWT', alg: 'ES256' }));
  const exp = Math.floor(now / 1000) + 12 * 3600;
  const payload = b64u(JSON.stringify({ aud: audience, exp, sub: subject || 'mailto:love@asechka.app' }));
  const signingInput = `${header}.${payload}`;
  const sig = new Uint8Array(await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, cryptoKey, encoder.encode(signingInput)));
  return `${signingInput}.${b64u(sig)}`;
}

/**
 * RFC 8291 Web Push payload encryption (aes128gcm) using native Web Crypto.
 */
export async function encryptWebPushPayload(plaintext, p256dhB64u, authB64u) {
  const userPublic = fromB64u(p256dhB64u);
  const userAuth = fromB64u(authB64u);
  if (userPublic.length !== 65 || userAuth.length !== 16) throw new Error('Invalid subscription keys');

  const serverKeys = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, true, ['deriveBits']);
  const serverPublic = new Uint8Array(await crypto.subtle.exportKey('raw', serverKeys.publicKey));
  const receiverKey = await crypto.subtle.importKey('raw', userPublic, { name: 'ECDH', namedCurve: 'P-256' }, false, []);
  const sharedSecret = new Uint8Array(await crypto.subtle.deriveBits({ name: 'ECDH', public: receiverKey }, serverKeys.privateKey, 256));

  const keyInfo = concatBytes(encoder.encode('WebPush: info\0'), userPublic, serverPublic);
  const ikm = await hkdf(userAuth, sharedSecret, keyInfo, 32);
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const cek = await hkdf(salt, ikm, encoder.encode('Content-Encoding: aes128gcm\0'), 16);
  const nonce = await hkdf(salt, ikm, encoder.encode('Content-Encoding: nonce\0'), 12);

  const aesKey = await crypto.subtle.importKey('raw', cek, { name: 'AES-GCM' }, false, ['encrypt']);
  const padded = concatBytes(encoder.encode(plaintext), new Uint8Array([2])); // final record delimiter 0x02
  const ciphertext = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv: nonce }, aesKey, padded));

  // RFC 8188 header: 16-byte salt | 4-byte rs (4096) | 1-byte idlen (65) | 65-byte serverPublic
  const header = new Uint8Array(16 + 4 + 1 + serverPublic.length);
  header.set(salt, 0);
  new DataView(header.buffer).setUint32(16, 4096, false);
  header[20] = serverPublic.length;
  header.set(serverPublic, 21);
  return concatBytes(header, ciphertext);
}

export function validateSubscription(sub) {
  if (!sub || typeof sub.endpoint !== 'string') return null;
  let parsed;
  try { parsed = new URL(sub.endpoint); } catch { return null; }
  if (parsed.protocol !== 'https:' || sub.endpoint.length > 1000) return null;
  const p256dh = sub.keys?.p256dh;
  const auth = sub.keys?.auth;
  if (typeof p256dh !== 'string' || typeof auth !== 'string') return null;
  if (fromB64u(p256dh).length !== 65 || fromB64u(auth).length !== 16) return null;
  return {
    id: createHash('sha256').update(sub.endpoint).digest('base64url').slice(0, 24),
    endpoint: sub.endpoint,
    keys: { p256dh, auth },
  };
}

export class PushService {
  constructor({
    kv = null,
    secret = () => process.env.SESSION_SECRET,
    vapidPublicKey = () => process.env.VAPID_PUBLIC_KEY || '',
    vapidPrivateKey = () => process.env.VAPID_PRIVATE_KEY || '',
    vapidSubject = () => process.env.VAPID_SUBJECT || 'mailto:love@asechka.app',
    fetcher = fetch,
    now = () => Date.now(),
  } = {}) {
    Object.assign(this, { kv, secret, vapidPublicKey, vapidPrivateKey, vapidSubject, fetcher, now });
    this._memSubs = new Map();
    this._memDevices = new Map();
  }

  get configured() {
    return Boolean(this.vapidPublicKey() && this.vapidPrivateKey());
  }

  _seal(obj) {
    const raw = JSON.stringify(obj);
    const keys = deriveDomainKeys('asechka-push-v1', typeof this.secret === 'function' ? this.secret() : this.secret);
    if (!keys.length) return 'plain:' + raw;
    const iv = randomBytes(12);
    const cipher = createCipheriv('aes-256-gcm', keys[0], iv);
    cipher.setAAD(AAD);
    const enc = Buffer.concat([cipher.update(raw, 'utf8'), cipher.final()]);
    return 'enc:' + Buffer.concat([iv, cipher.getAuthTag(), enc]).toString('base64');
  }

  _open(stored) {
    if (!stored || typeof stored !== 'string') return null;
    if (stored.startsWith('plain:')) return JSON.parse(stored.slice(6));
    if (!stored.startsWith('enc:')) return null;
    const keys = deriveDomainKeys('asechka-push-v1', typeof this.secret === 'function' ? this.secret() : this.secret);
    const buf = Buffer.from(stored.slice(4), 'base64');
    for (const k of keys) {
      try {
        const decipher = createDecipheriv('aes-256-gcm', k, buf.subarray(0, 12));
        decipher.setAAD(AAD);
        decipher.setAuthTag(buf.subarray(12, 28));
        return JSON.parse(Buffer.concat([decipher.update(buf.subarray(28)), decipher.final()]).toString('utf8'));
      } catch {}
    }
    return null;
  }

  async _readSubs() {
    if (!this.kv) return [...this._memSubs.values()];
    const raw = await this.kv.get(SUBS_KEY);
    const parsed = this._open(raw);
    return Array.isArray(parsed) ? parsed : [];
  }

  async _writeSubs(list) {
    const trimmed = list.slice(-24);
    if (!this.kv) {
      this._memSubs = new Map(trimmed.map(s => [s.id, s]));
      return;
    }
    await this.kv.set(SUBS_KEY, this._seal(trimmed));
  }

  async _readDevices() {
    if (!this.kv) return [...this._memDevices.values()];
    const raw = await this.kv.get(DEVICES_KEY);
    const parsed = this._open(raw);
    return Array.isArray(parsed) ? parsed : [];
  }

  async _writeDevices(list) {
    const trimmed = list.slice(-24);
    if (!this.kv) {
      this._memDevices = new Map(trimmed.map(d => [d.id, d]));
      return;
    }
    await this.kv.set(DEVICES_KEY, this._seal(trimmed));
  }

  async status(actor = '') {
    const subs = await this._readSubs();
    const devices = await this._readDevices();
    return {
      enabled: this.configured,
      vapidPublicKey: this.vapidPublicKey() || '',
      subscriptions: actor ? subs.filter(s => s.actor === actor).length : subs.length,
      devices: actor ? devices.filter(d => d.actor === actor).length : devices.length,
    };
  }

  async subscribe(actor, rawSubscription) {
    const cleanActor = actor === 'asnat' ? 'asnat' : 'youssef';
    const valid = validateSubscription(rawSubscription);
    if (!valid) throw new Error('Invalid push subscription.');
    const subs = (await this._readSubs()).filter(s => s.id !== valid.id);
    subs.push({ ...valid, actor: cleanActor, updatedAt: new Date(this.now()).toISOString() });
    await this._writeSubs(subs);
    return { ok: true, id: valid.id, count: subs.length };
  }

  async unsubscribe(endpoint) {
    if (typeof endpoint !== 'string' || !endpoint) return { ok: true };
    const id = createHash('sha256').update(endpoint).digest('base64url').slice(0, 24);
    const subs = (await this._readSubs()).filter(s => s.id !== id && s.endpoint !== endpoint);
    await this._writeSubs(subs);
    return { ok: true, count: subs.length };
  }

  async registerDevice(actor, platform, token) {
    const cleanActor = actor === 'asnat' ? 'asnat' : 'youssef';
    if (!['android', 'ios'].includes(platform) || typeof token !== 'string' || token.length < 16 || token.length > 512) {
      throw new Error('Invalid device token.');
    }
    const id = createHash('sha256').update(`${platform}:${token}`).digest('base64url').slice(0, 24);
    const list = (await this._readDevices()).filter(d => d.id !== id);
    list.push({ id, actor: cleanActor, platform, token, updatedAt: new Date(this.now()).toISOString() });
    await this._writeDevices(list);
    return { ok: true, id, count: list.length };
  }

  async notifyPartner({ fromActor, title, body, url = '/', tag = 'asechka' }) {
    if (!this.configured) return { sent: 0, skipped: true };
    const targetActor = fromActor === 'asnat' ? 'youssef' : fromActor === 'youssef' ? 'asnat' : '';
    const subs = await this._readSubs();
    const targets = targetActor ? subs.filter(s => s.actor === targetActor) : subs;
    if (!targets.length) return { sent: 0 };

    const payloadJson = JSON.stringify({ title, body, url, tag, ts: this.now() });
    const staleIds = [];
    let sent = 0;
    for (const sub of targets) {
      try {
        const origin = new URL(sub.endpoint).origin;
        const jwt = await signVapidJwt({
          audience: origin,
          subject: this.vapidSubject(),
          publicKey: this.vapidPublicKey(),
          privateKey: this.vapidPrivateKey(),
          now: this.now(),
        });
        const encrypted = await encryptWebPushPayload(payloadJson, sub.keys.p256dh, sub.keys.auth);
        const res = await this.fetcher(sub.endpoint, {
          method: 'POST',
          headers: {
            Authorization: `vapid t=${jwt}, k=${this.vapidPublicKey()}`,
            'Content-Encoding': 'aes128gcm',
            'Content-Type': 'application/octet-stream',
            TTL: '86400',
            Urgency: 'normal',
          },
          body: encrypted,
          signal: AbortSignal.timeout(8000),
        });
        if (res.ok || res.status === 201 || res.status === 202) {
          sent++;
        } else if (res.status === 404 || res.status === 410) {
          staleIds.push(sub.id);
        } else {
          logWarn('push.send_failed', { status: res.status });
        }
      } catch {
        logWarn('push.send_error', {});
      }
    }
    if (staleIds.length) {
      await this._writeSubs(subs.filter(s => !staleIds.includes(s.id)));
    }
    if (sent > 0) logInfo('push.sent', { sent, pruned: staleIds.length });
    return { sent, pruned: staleIds.length };
  }
}

export function notificationForUniverseEvent({ action, actor, input = null }) {
  const sender = actor === 'asnat' ? 'Asnat' : 'Youssef';
  switch (action) {
    case 'sendHeart':
      return { title: `${sender} sent you a heart ♡`, body: 'Open Our Little Universe to feel the warmth.', url: '/#our-moment', tag: 'asechka-heart' };
    case 'sendNudge':
      return { title: `${sender} nudged you ✨`, body: input?.text || 'Thinking of you right now.', url: '/#our-moment', tag: 'asechka-nudge' };
    case 'sendMessage':
      return { title: `New note in the Love Jar from ${sender}`, body: 'A little note is waiting for you.', url: '/#love-jar-card', tag: 'asechka-note' };
    case 'sendVoiceNote':
      return { title: `${sender} sent you a voice note 🎙️`, body: input?.caption || 'Tap to listen inside our Love Jar.', url: '/#love-jar-card', tag: 'asechka-voice' };
    case 'answerPrompt':
      return { title: `${sender} answered today’s question`, body: 'Come read what they wrote.', url: '/#daily-prompt-card', tag: 'asechka-prompt' };
    case 'addCustomPrompt':
      return { title: `${sender} wrote a question for us ✨`, body: 'A custom daily question is queued up.', url: '/#daily-prompt-card', tag: 'asechka-prompt' };
    case 'setStatusNote':
      return { title: `${sender} updated their status`, body: input?.text || 'Check in on our little universe.', url: '/#our-moment', tag: 'asechka-status' };
    case 'saveDateIdea':
      return { title: `${sender} added a date night idea ✦`, body: input?.title || 'See what is on our watchlist.', url: '/together.html#date-night', tag: 'asechka-date' };
    case 'pickDateIdea':
      return { title: `${sender} spun tonight’s date wheel ✦`, body: 'Open Our Days to see what won for tonight!', url: '/together.html#date-night', tag: 'asechka-date' };
    case 'addPhoto':
      return { title: `${sender} added a new photo ♡`, body: input?.caption || 'A fresh memory just landed in Pictures.', url: '/pictures.html', tag: 'asechka-photo' };
    case 'addQuote':
      return { title: `${sender} saved a new quote ♡`, body: 'Open Quotes to read what they kept.', url: '/quotes.html', tag: 'asechka-quote' };
    case 'addComment':
      return { title: `${sender} commented on a memory`, body: 'Come see what they wrote.', url: '/pictures.html', tag: 'asechka-social' };
    case 'setReaction':
      return { title: `${sender} reacted ${input?.reaction || '♡'} to a memory`, body: 'Open Our Little Universe to see.', url: '/pictures.html', tag: 'asechka-social' };
    case 'shoot':
    case 'addShot':
      return { title: `${sender} snapped a film frame ◉`, body: 'One more secret shot on this week’s roll.', url: '/camera.html', tag: 'asechka-camera' };
    case 'develop':
      return { title: `${sender} developed our film roll ✨`, body: 'Come reveal this week’s photos together!', url: '/camera.html', tag: 'asechka-camera' };
    case 'vaultCreate':
      return { title: `${sender} sealed a Time Vault ◇`, body: 'A future capsule is waiting for both of you.', url: '/vault.html', tag: 'asechka-vault' };
    case 'vaultNote':
      return { title: `${sender} tucked a note in our Time Vault ◇`, body: 'Sealed until opening day.', url: '/vault.html', tag: 'asechka-vault' };
    case 'vaultChallenge':
      return { title: `${sender} is ready to open a Time Vault ◇`, body: 'Scan the QR together to unlock it.', url: '/vault.html', tag: 'asechka-vault' };
    case 'setMoment':
      return { title: `${sender} picked our Song of the Moment ♫`, body: input?.note || 'Come listen on Music.', url: '/music.html#song-moment', tag: 'asechka-music' };
    default:
      return null;
  }
}

export const notificationForTogetherEvent = notificationForUniverseEvent;
