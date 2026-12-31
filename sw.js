// ambil dari internet dulu, pakai simpanan kalau offline
const C = 'dua-bumi-v1';
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', e => e.waitUntil(self.clients.claim()));
self.addEventListener('fetch', e => {
  const u = new URL(e.request.url);
  if (e.request.method !== 'GET' || ![location.origin, 'https://cdnjs.cloudflare.com', 'https://www.gstatic.com'].includes(u.origin)) return;
  e.respondWith(fetch(e.request).then(r => { if (r.ok || r.type === 'opaque') { const k = r.clone(); caches.open(C).then(c => c.put(e.request, k)); } return r; })
    .catch(() => caches.match(e.request).then(r => r || Response.error())));
});
