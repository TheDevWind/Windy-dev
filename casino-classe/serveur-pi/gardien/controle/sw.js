// Appli de contrôle : garde la page en cache pour qu'elle s'ouvre même quand le Pi ne répond pas
// (elle affiche alors « Serveur injoignable »). Les données (/controle/etat, /controle/action) ne sont jamais mises en cache.
const CACHE = 'controle-v1';
const SHELL = ['/controle/', '/controle/app.webmanifest', '/controle/icone.svg', '/controle/icone-192.png'];

self.addEventListener('install', e => e.waitUntil(caches.open(CACHE).then(c => c.addAll(SHELL)).then(() => self.skipWaiting())));
self.addEventListener('activate', e => e.waitUntil(
  caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim())));

self.addEventListener('fetch', e => {
  const url = new URL(e.request.url);
  if (e.request.method !== 'GET' || url.origin !== location.origin || !SHELL.includes(url.pathname)) return;
  // réseau d'abord (toujours la dernière version), cache si le Pi ne répond pas
  e.respondWith(fetch(e.request).then(r => {
    if (r.ok) { const copy = r.clone(); caches.open(CACHE).then(c => c.put(e.request, copy)); }
    return r;
  }).catch(() => caches.match(e.request)));
});
