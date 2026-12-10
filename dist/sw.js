const SHELL_CACHE = 'asechka-shell-v330';
const STATIC_ASSETS = [
  '/manifest.webmanifest',
  '/assets/favicon.svg',
  '/gate.css',
  '/gate.js',
  '/styles.css',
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
      .then(keys => Promise.all(keys.filter(k => k !== SHELL_CACHE).map(k => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', event => {
  const { request } = event;
  if (request.method !== 'GET') return;
  const url = new URL(request.url);
  if (url.origin !== self.location.origin) return;
  // Never cache private API calls or auth endpoints in the Service Worker cache.
  if (url.pathname.startsWith('/api/') || url.pathname === '/login' || url.pathname === '/welcome') return;
  if (request.mode === 'navigate' || url.pathname === '/' || /\.html$/i.test(url.pathname)) {
    event.respondWith(
      fetch(request)
        .then(response => {
          if (response.ok && response.status === 200) {
            const clone = response.clone();
            caches.open(SHELL_CACHE).then(cache => cache.put(request, clone)).catch(() => {});
          }
          return response;
        })
        .catch(async () => {
          const cached = await caches.match(request);
          if (cached) return cached;
          return new Response(OFFLINE_HTML, { status: 503, headers: { 'Content-Type': 'text/html; charset=utf-8' } });
        })
    );
    return;
  }
  if (/\.(?:css|js|svg|png|jpe?g|webp|woff2?)$/i.test(url.pathname)) {
    event.respondWith(
      fetch(request)
        .then(response => {
          if (response.ok && response.status === 200) {
            const clone = response.clone();
            caches.open(SHELL_CACHE).then(cache => cache.put(request, clone)).catch(() => {});
          }
          return response;
        })
        .catch(() => caches.match(request))
    );
  }
});

self.addEventListener('push', event => {
  let data = { title: 'Asechka ♡', body: 'Something new is waiting in our little universe.', url: '/', tag: 'asechka' };
  if (event.data) {
    try {
      const parsed = event.data.json();
      data = { ...data, ...parsed };
    } catch {
      data.body = event.data.text() || data.body;
    }
  }
  event.waitUntil(
    self.registration.showNotification(data.title, {
      body: data.body,
      icon: '/assets/favicon.svg',
      badge: '/assets/favicon.svg',
      tag: data.tag || 'asechka',
      data: { url: data.url || '/' },
    })
  );
});

self.addEventListener('notificationclick', event => {
  event.notification.close();
  const targetUrl = event.notification.data?.url || '/';
  event.waitUntil(
    self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(clients => {
      for (const client of clients) {
        if (client.url.startsWith(self.location.origin) && 'focus' in client) {
          client.navigate(targetUrl).catch(() => {});
          return client.focus();
        }
      }
      if (self.clients.openWindow) return self.clients.openWindow(targetUrl);
    })
  );
});
