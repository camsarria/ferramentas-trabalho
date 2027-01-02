/* Estante do Ano — service worker.
   Rede primeiro (as actualizações publicadas aparecem logo), cache como reserva para abrir sem rede.
   Pedidos a outros domínios (Open Library) não são interceptados. */
const CACHE = 'estante-v2';
const BASE = ['./', 'index.html', 'manifest.webmanifest', 'icon.svg', 'icon-192.png', 'icon-512.png',
  'icon-maskable-192.png', 'icon-maskable-512.png', 'apple-touch-icon.png'];

self.addEventListener('install', e => {
  e.waitUntil(caches.open(CACHE).then(c => c.addAll(BASE)).catch(() => {}).then(() => self.skipWaiting()));
});
self.addEventListener('activate', e => {
  e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k))))
    .then(() => self.clients.claim()));
});
self.addEventListener('fetch', e => {
  const req = e.request;
  if (req.method !== 'GET' || new URL(req.url).origin !== self.location.origin) return;
  e.respondWith((async () => {
    try {
      const r = await fetch(req, { cache: 'no-cache' });
      if (r && r.ok) { const c = await caches.open(CACHE); c.put(req, r.clone()); }
      return r;
    } catch (err) {
      const c = await caches.match(req, { ignoreSearch: true });
      if (c) return c;
      if (req.mode === 'navigate') { const i = await caches.match('index.html'); if (i) return i; }
      throw err;
    }
  })());
});
