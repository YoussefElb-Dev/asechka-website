const SHELL_CACHE = 'asechka-shell-v331';
const STATIC_ASSETS = [
  '/manifest.webmanifest',
  '/assets/favicon.svg',
  '/gate.css',
  '/gate.js',
  '/styles.css',
  '/release-layout.css',
  '/home-dashboard.css',
  '/dark-lavender.css',
  '/pwa-shell.js',
];
const OFFLINE_HTML = `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Asechka — Offline</title><style>body{margin:0;min-height:100vh;display:grid;place-items:center;font-family:system-ui,-apple-system,sans-serif;background:#edf2ff;color:#1b1f30;padding:24px}main{max-width:420px;background:#fff;border:1px solid #d9e1f0;border-radius:24px;padding:28px;text-align:center;box-shadow:0 12px 32px rgba(32,42,74,.08)}h1{margin:0 0 10px;font-size:1.5rem}p{margin:0 0 18px;color:#5b647d;line-height:1.55}button{border:0;border-radius:999px;background:#6b4fe0;color:#fff;font-weight:700;padding:11px 22px;cursor:pointer}</style></head><body><main><h1>You’re offline for a moment ♡</h1><p>Our little universe needs a signal to load fresh memories. Once you’re back online, tap below to reconnect.</p><button onclick="location.reload()">Try again</button></main></body></html>`;

self.addEventListener('install', event => {
  event.waitUntil(
    caches.open(SHELL_CACHE)
      .then(cache => cache.addAll(STATIC_ASSETS).catch(() => {}))
      .then(() => self.skipWaiting())
  );
});

self.addEventListener('activate', event => {
  event.waitUntil(
    caches.keys()
      .then(keys => Promise.all(keys.filter(k => k.startsWith('asechka-shell-') && k !== SHELL_CACHE).map(k => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

// Only public, non-personal shell files may be served from Cache Storage.
// A navigation must revalidate the session, even when a previous user signed in.
self.addEventListener('fetch', event => {
  const {request}=event;
  if (request.method !== 'GET') return;
  const url=new URL(request.url);
  if (url.origin !== self.location.origin || url.pathname.startsWith('/api/')) return;
  if (request.mode === 'navigate') {
    event.respondWith(fetch(request).catch(() => new Response(OFFLINE_HTML, {
      status: 503, headers: {'Content-Type':'text/html; charset=utf-8','Cache-Control':'no-store'},
    })));
    return;
  }
  if (!STATIC_ASSETS.includes(url.pathname)) return;
  event.respondWith((async()=>{
    try {
      const response=await fetch(request);
      if (response.ok && !response.redirected && !response.headers.get('content-type')?.includes('text/html')) {
        try {await (await caches.open(SHELL_CACHE)).put(request,response.clone());} catch { /* Offline storage is optional. */ }
      }
      return response;
    } catch {
      const cached = await (await caches.open(SHELL_CACHE)).match(request);
      return cached || new Response('',{status:503});
    }
  })());
});

function localDestination(path) {
  try {
    const target = new URL(path || '/',self.location.origin);
    if (target.origin === self.location.origin && !target.pathname.startsWith('/api/')) {
      return target.pathname + target.search + target.hash;
    }
  } catch { /* Unknown destination: open Home instead. */ }
  return '/';
}

self.addEventListener('push', event => {
  let data={};
  try { data=event.data?.json() || {}; } catch { /* Plain text is private too. */ }
  event.waitUntil(self.registration.showNotification('Asechka ♡', {
    body:'Something new is waiting in our little universe.',
    icon:'/assets/favicon.svg',badge:'/assets/favicon.svg',
    tag:data.tag || 'asechka',data:{url:localDestination(data.url)},
  }));
});

self.addEventListener('notificationclick', event => {
  event.notification.close();
  const path=localDestination(event.notification.data?.url);
  event.waitUntil((async()=>{
    const tabs=await self.clients.matchAll({type:'window',includeUncontrolled:true});
    for (const tab of tabs) {
      if (new URL(tab.url).origin !== self.location.origin || !tab.focus) continue;
      try { await tab.navigate(path); return await tab.focus(); } catch { /* Try the next app tab. */ }
    }
    return self.clients.openWindow?.(path);
  })());
});
