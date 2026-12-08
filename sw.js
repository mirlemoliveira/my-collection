// my collection: funciona como app no celular.
// Página principal: sempre busca a versão nova direto do servidor (sem cache do navegador), e só usa a guardada se estiver sem internet.
// Arquivos pesados (reconhecimento de imagem e templates): guardados depois da primeira vez.
const CACHE = 'mc-v4';
self.addEventListener('install', e => self.skipWaiting());
self.addEventListener('activate', e => e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim())));
self.addEventListener('fetch', e => {
  const u = new URL(e.request.url);
  if (e.request.method !== 'GET' || u.origin !== location.origin) return;
  if (e.request.mode === 'navigate' || u.pathname.endsWith('/') || u.pathname.endsWith('index.html')) {
    e.respondWith(fetch(e.request.url, { cache: 'no-store', credentials: 'same-origin' }).then(r => { const c = r.clone(); if (r.ok) caches.open(CACHE).then(x => x.put('./', c)); return r; }).catch(() => caches.match('./')));
    return;
  }
  if (u.pathname.includes('/templates/') && u.pathname.endsWith('.json') && !u.pathname.endsWith('_emb.json')) {
    e.respondWith(fetch(e.request, { cache: 'no-store' }).then(r => { const c = r.clone(); if (r.ok) caches.open(CACHE).then(x => x.put(e.request, c)); return r; }).catch(() => caches.match(e.request)));
    return;
  }
  if (u.pathname.includes('/lib/') || u.pathname.includes('/templates/') || u.pathname.includes('/icons/')) {
    e.respondWith(caches.open(CACHE).then(async x => { const hit = await x.match(e.request); if (hit) return hit; const r = await fetch(e.request); if (r.ok) x.put(e.request, r.clone()); return r; }));
  }
});
