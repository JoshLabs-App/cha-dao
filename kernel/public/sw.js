/* 查到 Web / Mac / Windows PWA 离线缓存（原生壳内不注册） */
const CACHE = 'chadao-kernel-v2';
const CORE = ['./', './index.html', './manifest.webmanifest'];
const IMMUTABLE_ASSET_RE = /\/assets\/.*-[A-Za-z0-9_-]{8}\.(?:js|css|woff2?)$/;
const BIBLE_CHAPTER_RE = /\/(?:bible|bible-en)\/[1-3A-Z]{2,3}\/\d+\.json$/;
const FONT_WOFF2_RE = /\/assets\/NotoSerifSC-Bold.*\.woff2$/;
const SWR_PATH_RE = /^\/(?:(?:app|web)\/(?:index\.html)?|data\/(?:index\.json|headings\.json|paragraphs\.json|cuv\.json|(?:meta|lessons|tingdao)\/.+))$/;

self.addEventListener('install', (e) => {
  self.skipWaiting();
  e.waitUntil(caches.open(CACHE).then((c) => c.addAll(CORE).catch(() => {})));
});

self.addEventListener('activate', (e) => {
  e.waitUntil(
    caches.keys().then((ks) => Promise.all(ks.filter((k) => k !== CACHE).map((k) => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', (e) => {
  const req = e.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin !== location.origin) return;

  if (url.pathname.endsWith('/pack-manifest.json') || url.pathname.endsWith('/site-version.json')) {
    e.respondWith(fetch(req, { cache: 'no-store' }).catch(() => caches.match(req)));
    return;
  }

  if (IMMUTABLE_ASSET_RE.test(url.pathname) || BIBLE_CHAPTER_RE.test(url.pathname) || FONT_WOFF2_RE.test(url.pathname)) {
    e.respondWith(
      caches.match(req).then((hit) => hit || fetch(req).then((res) => {
        if (res.ok) {
          const clone = res.clone();
          e.waitUntil(caches.open(CACHE).then((c) => c.put(req, clone)).catch(() => {}));
        }
        return res;
      }))
    );
    return;
  }

  if (SWR_PATH_RE.test(url.pathname)) {
    e.respondWith(
      caches.open(CACHE).then(async (cache) => {
        const hit = await cache.match(req);
        const net = fetch(req).then((res) => {
          if (res.ok) cache.put(req, res.clone()).catch(() => {});
          return res;
        }).catch(() => null);
        if (hit) {
          e.waitUntil(net);
          return hit;
        }
        return (await net) || (await cache.match('./index.html')) || Response.error();
      })
    );
    return;
  }

  e.respondWith(
    fetch(req).then((res) => {
      if (res.ok) {
        const clone = res.clone();
        e.waitUntil(caches.open(CACHE).then((c) => c.put(req, clone)).catch(() => {}));
      }
      return res;
    }).catch(() => caches.match(req).then((hit) => hit || caches.match('./index.html')))
  );
});
