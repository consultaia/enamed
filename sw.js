/* ================================================================
   ENAMED Engine — Service Worker
   Estratégia: NETWORK-FIRST para o app (index.html e navegação).
   Isso garante que toda atualização publicada chegue automaticamente
   ao usuário, sem precisar limpar cache. O cache serve só de
   reserva para quando estiver offline.
   ================================================================ */
const VERSION = 'enamed-v' + '2026-12-11-02';  // troque a data a cada deploy grande
const CACHE = VERSION;
// Arquivos que valem manter em cache como reserva offline.
const ASSETS = [
  './',
  './index.html',
  './manifest.webmanifest',
  './icon-192.png',
  './icon-512.png',
];
// INSTALL: baixa a reserva e assume o controle imediatamente.
self.addEventListener('install', (e) => {
  self.skipWaiting(); // não espera abas antigas fecharem
  e.waitUntil(
    caches.open(CACHE).then((c) => c.addAll(ASSETS).catch(() => {}))
  );
});
// ACTIVATE: apaga caches de versões antigas e assume as abas abertas.
self.addEventListener('activate', (e) => {
  e.waitUntil(
    caches.keys().then((keys) =>
      Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k)))
    ).then(() => self.clients.claim())
  );
});
// FETCH:
// - Navegação / HTML  -> NETWORK-FIRST (sempre tenta a versão nova online;
//   só usa cache se estiver offline). É isso que faz a atualização ser automática.
// - Outros arquivos   -> cache com atualização em segundo plano (stale-while-revalidate).
self.addEventListener('fetch', (e) => {
  const req = e.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  // Supabase (dados do aluno, assinatura) e o worker da IA vão SEMPRE direto
  // à rede: servir do cache mostraria progresso e assinatura desatualizados.
  if (/(^|\.)supabase\.co$|(^|\.)workers\.dev$|mercadopago|mercadolibre|mercadolivre|mlstatic/.test(url.hostname)) return;
  const isHTML =
    req.mode === 'navigate' ||
    req.destination === 'document' ||
    url.pathname.endsWith('/') ||
    url.pathname.endsWith('index.html');
  if (isHTML) {
    // NETWORK-FIRST + no-store: ignora o cache HTTP do navegador e vai
    // direto à origem, garantindo o index.html mais novo quando há internet.
    e.respondWith(
      fetch(req, { cache: 'no-store' })
        .then((res) => {
          // só guarda como reserva o próprio app (não a landing nem páginas de erro)
          const ehApp = url.origin === self.location.origin &&
            (url.pathname.endsWith('/') || url.pathname.endsWith('index.html'));
          if (res.ok && ehApp) {
            const copy = res.clone();
            caches.open(CACHE).then((c) => c.put('./index.html', copy)).catch(() => {});
          }
          return res;
        })
        .catch(() =>
          caches.match('./index.html').then((r) => r || caches.match('./'))
        )
    );
    return;
  }
  // Demais recursos: responde do cache e atualiza por trás.
  e.respondWith(
    caches.match(req).then((cached) => {
      const network = fetch(req)
        .then((res) => {
          if (res.ok) {
            const copy = res.clone();
            caches.open(CACHE).then((c) => c.put(req, copy)).catch(() => {});
          }
          return res;
        })
        .catch(() => cached);
      return cached || network;
    })
  );
});
// Permite que a página mande o SW ativar na hora (usado no aviso de update).
self.addEventListener('message', (e) => {
  if (e.data === 'skipWaiting') self.skipWaiting();
});
// PUSH: avisos do Preceptor (teste acabando, pagamento não concluído...).
self.addEventListener('push', (e) => {
  let d = {};
  try { d = e.data ? e.data.json() : {}; } catch (_) { d = { corpo: e.data ? e.data.text() : '' }; }
  e.waitUntil(self.registration.showNotification(d.titulo || 'Preceptor', {
    body: d.corpo || '',
    icon: './icon-192.png',
    badge: './icon-192.png',
    tag: d.tag || 'preceptor',
    data: { url: d.url || './?app' },
  }));
});
self.addEventListener('notificationclick', (e) => {
  e.notification.close();
  const alvo = new URL((e.notification.data && e.notification.data.url) || './?app', self.location.origin).href;
  e.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((abas) => {
    for (const a of abas) { if (a.url.startsWith(self.location.origin) && 'focus' in a) { a.navigate(alvo).catch(() => {}); return a.focus(); } }
    return self.clients.openWindow(alvo);
  }));
});
