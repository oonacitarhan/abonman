// Retire the previous Next.js service worker for returning visitors.
self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", (event) => {
  event.waitUntil(Promise.all([
    caches.delete("abonman-shell-v1"),
    self.registration.unregister(),
  ]));
});
