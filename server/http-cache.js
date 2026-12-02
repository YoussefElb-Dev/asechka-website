import { createHash } from 'node:crypto';
import { privateHeaders } from './auth.js';

export function jsonWithEtag(request, body, extraHeaders = {}) {
  const text = JSON.stringify(body);
  const etag = 'W/"' + createHash('sha256').update(text).digest('base64url').slice(0, 22) + '"';
  const headers = { ...privateHeaders, ETag: etag, ...extraHeaders };
  if (request?.headers?.get?.('if-none-match') === etag) {
    return new Response(null, { status: 304, headers });
  }
  return new Response(text, {
    status: 200,
    headers: { ...headers, 'Content-Type': 'application/json; charset=utf-8' },
  });
}
