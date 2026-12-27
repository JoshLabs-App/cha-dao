/* cd.askbible.me 每页共用：分享按钮 + 课页三种版式切换。
 * build_site.py 原样拷到 cd-site/public/assets/site.js；页面里 window.__SITE 给出当前是哪一课哪一版。
 * 色彩统一引用 /assets/tokens.css（零野生硬编码色值）。 */
(function () {
  if (!document.querySelector('link[href^="/assets/tokens.css"]')) {
    var tk = document.createElement('link');
    tk.rel = 'stylesheet';
    tk.href = '/assets/tokens.css';
    document.head.insertBefore(tk, document.head.firstChild);
  }

  var S = window.__SITE || {};
  var isEmbed = /[?&]embed=(1|true)(?:&|$)/i.test(location.search);
  if (isEmbed) {
    document.documentElement.setAttribute('data-embed', '1');
  }
  var css = document.createElement('style');
  css.textContent =
    '.cd-bar{position:fixed;right:max(14px,env(safe-area-inset-right));bottom:max(18px,env(safe-area-inset-bottom));z-index:800;' +
    'display:flex;align-items:center;gap:2px;padding:4px;border-radius:999px;background:var(--cd-bar-bg);' +
    'border:1px solid var(--cd-hairline);box-shadow:var(--cd-bar-shadow);backdrop-filter:blur(8px);-webkit-backdrop-filter:blur(8px);' +
    'font:500 13px/1 "PingFang SC","Hiragino Sans GB","Microsoft YaHei",system-ui,sans-serif}' +
    '.cd-bar a,.cd-bar button{all:unset;cursor:pointer;padding:8px 11px;border-radius:999px;color:var(--cd-ink);white-space:nowrap}' +
    '.cd-bar a[aria-current]{background:var(--cd-amber-bg);color:var(--cd-amber-d);font-weight:600}' +
    '.cd-bar button.fav-on{color:var(--cd-amber-d)}' +
    '.cd-bar button.sh{background:var(--cd-amber);color:var(--cd-amber-ink);font-weight:600;margin-left:2px}' +
    '.cd-bar a:focus-visible,.cd-bar button:focus-visible{outline:2px solid var(--cd-amber)}' +
    '.cd-share{all:unset;cursor:pointer;font:inherit;color:var(--cd-amber-d);padding:2px 0}' +
    '.cd-toast{position:fixed;left:50%;bottom:90px;transform:translateX(-50%);z-index:1000;background:var(--cd-toast-bg);color:var(--cd-toast-fg);' +
    'padding:9px 16px;border-radius:999px;font:14px/1.3 system-ui,sans-serif;opacity:0;transition:opacity .2s;pointer-events:none;box-shadow:var(--cd-bar-shadow)}' +
    '.cd-toast.on{opacity:1}' +
    '@media(max-width:640px){.cd-bar.lesson{bottom:calc(64px + env(safe-area-inset-bottom))}' +
    '.cd-bar.live{right:auto;left:max(14px,env(safe-area-inset-left));bottom:calc(76px + env(safe-area-inset-bottom))}}' +
    '@media print{.cd-bar,.cd-toast{display:none}}';
  document.head.appendChild(css);

  function toast(t) {
    var el = document.createElement('div');
    el.className = 'cd-toast'; el.textContent = t;
    document.body.appendChild(el);
    void el.offsetHeight; el.classList.add('on');
    setTimeout(function () { el.classList.remove('on'); setTimeout(function () { el.remove(); }, 250); }, 1800);
  }

  function legacyShare() {
    var url = location.origin + location.pathname;
    var title = S.title || document.title;
    var text = S.v && S.v !== 'index' ? title + '（查到 · 小组查经）' : title;
    if (navigator.share) {
      navigator.share({ title: title, text: text, url: url }).catch(function () {});
      return;
    }
    var done = function () { toast('链接已复制，去粘贴给朋友吧'); };
    if (navigator.clipboard && window.isSecureContext) {
      navigator.clipboard.writeText(url).then(done, function () { prompt('复制这个链接：', url); });
    } else {
      prompt('复制这个链接：', url);
    }
  }

  var shareJsP = null;
  function loadShareModal() {
    if (window.cdShareModal) return Promise.resolve(window.cdShareModal);
    if (!shareJsP) {
      shareJsP = new Promise(function (ok, no) {
        var t = document.createElement('script');
        t.src = '/assets/share.js';
        t.onload = function () {
          if (window.cdShareModal) ok(window.cdShareModal);
          else no(new Error('share.js unavailable'));
        };
        t.onerror = function () { shareJsP = null; no(new Error('share.js load failed')); };
        document.head.appendChild(t);
      });
    }
    return shareJsP;
  }

  function share(opts) {
    var cfg = (opts && opts.book && opts.c) ? opts : (S.book && S.c ? { book: S.book, name: S.name, c: S.c, v: S.v || 'main' } : null);
    if (!cfg) {
      legacyShare();
      return;
    }
    loadShareModal().then(function (m) {
      m.open(cfg);
    }, function () {
      legacyShare();
    });
  }
  window.cdShare = share;

  /* ── 登录（可选）：和 App 同一个账号——askbible-sync（D-47），邮件确认登录 + 配对数字，不要验证码（D-267） ── */
  var API = 'https://sync.askbible.me';
  var TK = 'cd-sync-session';
  var REF = 978307200000;
  try { localStorage.removeItem('sb-tgobadhdylarhssudplc-auth-token'); } catch (e) {}  /* 旧 Supabase 会话已不用 */
  function sess() { try { return JSON.parse(localStorage.getItem(TK) || 'null'); } catch (e) { return null; } }
  function saveSess(v) { try { if (v) localStorage.setItem(TK, JSON.stringify(v)); else localStorage.removeItem(TK); } catch (e) {} }
  function deviceId() {
    try {
      var d = localStorage.getItem('cd-device-id');
      if (!d) { d = (crypto.randomUUID ? crypto.randomUUID() : String(Date.now()) + Math.random().toString(16).slice(2)); localStorage.setItem('cd-device-id', d); }
      return d;
    } catch (e) { return 'web'; }
  }
  function api(method, path, body, auth) {
    var h = { 'Content-Type': 'application/json' }, s = sess();
    if (auth && s && s.token) h.Authorization = 'Bearer ' + s.token;
    return fetch(API + path, { method: method, credentials: 'include', headers: h, body: body ? JSON.stringify(body) : undefined }).then(function (r) {
      return r.json().catch(function () { return {}; }).then(function (j) { j.status = r.status; return j; });
    });
  }
  function stripSsoTicket() {
    try {
      var hp = new URLSearchParams((location.hash || '').replace(/^#/, ''));
      var t = hp.get('sso');
      if (t) {
        hp.delete('sso');
        var nh = hp.toString();
        history.replaceState(null, '', location.pathname + location.search + (nh ? '#' + nh : ''));
        return /^[a-f0-9]{64}$/i.test(t) ? t.toLowerCase() : null;
      }
      var sp = new URLSearchParams(location.search || '');
      t = sp.get('sso');
      if (t) {
        sp.delete('sso');
        var ns = sp.toString();
        history.replaceState(null, '', location.pathname + (ns ? '?' + ns : '') + location.hash);
        return /^[a-f0-9]{64}$/i.test(t) ? t.toLowerCase() : null;
      }
    } catch (e) {}
    return null;
  }
  function syncSso() {
    var ticket = stripSsoTicket();
    var p = ticket
      ? api('POST', '/v1/auth/sso/exchange', { ticket: ticket, deviceId: deviceId(), platform: 'chadao-web' }, false).then(function (j) {
          if (j.ok && j.sessionToken && j.user) { saveSess({ token: j.sessionToken, user: j.user }); return j.user; }
          return null;
        }).catch(function () { return null; })
      : Promise.resolve(null);
    return p.then(function (u) {
      if (u) return u;
      return api('GET', '/v1/auth/sso', null, true).then(function (j) {
        if (j.ok && j.signedIn && j.sessionToken && j.user) {
          saveSess({ token: j.sessionToken, user: j.user });
          return j.user;
        }
        if (j.ok && !j.signedIn && (j.revoked || sess())) {
          saveSess(null);
        }
        return sess() ? sess().user : null;
      }).catch(function () { return sess() ? sess().user : null; });
    });
  }
  function maybeSignedIn() { var s = sess(); return !!(s && s.token); }
  /* 先探测 .askbible.me 根域共享 Cookie / #sso= 票据，再校验本机会话 */
  function user() {
    return syncSso().then(function (u) {
      if (u) return u;
      if (!maybeSignedIn()) return null;
      return api('GET', '/v1/auth/session', null, true).then(function (j) {
        if (j.status === 401) { saveSess(null); return null; }
        return j.user || (sess() && sess().user) || null;
      });
    });
  }
  /* 发登录邮件：回 { pendingId, pick }；邮件里只有「确认登录」按钮 */
  function sendLink(email) {
    return api('POST', '/v1/auth/otp/send', { email: email, app: 'chadao', link: true, locale: 'zh' }).then(function (j) {
      if (!j.ok) throw new Error(j.status === 429 ? '发得太频繁了，等一分钟再试。' : (j.error || '发送失败'));
      return j;
    });
  }
  /* 轮询一次：'ok' 已登进 / 'pending' 继续等 / 'expired' 失效 */
  function pollLink(pendingId) {
    return api('POST', '/v1/auth/otp/verify', { pendingId: pendingId, deviceId: deviceId(), platform: 'web' }).then(function (j) {
      if (j.status === 409 || j.status === 429 || j.status >= 500) return 'pending';
      if (j.ok && j.sessionToken) { saveSess({ token: j.sessionToken, user: j.user }); return 'ok'; }
      return 'expired';
    }, function () { return 'pending'; });
  }
  function signOut() {
    return api('POST', '/v1/auth/logout', {}, true).catch(function () {}).then(function () { saveSess(null); });
  }

  function readDoc() {
    return api('GET', '/v1/sync/chadao', null, true).then(function (r) {
      if (r.status === 401) { saveSess(null); throw new Error('未登录'); }
      if (!r.ok) throw new Error(r.error || '读取失败');
      var blobs = (r.doc && r.doc.blobs) || {}, u = blobs.userdata || null;
      var shape = u && ['marks', 'visits', 'chapterFavs', 'plans'].some(function (k) { return Array.isArray(u[k]); }) ? 'android' : 'ios';
      var toMs = shape === 'ios' ? function (x) { return x * 1000 + REF; } : function (x) { return x; };
      function norm(v) {
        var m = {};
        if (Array.isArray(v)) v.forEach(function (x) { m[x.bookId + '#' + x.chapter] = Object.assign({}, x, { updated: toMs(x.updated) }); });
        else if (v) Object.keys(v).forEach(function (k) { m[k] = Object.assign({}, v[k], { updated: toMs(v[k].updated) }); });
        return m;
      }
      var del = {}; Object.keys((u && u.deleted) || {}).forEach(function (k) { del[k] = toMs(u.deleted[k]); });
      return { blobs: blobs, u: u, shape: shape, favs: norm(u && u.chapterFavs), visits: norm(u && u.visits), deleted: del };
    });
  }
  function writeDoc(d) {
    var fromMs = d.shape === 'ios' ? function (x) { return (x - REF) / 1000; } : function (x) { return x; };
    function out(m) {
      var ks = Object.keys(m);
      if (d.shape === 'android') return ks.map(function (k) { return Object.assign({}, m[k], { updated: fromMs(m[k].updated) }); });
      var o = {}; ks.forEach(function (k) { o[k] = Object.assign({}, m[k], { updated: fromMs(m[k].updated) }); }); return o;
    }
    var u = Object.assign(d.shape === 'ios' ? { favorites: [], notes: [] } : {}, d.u || {});
    u.chapterFavs = out(d.favs); u.visits = out(d.visits);
    u.deleted = {}; Object.keys(d.deleted).forEach(function (k) { u.deleted[k] = fromMs(d.deleted[k]); });
    var blobs = Object.assign({}, d.blobs, { userdata: u });
    return api('PUT', '/v1/sync/chadao', { blobs: blobs }, true).then(function (r) {
      if (r.status === 401) { saveSess(null); throw new Error('未登录'); }
      if (!r.ok) throw new Error(r.error || '保存失败');
    });
  }
  function change(fn) {
    if (!maybeSignedIn()) return Promise.reject(new Error('未登录'));
    return readDoc().then(function (d) { fn(d); return writeDoc(d).then(function () { return d; }); });
  }
  var KEY = S.book ? S.book + '#' + S.c : '';
  function rec(extra) { return Object.assign({ bookId: S.book, bookName: S.name, chapter: S.c, updated: Date.now() }, extra || {}); }
  function toggleFav(on) {
    return change(function (d) {
      if (on) { d.favs[KEY] = rec(); delete d.deleted['chfav:' + KEY]; }
      else { delete d.favs[KEY]; d.deleted['chfav:' + KEY] = Date.now(); }
    });
  }
  function recordVisit() {
    try { var k = 'cd-v:' + KEY, t = +localStorage.getItem(k) || 0; if (Date.now() - t < 1800000) return; localStorage.setItem(k, Date.now()); } catch (e) {}
    change(function (d) { d.visits[KEY] = rec({ hasStudy: true }); delete d.deleted['visit:' + KEY]; }).catch(function () {});
  }
  window.cdAuth = { user: user, syncSso: syncSso, sendLink: sendLink, pollLink: pollLink, signOut: signOut, readDoc: readDoc, writeDoc: writeDoc, change: change, maybeSignedIn: maybeSignedIn };
  syncSso();
  document.addEventListener('visibilitychange', function () {
    if (document.visibilityState === 'visible') syncSso();
  });

  function mount() {
    if (isEmbed) return;
    if (S.base) {
      var bar = document.createElement('nav');
      bar.className = 'cd-bar lesson ' + S.v;
      bar.setAttribute('data-cd-src', 'scripts/site.js#mount');
      bar.setAttribute('aria-label', '版式、收藏与分享');
      [['main', '讲义', ''], ['live', '现场', '/live'], ['split', '并排', '/split']].forEach(function (x) {
        var a = document.createElement('a');
        a.href = S.base + x[2]; a.textContent = x[1];
        if (S.v === x[0]) a.setAttribute('aria-current', 'page');
        bar.appendChild(a);
      });
      var STAR_OUTLINE = '<svg style="display:inline-block;vertical-align:-1.5px" width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.95" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m12 3.6 2.55 5.17 5.7.83-4.12 4.02.97 5.68L12 16.62 6.9 19.3l.97-5.68-4.12-4.02 5.7-.83L12 3.6Z"/></svg>';
      var STAR_FILL = '<svg style="display:inline-block;vertical-align:-1.5px" width="13" height="13" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="m12 3.2 2.7 5.47 6.03.88-4.36 4.25 1.03 6L12 16.97 6.6 19.8l1.03-6L3.27 9.55l6.03-.88L12 3.2Z"/></svg>';
      var fav = document.createElement('button');
      fav.type = 'button'; fav.innerHTML = STAR_OUTLINE; fav.title = '收藏这一章（登录后和 App 同步）';
      fav.setAttribute('aria-label', '收藏这一章'); fav.setAttribute('aria-pressed', 'false');
      var on = false;
      function paint() {
        fav.innerHTML = on ? STAR_FILL : STAR_OUTLINE;
        fav.setAttribute('aria-pressed', String(on));
        fav.classList.toggle('fav-on', on);
      }
      fav.onclick = function () {
        if (!maybeSignedIn()) { location.href = '/account?next=' + encodeURIComponent(location.pathname); return; }
        on = !on; paint();
        toggleFav(on).then(function () { toast(on ? '已收藏，App 里同步后可见' : '已取消收藏'); },
          function (e) { on = !on; paint(); if (/未登录/.test(e.message)) location.href = '/account?next=' + encodeURIComponent(location.pathname); else toast('没存上，稍后再试'); });
      };
      bar.appendChild(fav);
      var b = document.createElement('button');
      b.className = 'sh'; b.type = 'button'; b.textContent = '分享';
      b.onclick = function () { share(); };
      bar.appendChild(b);
      document.body.appendChild(bar);
      try {
        var qs = new URLSearchParams(location.search);
        if (qs.get('share') === '1' && S.book && S.c) {
          share({ book: S.book, name: S.name, c: S.c, v: S.v || 'main', tab: qs.get('tab') || '' });
        }
      } catch (e) {}
      if (maybeSignedIn()) {
        readDoc().then(function (d) { on = !!d.favs[KEY]; paint(); recordVisit(); }).catch(function () {});
      }
      if (S.book && S.c) {
        var tdScr = document.createElement('script');
        tdScr.src = '/assets/tingdao-bar.js';
        tdScr.defer = true;
        document.body.appendChild(tdScr);
      }
      return;
    }
    var nav = document.querySelector('nav.top');
    if (nav) {
      var me = document.createElement('a');
      me.href = '/account'; me.textContent = maybeSignedIn() ? '我的' : '登录';
      nav.appendChild(me);
      var s = document.createElement('button');
      s.className = 'cd-share'; s.type = 'button'; s.textContent = '分享'; s.onclick = function () { share(); };
      nav.appendChild(s);
    }
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', mount); else mount();
  if (
    window.HTMLScriptElement &&
    HTMLScriptElement.supports &&
    HTMLScriptElement.supports('speculationrules') &&
    !document.querySelector('script[type="speculationrules"]')
  ) {
    var sr = document.createElement('script');
    sr.type = 'speculationrules';
    sr.textContent = JSON.stringify({
      prerender: [{
        where: {
          and: [
            { href_matches: '/*' },
            { not: { href_matches: '/account*' } },
            { not: { href_matches: '/app/*' } },
            { not: { href_matches: '/download*' } }
          ]
        },
        eagerness: 'moderate'
      }]
    });
    document.head.appendChild(sr);
  }
})();
