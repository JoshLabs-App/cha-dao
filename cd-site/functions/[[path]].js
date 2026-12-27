// cd.askbible.me → R2 桶 chadao-media 的只读镜像（见 ../wrangler.toml）。
// 首页、/study/、/bible/、/method/ 是静态页，public/_routes.json 把它们排除在外，不进这里。
// /download（以及旧的 /download.html）出安卓下载页；桶里没有的路径交回 Pages 静态文件（public/404.html）。
const IMMUTABLE_PACK_RE = /^(?:v2\/)?pack\/assets\/.*-[A-Za-z0-9_-]{8}\.(?:js|css|woff2?)$/;
const NO_CACHE_KEYS = new Set([
  'pack/pack-manifest.json',
  'pack/pack-manifest-preview.json',
  'v2/pack/pack-manifest.json',
  'v2/pack/pack-manifest-preview.json',
  'version.json',
]);
const SHORT_REVALIDATE_KEYS = new Set([
  'pack/index.html',
  'pack/sw.js',
  'v2/pack/index.html',
  'v2/pack/sw.js',
  'v2/pack/shell-tabs.json',
  'download.html',
]);

function cacheControlFor(key) {
  if (IMMUTABLE_PACK_RE.test(key)) return 'public, max-age=31536000, immutable';
  if (NO_CACHE_KEYS.has(key)) return 'no-cache';
  if (SHORT_REVALIDATE_KEYS.has(key)) return 'public, max-age=60, must-revalidate';
  return 'public, max-age=3600, stale-while-revalidate=86400';
}

const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, HEAD, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type, Range, If-None-Match, If-Modified-Since',
};

export async function onRequest({ request, env, next, waitUntil }) {
  if (request.method === 'OPTIONS') {
    return new Response(null, { status: 204, headers: CORS_HEADERS });
  }
  if (request.method !== 'GET' && request.method !== 'HEAD') {
    return new Response('Method Not Allowed', { status: 405, headers: { ...CORS_HEADERS, Allow: 'GET, HEAD, OPTIONS' } });
  }
  const url = new URL(request.url);
  let key;
  try {
    key = decodeURIComponent(url.pathname.replace(/^\/+/, ''));
  } catch {
    return new Response('Bad Request', { status: 400 });
  }
  if (!key || key === 'download') key = 'download.html';
  if (key === 'privacy') key = 'privacy.html';
  if (key === 'favicon.ico') key = 'app-icon.png';

  const cc = cacheControlFor(key);
  const canEdgeCache =
    request.method === 'GET' &&
    cc !== 'no-cache' &&
    !request.headers.has('range') &&
    !request.headers.has('if-none-match') &&
    !request.headers.has('if-modified-since');
  const edgeCache = typeof caches !== 'undefined' ? caches.default : null;
  const cacheKey = new Request(url.toString(), { method: 'GET' });

  if (canEdgeCache && edgeCache) {
    const cached = await edgeCache.match(cacheKey);
    if (cached) return cached;
  }

  const obj = await env.MEDIA.get(key, { range: request.headers, onlyIf: request.headers });
  if (obj === null) return next();

  const headers = new Headers();
  obj.writeHttpMetadata(headers);
  if ((key.startsWith('pack/') || key.startsWith('v2/pack/')) && key.endsWith('.html')) {
    headers.set('content-type', 'application/octet-stream');
  }
  headers.set('etag', obj.httpEtag);
  headers.set('accept-ranges', 'bytes');
  headers.set('cache-control', cc);
  headers.set('access-control-allow-origin', '*');
  // 条件请求命中（If-None-Match）：R2 只回元数据，没有 body
  if (!('body' in obj)) return new Response(null, { status: 304, headers });

  let status = 200;
  if (request.headers.has('range') && obj.range) {
    const r = obj.range;
    const offset = r.suffix != null ? obj.size - r.suffix : (r.offset ?? 0);
    const length = r.suffix != null ? r.suffix : (r.length ?? obj.size - offset);
    headers.set('content-range', `bytes ${offset}-${offset + length - 1}/${obj.size}`);
    headers.set('content-length', String(length));
    status = 206;
  } else {
    headers.set('content-length', String(obj.size));
  }
  const resp = new Response(request.method === 'HEAD' ? null : obj.body, { status, headers });
  let finalResp = resp;
  if (key === 'download.html' && status === 200 && request.method === 'GET') {
    const rawHtml = await resp.text();
    let patchedHtml = rawHtml;
    if (!/rel=["']canonical["']/i.test(patchedHtml) || !/property=["']og:image["']/i.test(patchedHtml)) {
      const seoTags = [
        !/rel=["']canonical["']/i.test(patchedHtml) ? '<link rel="canonical" href="https://cd.askbible.me/download">' : '',
        '<meta property="og:type" content="website">',
        '<meta property="og:site_name" content="查到 · 小组查经">',
        '<meta property="og:title" content="下载查到 · 小组查经 · Chadao">',
        '<meta property="og:description" content="给小组长用的归纳法查经工具：读经、备课、带组、排期，一套做完。">',
        '<meta property="og:url" content="https://cd.askbible.me/download">',
        '<meta property="og:image" content="https://cd.askbible.me/app-icon.png">',
        '<meta name="twitter:card" content="summary">',
      ]
        .filter(Boolean)
        .join('\n');
      patchedHtml = /<\/head>/i.test(patchedHtml)
        ? patchedHtml.replace(/<\/head>/i, `${seoTags}\n</head>`)
        : `${seoTags}\n${patchedHtml}`;
    }
    const nextHeaders = new Headers(headers);
    nextHeaders.delete('content-length');
    nextHeaders.set('content-type', 'text/html; charset=utf-8');
    finalResp = new Response(patchedHtml, { status: 200, headers: nextHeaders });
  }
  if (canEdgeCache && edgeCache && status === 200 && typeof waitUntil === 'function') {
    waitUntil(edgeCache.put(cacheKey, finalResp.clone()).catch(() => {}));
  }
  return finalResp;
}
