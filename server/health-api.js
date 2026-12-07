import { authorize, privateHeaders } from './auth.js';

export const APP_VERSION = '3.2.2';

const json = (body, status = 200) => new Response(JSON.stringify(body), {
  status,
  headers: { ...privateHeaders, 'Content-Type': 'application/json; charset=utf-8' },
});

export function createHealthAPI({ kv = null, env = () => process.env, now = () => Date.now() } = {}) {
  return async request => {
    if (request.method !== 'GET' && request.method !== 'HEAD') {
      return json({ error: 'Method not allowed.' }, 405);
    }
    const denied = await authorize(request);
    // Unauthenticated probes get a minimal liveness response (zero private data leakage).
    if (denied) {
      return json({ ok: true, version: APP_VERSION });
    }
    const vars = env() || {};
    let stateStoreOk = false;
    let stateStoreLatencyMs = null;
    if (kv) {
      const t0 = now();
      try {
        await kv.get('asechka:health:ping');
        stateStoreOk = true;
        stateStoreLatencyMs = Math.max(0, now() - t0);
      } catch {
        stateStoreOk = false;
      }
    }
    const checks = {
      authConfigured: Boolean(vars.SITE_PASSWORD && vars.SESSION_SECRET && String(vars.SESSION_SECRET).length >= 32),
      dedicatedDataKey: Boolean(vars.DATA_ENCRYPTION_KEY && String(vars.DATA_ENCRYPTION_KEY).length >= 32),
      githubConnected: Boolean(vars.MUSIC_GITHUB_TOKEN),
      geminiConfigured: Boolean(vars.GEMINI_API_KEY),
      webPushConfigured: Boolean(vars.VAPID_PUBLIC_KEY && vars.VAPID_PRIVATE_KEY),
      stateStore: kv ? (stateStoreOk ? 'ok' : 'degraded') : 'local',
      ...(stateStoreLatencyMs !== null ? { stateStoreLatencyMs } : {}),
    };
    const ok = checks.authConfigured && (!kv || stateStoreOk);
    return json({
      ok,
      version: APP_VERSION,
      runtime: vars.CLOUDFLARE_WORKERS ? 'cloudflare-workers' : vars.VERCEL ? 'vercel' : 'node',
      checks,
      timestamp: new Date(now()).toISOString(),
    }, ok ? 200 : 503);
  };
}
