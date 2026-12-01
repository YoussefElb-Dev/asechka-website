/**
 * Cloudflare Workers-compatible fetch wrapper.
 * workerd's fetch() throws on RequestInit `cache: 'no-store'` and `redirect: 'error'`.
 * Emulates `redirect: 'error'` using `redirect: 'manual'` + rejecting 3xx responses,
 * and omits unsupported `cache` directives.
 */
export async function cfFetch(url, init = {}) {
  const { cache: _cache, redirect, ...rest } = init || {};
  const rejectRedirects = redirect === 'error';
  const nextInit = {
    ...rest,
    ...(redirect ? { redirect: rejectRedirects ? 'manual' : redirect } : {}),
  };
  const response = await fetch(url, nextInit);
  if (rejectRedirects && response.status >= 300 && response.status < 400) {
    throw new TypeError(`Unexpected redirect (${response.status})`);
  }
  return response;
}
