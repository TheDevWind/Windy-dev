// Service worker du casino : rend le site installable et garde une copie de la page pour démarrer vite.
// Les appels à l'API (/rest/...) ne sont jamais mis en cache : jetons et parties restent toujours en direct.
const CACHE = 'joc-v2';
const SHELL = ['./', 'manifest.webmanifest', 'app/joc.svg', 'app/icon-192.png', 'app/icon-512.png'];
self.addEventListener('install', e => { e.waitUntil(caches.open(CACHE).then(c => c.addAll(SHELL)).catch(() => {})); self.skipWaiting(); });
self.addEventListener('activate', e => { e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE && k !== 'joc-data').map(k => caches.delete(k)))).then(() => self.clients.claim())); });
self.addEventListener('fetch', e => {
  const r = e.request, u = new URL(r.url);
  if(r.method !== 'GET' || u.origin !== location.origin || u.pathname.startsWith('/rest/') || u.pathname.startsWith('/controle')) return;
  if(r.mode === 'navigate' && u.pathname !== '/' && u.pathname !== '/index.html') return;
  // la page : toujours la version du serveur, la copie seulement hors connexion
  if(r.mode === 'navigate'){ e.respondWith(fetch(r).then(res => { const c = res.clone(); caches.open(CACHE).then(x => x.put('./', c)); return res; }).catch(() => caches.match('./'))); return; }
  // moteur 3D et icônes : la copie d'abord (ils changent rarement)
  if(u.pathname.startsWith('/vendor/') || u.pathname.startsWith('/app/')) e.respondWith(caches.match(r).then(m => m || fetch(r).then(res => { const c = res.clone(); caches.open(CACHE).then(x => x.put(r, c)); return res; })));
});
