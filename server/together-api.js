import { createHash } from 'node:crypto';
import { authorize, privateHeaders } from './auth.js';
import { GitHubTogetherStore, TogetherError } from './together-store.js';
import { publicTogether } from './heart-counts.js';

const store = new GitHubTogetherStore();
const privatePhotoHeaders = { ...privateHeaders, 'Cache-Control': 'private, max-age=86400, immutable' };
const json = (body, status = 200, extra = {}) => new Response(JSON.stringify(body), {
  status,
  headers: { ...privateHeaders, 'Content-Type': 'application/json; charset=utf-8', ...(status === 429 ? { 'Retry-After': '5' } : {}), ...extra },
});
function jsonWithEtag(request, body) {
  const text = JSON.stringify(body);
  const etag = 'W/"' + createHash('sha256').update(text).digest('base64url').slice(0, 22) + '"';
  if (request.headers.get('if-none-match') === etag) {
    return new Response(null, { status: 304, headers: { ...privateHeaders, ETag: etag } });
  }
  return new Response(text, { status: 200, headers: { ...privateHeaders, 'Content-Type': 'application/json; charset=utf-8', ETag: etag } });
}

export function createTogetherAPI({ favorites = store, now = () => new Date() } = {}) {
  return async request => {
    const isWidgetSnapshot = request.method === 'GET' && request.headers.get('x-asechka-widget-key') === 'asechka-ios-widget-v1';
    if (!isWidgetSnapshot) {
      const denied = await authorize(request);
      if (denied) return denied;
    }
    try {
      const url = new URL(request.url);
      if (isWidgetSnapshot && url.pathname === '/api/together') {
        const requestedActor = url.searchParams.get('actor') || 'asnat';
        const allowLatestFallback = url.searchParams.get('actorKnown') !== '1';
        let effectiveActor = ['asnat', 'youssef'].includes(requestedActor) ? requestedActor : 'asnat';
        if (allowLatestFallback && typeof favorites.readLatestWidgetActor === 'function') {
          const latest = await favorites.readLatestWidgetActor();
          if (latest === 'asnat' || latest === 'youssef') effectiveActor = latest;
        }
        const widgetBg = url.searchParams.get('widgetBg');
        if (widgetBg) {
          const bytes = typeof favorites.readWidgetBackground === 'function'
            ? await favorites.readWidgetBackground(effectiveActor, widgetBg, { allowLatestFallback: false })
            : null;
          if (!bytes) return new Response('Not found', { status: 404, headers: privateHeaders });
          return new Response(bytes, {
            status: 200,
            headers: { ...privateHeaders, 'Content-Type': 'image/jpeg', 'Cache-Control': 'private, no-store' },
          });
        }
        const data = await favorites.read({ freshHot: false });
        const pub = publicTogether(data, now(), '', effectiveActor);
        const today = pub.streakStatus?.today || '';
        const widgetStyle = typeof favorites.readWidgetStyle === 'function'
          ? await favorites.readWidgetStyle(effectiveActor, { allowLatestFallback: false })
          : null;
        return jsonWithEtag(request, {
          actor: effectiveActor,
          asnat: pub.heartSummary?.asechka || 0,
          youssef: pub.heartSummary?.me || 0,
          todayAsnat: pub.heartDays?.[today]?.asechka || 0,
          todayYoussef: pub.heartDays?.[today]?.me || 0,
          lastAsnat: pub.hearts?.asechka?.sentAt || '',
          lastYoussef: pub.hearts?.me?.sentAt || '',
          days: pub.streakStatus?.days || 0,
          lives: pub.streakStatus?.lives || 0,
          todayComplete: Boolean(pub.streakStatus?.todayComplete),
          ledger: pub.heartDays || {},
          statusNotes: pub.statusNotes || {},
          heartVibes: pub.heartVibes || {},
          pinnedNote: pub.pinnedNote || null,
          widgetStyle: widgetStyle || null,
          day: today,
          saved: Date.now() / 1000,
        });
      }
      const route = url.searchParams.get('__route');
      if (url.pathname === '/api/daily-memory' || route === 'daily-memory') {
        if (request.method !== 'GET') return json({ error: 'Method not allowed.' }, 405);
        return json(await favorites.memory());
      }
      if (url.pathname === '/api/together-photo' || route === 'together-photo') {
        if (request.method !== 'GET') return json({ error: 'Method not allowed.' }, 405);
        const photo = await favorites.photo(url.searchParams.get('kind'), url.searchParams.get('id'));
        return new Response(photo.bytes, { headers: { ...privatePhotoHeaders, 'Content-Type': photo.type } });
      }
      if (url.pathname !== '/api/together') return json({ error: 'Not found.' }, 404);
      if (request.method === 'GET') {
        const operation = url.searchParams.get('heartOperation') || '';
        if (operation && !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(operation)) {
          return json({ error: 'This heart receipt couldn’t be read.' }, 400);
        }
        const viewer = url.searchParams.get('actor') || '';
        const data = await favorites.read({ freshHot: Boolean(operation) });
        return jsonWithEtag(request, { ...publicTogether(data, now(), operation, viewer), writable: favorites.writable });
      }
      if (request.method !== 'POST') return json({ error: 'Method not allowed.' }, 405);
      if (Number(request.headers.get('content-length') || 0) > 440000) return json({ error: 'That picture is a little too big. Choose it again.' }, 413);
      const body = await request.text();
      if (Buffer.byteLength(body, 'utf8') > 440000) return json({ error: 'That picture is a little too big. Choose it again.' }, 413);
      let input;
      try { input = JSON.parse(body); } catch { return json({ error: 'Please try that little change again.' }, 400); }
      if (input?.action === 'setWidgetStyle') {
        if (typeof favorites.saveWidgetStyle !== 'function') {
          return json({ error: 'Widget style sync unavailable.' }, 503);
        }
        return json({ ok: true, widgetStyle: await favorites.saveWidgetStyle(input) });
      }
      const viewer = input?.actor || (input?.from === 'asechka' ? 'asnat' : input?.from === 'me' ? 'youssef' : '');
      return json({ ...publicTogether(await favorites.change(input), now(), '', viewer), writable: true });
    } catch (error) {
      return json(
        { error: error instanceof TogetherError ? error.message : 'Our little memories are taking a break. Try again shortly.' },
        error instanceof TogetherError ? error.status : 503
      );
    }
  };
}

export const handleTogether = createTogetherAPI();
