const CACHE_NAME = 'naengkeum-shell-v44';
const APP_SHELL = ['/', '/index.html', '/manifest.json', '/config.js', '/vendor/supabase-2.119.2.js', '/icons/icon-192.png?v=4', '/icons/icon-512.png?v=4'];
self.addEventListener('install', event => {
  event.waitUntil(caches.open(CACHE_NAME).then(cache => cache.addAll(APP_SHELL)));
  self.skipWaiting();
});
self.addEventListener('activate', event => {
  event.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(k => k !== CACHE_NAME).map(k => caches.delete(k)))));
  self.clients.claim();
});
self.addEventListener('fetch', event => {
  const req = event.request;
  if (req.method !== 'GET' || new URL(req.url).origin !== self.location.origin) return;
  event.respondWith(
    fetch(req).then(res => {
      const copy = res.clone();
      caches.open(CACHE_NAME).then(cache => cache.put(req, copy));
      return res;
    }).catch(() => caches.match(req).then(hit => hit || caches.match('/index.html')))
  );
});

// 웹 알림: 서버(push-send)가 보낸 알림을 띄워요
self.addEventListener('push', event => {
  let d = {};
  try { d = event.data ? event.data.json() : {}; } catch (_) { d = { body: event.data && event.data.text() }; }
  event.waitUntil(self.registration.showNotification(d.title || '냉큼', {
    body: d.body || '',
    tag: d.tag || 'nk',
    icon: '/icons/icon-192.png?v=4',
    badge: '/icons/badge-96.png?v=4',
    data: { url: d.url || '/' }
  }));
});

// 알림을 누르면 열려 있는 냉큼으로 가고, 없으면 새로 열어요
self.addEventListener('notificationclick', event => {
  event.notification.close();
  const url = new URL((event.notification.data && event.notification.data.url) || '/', self.location.origin).href;
  event.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(list => {
    const open = list.find(c => new URL(c.url).origin === self.location.origin);
    if (open) return open.focus();
    return self.clients.openWindow(url);
  }));
});
