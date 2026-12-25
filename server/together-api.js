import { createHash } from 'node:crypto';
import { authorize, privateHeaders, verifyWidgetRequest, currentWidgetToken } from './auth.js';
import { GitHubTogetherStore, TogetherError, changeWasApplied } from './together-store.js';
import { publicTogether } from './heart-counts.js';
import { logWarn } from './logger.js';

const store = new GitHubTogetherStore();
const privatePhotoHeaders = { ...privateHeaders, 'Cache-Control': 'private, max-age=86400, immutable' };
const json = (body, status = 200, extra = {}) => new Response(JSON.stringify(body), {
  status,
  headers: { ...privateHeaders, 'Content-Type': 'application/json; charset=utf-8', ...(status === 429 ? { 'Retry-After': '5' } : {}), ...extra },
});
function stableEtagPayload(body) {
  if (!body || typeof body !== 'object') return body;
  const copy = { ...body };
  if ('saved' in copy) copy.saved = 0;
  if ('widgetToken' in copy) copy.widgetToken = '';
  if (copy.streakStatus && typeof copy.streakStatus === 'object') {
    copy.streakStatus = { ...copy.streakStatus, asOf: '' };
  }
  return copy;
}
function matchesIfNoneMatch(header, etag) {
  if (!header) return false;
  const target = etag.replace(/^W\//, '');
  return header.split(',').some(part => {
    const token = part.trim();
    return token === '*' || token === etag || token.replace(/^W\//, '') === target;
  });
}
function jsonWithEtag(request, body) {
  const stableText = JSON.stringify(stableEtagPayload(body));
  const etag = 'W/"' + createHash('sha256').update(stableText).digest('base64url').slice(0, 22) + '"';
  if (matchesIfNoneMatch(request.headers.get('if-none-match'), etag)) {
    return new Response(null, { status: 304, headers: { ...privateHeaders, ETag: etag } });
  }
  const text = JSON.stringify(body);
  return new Response(text, { status: 200, headers: { ...privateHeaders, 'Content-Type': 'application/json; charset=utf-8', ETag: etag } });
}

export function createTogetherAPI({
  favorites = store,
  now = () => new Date(),
  onNotify = null,
  routes = {},
} = {}) {
  return async request => {
    const url = new URL(request.url);
    const route = url.searchParams.get('__route');
    if (route === 'health' && typeof routes.health === 'function') return routes.health(request);
    if (route === 'push' && typeof routes.push === 'function') return routes.push(request);
    if (route === 'backup' && typeof routes.backup === 'function') return routes.backup(request);

    const nowMs = now().getTime();
    const signedWidget = verifyWidgetRequest(request, nowMs);
    const legacyWidgetAllowed = process.env.ALLOW_LEGACY_WIDGET_KEY === '1'
      && request.method === 'GET'
      && request.headers.get('x-asechka-widget-key') === 'asechka-ios-widget-v1';
    const wantsWidgetSnapshot = request.method === 'GET'
      && url.pathname === '/api/together'
      && (Boolean(signedWidget) || legacyWidgetAllowed || url.searchParams.get('widgetSnapshot') === '1');
    const isWidgetQuickHeart = request.method === 'POST'
      && url.pathname === '/api/together'
      && Boolean(signedWidget)
      && request.headers.get('x-asechka-together') === '1';
    const hasWidgetAttemptHeader = Boolean(
      request.headers.get('x-asechka-widget-token')
      || request.headers.get('x-asechka-widget-key')
    );

    if (!signedWidget && !legacyWidgetAllowed) {
      // A signed widget token is a complete credential for read-only widget traffic
      // (GET snapshot / widget background bytes). It never grants write access:
      // writes still require the x-asechka-together quick-heart scope checked below.
      if (hasWidgetAttemptHeader && !request.headers.get('cookie') && request.headers.get('x-asechka-widget-token')) {
        logWarn('widget.auth_rejected', { path: url.pathname, method: request.method });
        return json({ error: 'Widget authorization expired. Open Asechka to reconnect your widgets.' }, 401);
      }
      const denied = await authorize(request);
      if (denied) return denied;
    }

    try {
      if (wantsWidgetSnapshot) {
        const requestedActor = url.searchParams.get('actor') || signedWidget?.actor || 'asnat';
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
        const voiceNoteId = url.searchParams.get('voiceNote') || '';
        if (voiceNoteId) {
          if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(voiceNoteId)) {
            return json({ error: 'This voice note couldn’t be found.' }, 400);
          }
          const data = await favorites.read({ freshHot: true });
          if (!data.voiceNotes?.some(note => note.id === voiceNoteId)) {
            return new Response('Not found', { status: 404, headers: privateHeaders });
          }
          const audio = typeof favorites.readVoiceAudio === 'function' ? await favorites.readVoiceAudio(voiceNoteId) : null;
          if (!audio) return new Response('Not found', { status: 404, headers: privateHeaders });
          return new Response(audio.bytes, {
            status: 200,
            headers: { ...privatePhotoHeaders, 'Content-Type': audio.mime || 'audio/mp4' },
          });
        }
        const operation = url.searchParams.get('heartOperation') || '';
        if (operation && !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(operation)) {
          return json({ error: 'This heart receipt couldn’t be read.' }, 400);
        }
        const viewer = url.searchParams.get('actor') || '';
        const data = await favorites.read({ freshHot: Boolean(operation) });
        const payload = { ...publicTogether(data, now(), operation, viewer), writable: favorites.writable };
        if (url.searchParams.get('includeWidgetToken') === '1' || viewer === 'asnat' || viewer === 'youssef') {
          const wt = currentWidgetToken(viewer || 'asnat', nowMs);
          if (wt) payload.widgetToken = wt;
        }
        return jsonWithEtag(request, payload);
      }
      if (request.method !== 'POST') return json({ error: 'Method not allowed.' }, 405);
      if (Number(request.headers.get('content-length') || 0) > 480000) return json({ error: 'That upload is a little too big. Choose a smaller one.' }, 413);
      const body = await request.text();
      if (Buffer.byteLength(body, 'utf8') > 480000) return json({ error: 'That upload is a little too big. Choose a smaller one.' }, 413);
      let input;
      try { input = JSON.parse(body); } catch { return json({ error: 'Please try that little change again.' }, 400); }
      if (isWidgetQuickHeart) {
        if (input?.action !== 'sendHeart') {
          return json({ error: 'Widgets can only send a quick heart.' }, 403);
        }
        const forcedFrom = signedWidget.actor === 'asnat' ? 'asechka' : 'me';
        input = { ...input, from: forcedFrom };
      }
      if (input?.action === 'setWidgetStyle') {
        if (typeof favorites.saveWidgetStyle !== 'function') {
          return json({ error: 'Widget style sync unavailable.' }, 503);
        }
        const widgetStyle = await favorites.saveWidgetStyle(input);
        const wt = currentWidgetToken(widgetStyle?.actor || input?.actor || 'asnat', nowMs);
        return json({ ok: true, widgetStyle, ...(wt ? { widgetToken: wt } : {}) });
      }
      const viewer = input?.actor || (input?.from === 'asechka' ? 'asnat' : input?.from === 'me' ? 'youssef' : '');
      const updated = await favorites.change(input);
      if (updated?._changeApplied !== false && changeWasApplied(updated) && typeof onNotify === 'function' && ['sendHeart', 'sendMessage', 'sendVoiceNote', 'answerPrompt', 'addCustomPrompt', 'sendNudge', 'setStatusNote', 'saveDateIdea', 'pickDateIdea'].includes(input?.action)) {
        try {
          onNotify({ action: input.action, actor: viewer || 'youssef', input });
        } catch {}
      }
      return json({ ...publicTogether(updated, now(), '', viewer), writable: true });
    } catch (error) {
      logWarn('together.error', { status: error instanceof TogetherError ? error.status : 503 });
      return json(
        { error: error instanceof TogetherError ? error.message : 'Our little memories are taking a break. Try again shortly.' },
        error instanceof TogetherError ? error.status : 503
      );
    }
  };
}

export const handleTogether = createTogetherAPI();
