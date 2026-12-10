/* Abonman Service Worker — Offline Shell & Web Push */
const CACHE_NAME = "abonman-shell-v1";
const PRECACHE_URLS = [
  "/manifest.webmanifest",
  "/icons/icon.svg",
  "/icons/icon-192.png",
  "/icons/icon-512.png",
];

self.addEventListener("install", (event) => {
  event.waitUntil(
    caches
      .open(CACHE_NAME)
      .then((cache) => cache.addAll(PRECACHE_URLS))
      .catch(() => undefined)
      .then(() => self.skipWaiting())
  );
});

self.addEventListener("activate", (event) => {
  event.waitUntil(
    caches
      .keys()
      .then((keys) =>
        Promise.all(
          keys
            .filter((key) => key !== CACHE_NAME)
            .map((key) => caches.delete(key))
        )
      )
      .then(() => self.clients.claim())
  );
});

/* Network-first for navigation and API; cache-first fallback for static icons/assets */
self.addEventListener("fetch", (event) => {
  const { request } = event;
  if (request.method !== "GET") return;

  const url = new URL(request.url);
  if (url.origin !== self.location.origin) return;

  // Never cache Supabase or Next.js API mutations/dynamic endpoints
  if (url.pathname.startsWith("/api/") || url.pathname.startsWith("/auth/")) {
    return;
  }

  // Cache-first for icons and manifest
  if (
    url.pathname.startsWith("/icons/") ||
    url.pathname === "/manifest.webmanifest"
  ) {
    event.respondWith(
      caches.match(request).then(
        (cached) =>
          cached ||
          fetch(request).then((response) => {
            if (response.ok) {
              const copy = response.clone();
              caches.open(CACHE_NAME).then((cache) => cache.put(request, copy));
            }
            return response;
          })
      )
    );
    return;
  }

  // Network-first with graceful offline message for navigations
  if (request.mode === "navigate") {
    event.respondWith(
      fetch(request).catch(async () => {
        const cached = await caches.match(request);
        if (cached) return cached;
        return new Response(
          `<!doctype html><html lang="tr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Abonman — Çevrimdışı</title><style>body{margin:0;min-height:100dvh;display:grid;place-items:center;background:#0B0F0D;color:#F2F6F3;font-family:system-ui,sans-serif;padding:24px;text-align:center}main{max-width:360px}h1{font-size:20px;margin:0 0 8px}p{color:#A4B5AC;font-size:14px;line-height:1.5;margin:0 0 20px}button{background:#B8F838;color:#0B0F0D;border:0;border-radius:10px;padding:12px 20px;font-weight:600;font-size:15px}</style></head><body><main><h1>Bağlantı yok</h1><p>Canlı kadro ve maç bilgilerini görmek için internet bağlantını kontrol edip yeniden dene.</p><button onclick="location.reload()">Yeniden Dene</button></main></body></html>`,
          {
            status: 503,
            headers: { "Content-Type": "text/html; charset=utf-8" },
          }
        );
      })
    );
  }
});

/* Web Push notification display */
self.addEventListener("push", (event) => {
  let payload = {
    title: "Abonman",
    body: "Yeni bir maç bildirimin var.",
    url: "/",
    tag: "abonman-general",
  };

  if (event.data) {
    try {
      const parsed = event.data.json();
      payload = { ...payload, ...parsed };
    } catch {
      payload.body = event.data.text() || payload.body;
    }
  }

  event.waitUntil(
    self.registration.showNotification(payload.title, {
      body: payload.body,
      icon: "/icons/icon-192.png",
      badge: "/icons/icon-192.png",
      tag: payload.tag,
      renotify: true,
      data: { url: payload.url || "/" },
    })
  );
});

/* Focus existing window or open deep link on notification tap */
self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  const targetUrl =
    (event.notification.data && event.notification.data.url) || "/";

  event.waitUntil(
    self.clients
      .matchAll({ type: "window", includeUncontrolled: true })
      .then((clientList) => {
        for (const client of clientList) {
          if ("focus" in client) {
            const clientOrigin = new URL(client.url).origin;
            if (clientOrigin === self.location.origin) {
              if ("navigate" in client) {
                client.navigate(targetUrl);
              }
              return client.focus();
            }
          }
        }
        return self.clients.openWindow(targetUrl);
      })
  );
});
