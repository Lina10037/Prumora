// Service worker do Prumora: guarda só os arquivos do app (telas, estilos, ícones)
// para abrir rápido e mostrar o aviso de "sem conexão". Os DADOS nunca são
// guardados aqui: tudo vem sempre do servidor (Supabase).
const VERSAO = "prumora-v12";

self.addEventListener("install", (e) => {
  e.waitUntil(caches.open(VERSAO).then((c) => c.addAll(["./", "./index.html", "./css/app.css", "./manifest.webmanifest",
    "./icones/icone-192.png", "./icones/icone-512.png"])));
  self.skipWaiting();
});

self.addEventListener("activate", (e) => {
  e.waitUntil(caches.keys().then((ks) => Promise.all(ks.filter((k) => k !== VERSAO).map((k) => caches.delete(k)))));
  self.clients.claim();
});

self.addEventListener("fetch", (e) => {
  const req = e.request;
  if (req.method !== "GET") return;
  const url = new URL(req.url);

  // Biblioteca do Supabase vinda do CDN: cache primeiro (é versionada)
  if (url.hostname === "cdn.jsdelivr.net") {
    e.respondWith(caches.open(VERSAO).then(async (c) => (await c.match(req)) ||
      fetch(req).then((r) => { if (r.ok) c.put(req, r.clone()); return r; })));
    return;
  }
  // Qualquer outro domínio (API do Supabase, fotos): nunca intercepta
  if (url.origin !== self.location.origin) return;

  // Arquivos do próprio app: rede primeiro (pega atualizações), cache se estiver offline
  e.respondWith(fetch(req).then((r) => {
    if (r.ok) caches.open(VERSAO).then((c) => c.put(req, r.clone()));
    return r;
  }).catch(() => caches.match(req).then((r) => r || caches.match("./index.html"))));
});
