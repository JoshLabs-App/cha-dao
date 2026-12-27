// cd.askbible.me/oembed：标准 oEmbed 1.0 JSON 端点，支持任意第三方网站直接嵌入「查到」公开内容
const ORIGIN = 'https://cd.askbible.me';

const BOOK_NAMES = {
  gen: '创世记', exo: '出埃及记', lev: '利未记', num: '民数记', deu: '申命记',
  jos: '约书亚记', jdg: '士师记', rut: '路得记', '1sa': '撒母耳记上', '2sa': '撒母耳记下',
  '1ki': '列王纪上', '2ki': '列王纪下', '1ch': '历代志上', '2ch': '历代志下', ezr: '以斯拉记',
  neh: '尼希米记', est: '以斯帖记', job: '约伯记', psa: '诗篇', pro: '箴言',
  ecc: '传道书', sng: '雅歌', isa: '以赛亚书', jer: '耶利米书', lam: '耶利米哀歌',
  ezk: '以西结书', dan: '但以理书', hos: '何西阿书', jol: '约珥书', amo: '阿摩司书',
  oba: '俄巴底亚书', jon: '约拿书', mic: '弥迦书', nam: '那鸿书', hab: '哈巴谷书',
  zep: '西番雅书', hag: '哈该书', zec: '撒迦利亚书', mal: '玛拉基书',
  mat: '马太福音', mrk: '马可福音', luk: '路加福音', jhn: '约翰福音', act: '使徒行传',
  rom: '罗马书', '1co': '哥林多前书', '2co': '哥林多后书', gal: '加拉太书', eph: '以弗所书',
  php: '腓立比书', col: '歌罗西书', '1th': '帖撒罗尼迦前书', '2th': '帖撒罗尼迦后书',
  '1ti': '提摩太前书', '2ti': '提摩太后书', tit: '提多书', phm: '腓利门书', heb: '希伯来书',
  jas: '雅各书', '1pe': '彼得前书', '2pe': '彼得后书', '1jn': '约翰一书', '2jn': '约翰二书',
  '3jn': '约翰三书', jud: '犹大书', rev: '启示录'
};

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, HEAD, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type',
  'Cache-Control': 'public, max-age=3600',
};

function escAttr(s) {
  return String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
}

function clampDim(raw, fallback, min, max) {
  const n = Number(raw);
  if (!Number.isFinite(n) || n <= 0) return fallback;
  return Math.max(min, Math.min(max, Math.round(n)));
}

function inferTitle(targetUrl) {
  const path = targetUrl.pathname;
  let m = /^\/study\/([1-3]?[a-z]{2,3})\/(\d+)(?:\/(live|split))?\/?$/.exec(path);
  if (m) {
    const name = BOOK_NAMES[m[1]] || m[1].toUpperCase();
    const unit = m[1] === 'psa' ? '篇' : '章';
    const mode = m[3] === 'live' ? ' · 现场版' : m[3] === 'split' ? ' · 并排版' : '';
    return `${name} ${m[2]} ${unit}查经${mode} · 查到`;
  }
  m = /^\/cuv\/([1-3]?[a-z]{2,3})\/(\d+)\/?$/.exec(path);
  if (m) {
    const name = BOOK_NAMES[m[1]] || m[1].toUpperCase();
    const unit = m[1] === 'psa' ? '篇' : '章';
    return `${name} 第 ${m[2]} ${unit}（和合本）· 查到`;
  }
  if (path.startsWith('/app')) return '查到 · 小组查经';
  if (path.startsWith('/method')) return '查到 · 理念与方法';
  return '查到 · 免费归纳法小组查经';
}

function buildEmbedSrc(targetUrl) {
  const u = new URL(targetUrl.toString());
  u.searchParams.set('embed', '1');
  return u.toString();
}

export async function onRequest({ request }) {
  if (request.method === 'OPTIONS') {
    return new Response(null, { status: 204, headers: CORS });
  }
  if (request.method !== 'GET' && request.method !== 'HEAD') {
    return new Response(JSON.stringify({ error: 'Method Not Allowed' }), {
      status: 405,
      headers: { ...CORS, 'Content-Type': 'application/json; charset=utf-8', Allow: 'GET, HEAD, OPTIONS' },
    });
  }

  const reqUrl = new URL(request.url);
  const format = (reqUrl.searchParams.get('format') || 'json').toLowerCase();
  if (format !== 'json') {
    return new Response(JSON.stringify({ error: 'Only format=json is supported' }), {
      status: 501,
      headers: { ...CORS, 'Content-Type': 'application/json; charset=utf-8' },
    });
  }

  const rawTarget = (reqUrl.searchParams.get('url') || '').trim();
  let targetUrl;
  try {
    targetUrl = new URL(rawTarget);
  } catch {
    return new Response(JSON.stringify({ error: 'Missing or invalid url parameter' }), {
      status: 404,
      headers: { ...CORS, 'Content-Type': 'application/json; charset=utf-8' },
    });
  }
  if (targetUrl.origin !== ORIGIN || targetUrl.pathname.startsWith('/account')) {
    return new Response(JSON.stringify({ error: 'Target URL is not embeddable' }), {
      status: 404,
      headers: { ...CORS, 'Content-Type': 'application/json; charset=utf-8' },
    });
  }

  const width = clampDim(reqUrl.searchParams.get('maxwidth'), 760, 320, 1200);
  const height = clampDim(reqUrl.searchParams.get('maxheight'), 640, 300, 1200);
  const title = inferTitle(targetUrl);
  const embedSrc = buildEmbedSrc(targetUrl);
  const html = `<iframe src="${escAttr(embedSrc)}" title="${escAttr(title)}" width="${width}" height="${height}" style="border:0;border-radius:12px;width:100%;max-width:${width}px" loading="lazy" allowfullscreen></iframe>`;

  const payload = {
    type: 'rich',
    version: '1.0',
    provider_name: '查到',
    provider_url: `${ORIGIN}/`,
    title,
    width,
    height,
    html,
  };

  return new Response(request.method === 'HEAD' ? null : JSON.stringify(payload), {
    status: 200,
    headers: { ...CORS, 'Content-Type': 'application/json; charset=utf-8' },
  });
}
