const CACHE_NAME = 'naengkeum-shell-v60';
const APP_SHELL = ['/', '/index.html', '/manifest.json', '/config.js', '/vendor/supabase-2.119.2.js', '/icons/icon-192.png?v=5', '/icons/icon-512.png?v=5',
  // 앱을 켤 때 나오는 첫 화면의 그림: 켜자마자 보이게 미리 받아 둬요
  ...['carrot','tomato','orange','corn'].map(n => `/icons/food/${n}.svg`),
  // 검은 칸과 빈 화면의 3D 그림
  ...['fridge','pot','bag','receipt','wallet'].map(n => `/icons/3d/${n}.webp`), '/icons/3d/ice.webp?v=2',
  // 사진 없는 요리에 보여 줄 그림: 인터넷이 끊겨도 보이게 미리 받아 둬요
  ...['pizza','hamburger','pancakes','sushi','curry','fettuccine_pasta','cup','fried_chicken','tempura','bowl','miso_soup','casserole_dish','okonomiyaki','fried_rice','ramen','caesar_salad','frying_pan'].map(n => `/icons/food/${n}.svg`)];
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
  // 글꼴·재료 그림은 한 번 받은 걸 저장해 두고 바로 써요. 그림을 고치면 맨 위 CACHE_NAME 숫자를 꼭 올려요.
  // 숫자만 올리면 배포 뒤 처음 열 때는 옛 그림이 한 번 더 보여요. 바로 바뀌어야 하는 그림은 주소 끝 ?v= 숫자도(index.html과 위 목록 같이) 올려요
  const path = new URL(req.url).pathname;
  if (path.startsWith('/vendor/pretendard/') || path.startsWith('/icons/food/') || path.startsWith('/icons/3d/')) {
    event.respondWith(caches.match(req).then(hit => hit || fetch(req).then(res => {
      if (res.ok) { const copy = res.clone(); caches.open(CACHE_NAME).then(cache => cache.put(req, copy)); }
      return res;
    })));
    return;
  }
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
    icon: '/icons/icon-192.png?v=5',
    badge: '/icons/badge-96.png?v=5',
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

// 휴대폰이 알림 주소를 바꾸면 같은 키로 바로 새 주소를 받아 둬요.
// 새 주소는 다음에 냉큼을 열 때 앱이 서버에 저장해요 (syncWebPush).
self.addEventListener('pushsubscriptionchange', event => {
  const old = event.oldSubscription;
  const key = old && old.options && old.options.applicationServerKey;
  if (!key) return;
  event.waitUntil(self.registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: key }).catch(() => {}));
});
