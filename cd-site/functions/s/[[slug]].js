// cd.askbible.me/s/<book><ch>[/live|/split|/app|/read|/q]
// 66 卷 1,189 章组长短网址边缘 302 网关：纯内存路由表，零 R2 读取，不动 functions/[[path]].js。

const BOOKS = {
  gen: 50, exo: 40, lev: 27, num: 36, deu: 34, jos: 24, jdg: 21, rut: 4,
  '1sa': 31, '2sa': 24, '1ki': 22, '2ki': 25, '1ch': 29, '2ch': 36, ezr: 10, neh: 13,
  est: 10, job: 42, psa: 150, pro: 31, ecc: 12, sng: 8, isa: 66, jer: 52,
  lam: 5, ezk: 48, dan: 12, hos: 14, jol: 3, amo: 9, oba: 1, jon: 4,
  mic: 7, nam: 3, hab: 3, zep: 3, hag: 2, zec: 14, mal: 4,
  mat: 28, mrk: 16, luk: 24, jhn: 21, act: 28, rom: 16, '1co': 16, '2co': 13,
  gal: 6, eph: 6, php: 4, col: 4, '1th': 5, '2th': 3, '1ti': 6, '2ti': 4,
  tit: 3, phm: 1, heb: 13, jas: 5, '1pe': 5, '2pe': 3, '1jn': 5, '2jn': 1,
  '3jn': 1, jud: 1, rev: 22
};

const SLUG_RE = /^([1-3][a-z]{2}|[a-z]{3})-?([1-9]\d{0,2})(?:\/(live|split|app|read|q))?$/;

export async function onRequest(context) {
  const { request, params, next } = context;
  if (request.method !== 'GET' && request.method !== 'HEAD') {
    return new Response('Method Not Allowed', {
      status: 405,
      headers: { Allow: 'GET, HEAD' }
    });
  }

  const url = new URL(request.url);
  let raw;
  if (params && Array.isArray(params.slug)) {
    raw = params.slug.join('/');
  } else if (params && typeof params.slug === 'string') {
    raw = params.slug;
  } else {
    raw = url.pathname.replace(/^\/s\/?/i, '');
  }
  raw = raw.replace(/^\/+|\/+$/g, '').toLowerCase();

  const m = SLUG_RE.exec(raw);
  if (!m) return next();

  const book = m[1];
  const ch = Number(m[2]);
  const maxCh = BOOKS[book];
  if (!maxCh || ch < 1 || ch > maxCh) return next();

  let variant = m[3] || '';
  if (!variant) {
    const qv = (url.searchParams.get('v') || '').toLowerCase();
    if (qv === 'live' || qv === 'split' || qv === 'app' || qv === 'read' || qv === 'q') {
      variant = qv;
    }
  }

  let target;
  const isEmbed = /^(1|true)$/i.test(url.searchParams.get('embed') || '');
  if (variant === 'live') target = `/study/${book}/${ch}/live${isEmbed ? '?embed=1' : ''}`;
  else if (variant === 'split') target = `/study/${book}/${ch}/split${isEmbed ? '?embed=1' : ''}`;
  else if (variant === 'app') target = `/app/${isEmbed ? '?embed=1' : ''}#/${book.toUpperCase()}/${ch}`;
  else if (variant === 'read') target = `/cuv/${book}/${ch}${isEmbed ? '?embed=1' : ''}`;
  else if (variant === 'q') target = `/share/?b=${book}&c=${ch}&tab=member${isEmbed ? '&embed=1' : ''}`;
  else target = `/study/${book}/${ch}${isEmbed ? '?embed=1' : ''}`;

  return new Response(null, {
    status: 302,
    headers: {
      Location: target,
      'Access-Control-Allow-Origin': '*',
      'Cache-Control': 'public, max-age=3600',
      'X-Robots-Tag': 'noindex, nofollow'
    }
  });
}
