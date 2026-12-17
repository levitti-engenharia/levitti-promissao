/* Produção Levitti: app instalável que também funciona sem internet.
   Guarda a última versão das páginas e das bibliotecas (Supabase, fontes, leitor de planilha)
   e usa a cópia guardada quando não há sinal. O banco de dados (Supabase) nunca passa por aqui. */
const CACHE = 'levitti-v11';
const EXT = ['cdn.jsdelivr.net', 'fonts.googleapis.com', 'fonts.gstatic.com', 'cdnjs.cloudflare.com'];
const BASE = ['./', './index.html', './fvs.json', './manifest.webmanifest', './zoom-mapa.js', './tema-v2.css', './tema.js', './gesso/tema-v2.css', './gesso/', './gesso/?embed=1'];
for (const material of ['piso', 'revestimento', 'argamassa']) {
  BASE.push(`./gesso/?material=${material}`, `./gesso/?embed=1&material=${material}`);
}
self.addEventListener('install', e => {
  self.skipWaiting();
  e.waitUntil(caches.open(CACHE).then(c => Promise.all(BASE.map(u => c.add(new Request(u, {cache: 'reload'})).catch(() => {})))));
});
self.addEventListener('activate', e => e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== CACHE).map(k => caches.delete(k)))).then(() => self.clients.claim())));
self.addEventListener('fetch', e => {
  const req = e.request;
  if (req.method !== 'GET') return;
  const u = new URL(req.url), same = u.origin === location.origin;
  if (!same && !EXT.includes(u.hostname)) return;
  e.respondWith(
    (same && req.mode === 'navigate' ? fetch(req, {cache: 'no-cache'}) : fetch(req)).then(res => {
      if (res.ok || res.type === 'opaque') { const copy = res.clone(); caches.open(CACHE).then(c => c.put(req, copy)); }
      return res;
    }).catch(async () => {
      const c = await caches.open(CACHE);
      let r = await c.match(req);
      if (!r && same) r = await c.match(req, { ignoreSearch: true });
      if (!r && same && req.mode === 'navigate') r = await c.match('./');
      return r || Response.error();
    })
  );
});
