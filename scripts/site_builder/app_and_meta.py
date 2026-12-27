"""登录页 /account、分享页 /share/、网页版外壳 /app/、sitemap 与静态资源写出。"""
import datetime
import json
import re
import shutil
import subprocess

from site_builder.common import (
    APP_RES,
    BOOKS,
    BY_NAME,
    CUV,
    OUT,
    ROOT,
    SITE,
    WEB,
    head_tags,
    page,
    slug,
    study_url,
    w,
)

ACCOUNT_PAGE = r"""
<h1 id="h">登录</h1>
<div id="acct"><p class="lead">正在读取登录状态…</p></div>
<style>
.f{display:flex;flex-wrap:wrap;gap:8px;margin:0 0 12px}
.f input{flex:1 1 14rem;font:inherit;font-size:16px;padding:10px 12px;border-radius:10px;border:1px solid var(--edge);background:var(--card);color:var(--ink)}
.f button,.btn{font-family:var(--sans);font-size:15px;border-radius:999px;padding:10px 18px;border:1px solid var(--amber);background:var(--amber);color:#2C2A24;font-weight:600;cursor:pointer}
.btn.o{background:none;color:var(--amber-d);font-weight:500}
.err{color:#B3261E;font-size:14px}
.pk{text-align:center;margin:8px 0 12px}
.pk-n{font-family:var(--sans);font-size:44px;font-weight:700;line-height:1.1;color:var(--ink)}
</style>
<script>
(function(){
var box=document.getElementById('acct'), h=document.getElementById('h');
var LES=__LESSONS__;
var next=new URLSearchParams(location.search).get('next');
if(next&&!/^\/[^\/]/.test(next))next=null;
function esc(s){return String(s).replace(/[&<>"]/g,function(c){return{'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]})}
function link(r){var k=r.bookId+'.'+r.chapter;return LES.indexOf(k)>=0?'/study/'+r.bookId.toLowerCase()+'/'+r.chapter:'/bible/#'+k}
function list(m,n){var a=Object.keys(m).map(function(k){return m[k]}).sort(function(x,y){return y.updated-x.updated}).slice(0,n);
  if(!a.length)return '<p class="small">还没有。</p>';
  return a.map(function(r){return '<a class="ch" href="'+link(r)+'"><b>'+esc(r.bookName)+' 第 '+r.chapter+' 章</b><span>'+new Date(r.updated).toLocaleDateString('zh-CN')+'</span></a>'}).join('')}
function wait(){ if(window.cdAuth)return Promise.resolve(window.cdAuth);
  return new Promise(function(ok){var t=setInterval(function(){if(window.cdAuth){clearInterval(t);ok(window.cdAuth)}},50)}) }
function signedIn(A,u){
  if(next){location.replace(next);return}
  h.textContent='我的';
  var lead='<p class="lead">已登录：'+esc(u.email||'')+'。网页上收藏的章节、看过的课会和「查到」App 同步（App 里点「立即同步」或重新打开即可看到）。</p>';
  box.innerHTML=lead+'<p class="small">正在读取…</p>';
  A.readDoc().then(function(d){
    box.innerHTML=lead+
      '<h2>收藏的章</h2>'+list(d.favs,100)+'<h2>最近看过</h2>'+list(d.visits,20)+
      '<p style="margin-top:28px"><button class="btn o" id="out">退出登录</button></p>';
    document.getElementById('out').onclick=function(){A.signOut().then(function(){location.reload()})};
  },function(e){box.querySelector('.small').textContent='读取失败：'+e.message});
}
/* 只留邮箱登录（D-48），邮件里点「确认登录」再点配对数字，不要验证码（D-267） */
var poll=0, WK='chadao.web.pending-email-login.v1';
function form(A){
  box.innerHTML='<p class="lead">不登录也能看全部内容。登录后，网页上收藏的章节、看过的课会和「查到」App 同步——用的是 App 里同一个账号。</p>'+
    '<div class="f"><input id="em" type="email" autocomplete="email" placeholder="邮箱" aria-label="邮箱"><button id="send">发送登录邮件</button></div>'+
    '<div id="pk" class="pk" hidden><div class="pk-n"></div><p class="small">在邮件里点「确认登录」，再点这个数字</p></div>'+
    '<p class="err" id="er"></p>'+
    '<p class="small" style="margin-top:18px">不用设密码。第一次用这个邮箱，确认后就自动建好账号。</p>';
  var em=document.getElementById('em'), er=document.getElementById('er'), pk=document.getElementById('pk'), send=document.getElementById('send');
  send.onclick=function(){
    var e=em.value.trim(); if(!/^\S+@\S+\.\S+$/.test(e)){er.textContent='邮箱格式不对';return}
    er.textContent='发送中…'; send.disabled=true;
    A.sendLink(e).then(function(r){
      send.disabled=false; send.textContent='重新发送';
      er.textContent='登录邮件已发到 '+e+'，10 分钟内有效。';
      if(!r.pendingId||!r.pick){er.textContent='发送失败，请稍后再试。';return}
      var p={pendingId:r.pendingId,pick:r.pick,email:e,expiresAt:Date.now()+600000};
      try{localStorage.setItem(WK,JSON.stringify(p))}catch(x){}
      await_(p);
    },function(err){send.disabled=false; er.textContent=err.message||'发送失败，请稍后再试。'});
  };
  /* 切去邮箱再回来，手机浏览器常整页重载：等待记录存本机，回来接着等（看到 O-63） */
  function await_(p){
    var my=++poll;
    function end(){try{localStorage.removeItem(WK)}catch(x){}}
    em.value=p.email; send.textContent='重新发送'; er.textContent='登录邮件已发到 '+p.email+'，10 分钟内有效。';
    pk.hidden=false; pk.querySelector('.pk-n').textContent=String(p.pick);
    (function tick(){
      if(my!==poll)return;
      if(document.visibilityState==='hidden'){setTimeout(tick,500);return}
      A.pollLink(p.pendingId).then(function(st){
        if(my!==poll)return;
        if(st==='pending'){setTimeout(tick,2000);return}
        end();
        if(st==='ok'){A.user().then(function(u){if(u)signedIn(A,u);else location.reload()});return}
        pk.hidden=true; er.textContent='确认链接已失效，请重新发送。';
      });
    })();
  }
  var old=null; try{old=JSON.parse(localStorage.getItem(WK)||'null')}catch(x){}
  if(old&&old.pendingId&&old.expiresAt>Date.now())await_(old);
  em.onkeydown=function(ev){if(ev.key==='Enter')send.click()};
}
wait().then(function(A){
  if(!A.maybeSignedIn()){form(A);return}
  return A.user().then(function(u){ if(u)signedIn(A,u); else form(A); });
}).catch(function(){box.innerHTML='<p class="err">登录组件没加载上，检查一下网络后刷新。</p>'});
})();
</script>
"""


def build_account_page(all_lessons):
    ids = [f"{b['id']}.{c}" for b, c, _, _ in all_lessons]
    body = ACCOUNT_PAGE.replace("__LESSONS__", json.dumps(ids, separators=(",", ":")))
    html_ = page("登录 · 查到", "登录查到：和 App 同一个账号，收藏与最近看过双向同步。", "/account", body,
                 extra_head='<meta name="robots" content="noindex">')
    w(OUT / "account.html", html_)


def book_shorts():
    """build.py 里的书卷短名（「约」「林前」），网页外壳认经文出处要用。"""
    src = (ROOT / "scripts" / "build.py").read_text(encoding="utf-8")
    return dict(re.findall(r'"([1-3A-Z]{3})": \("[^"]+", "([^"]+)"\)', src))


def build_app():
    """网页版外壳 /app/：照 iPad App 的样子（决定见 DECISIONS「网站首页改成一台 iPad」）。
    课件用 App 自带的那一份（ios/ChaDao/Resources/lessons），按 /data/lessons/<卷>/<章>.json 摆。"""
    shorts = book_shorts()
    les, titles = {}, {}
    for f in sorted((APP_RES / "lessons").glob("*.json")):
        L = json.loads(f.read_text(encoding="utf-8"))
        p = L["passage"]
        b = BY_NAME.get(p["book"])
        if not b:
            continue
        c = p["start"]["chapter"]
        w(OUT / "data" / "lessons" / b["id"] / f"{c}.json", json.dumps(L, ensure_ascii=False, separators=(",", ":")))
        les.setdefault(b["id"], []).append(c)
        titles[f"{b['id']}.{c}"] = L.get("title", "")
    books = [{"id": b["id"], "name": b["name"], "short": shorts.get(b["id"], ""), "group": b["group"],
              "testament": b["testament"], "chapters": b["chapters"], "les": sorted(set(les.get(b["id"], [])))}
             for b in BOOKS]
    w(OUT / "data" / "index.json", json.dumps({"n": len(titles), "books": books, "t": titles},
                                              ensure_ascii=False, separators=(",", ":")))
    headings_data = json.loads((APP_RES / "headings.json").read_text(encoding="utf-8"))
    headings_zh = {
        bk: {ch: [{"v": h["v"], "zh": h["zh"]} for h in hs if h.get("zh")] for ch, hs in chs.items()}
        for bk, chs in headings_data.items()
    }
    w(OUT / "data" / "headings.json", json.dumps(headings_zh, ensure_ascii=False, separators=(",", ":")))
    paragraphs_data = json.loads((APP_RES / "paragraphs.json").read_text(encoding="utf-8"))
    w(OUT / "data" / "paragraphs.json", json.dumps(paragraphs_data, ensure_ascii=False, separators=(",", ":")))
    for b in BOOKS:
        bid = b["id"]
        w(
            OUT / "data" / "meta" / f"{bid}.json",
            json.dumps(
                {"h": headings_zh.get(bid, {}), "p": paragraphs_data.get(bid, {})},
                ensure_ascii=False,
                separators=(",", ":"),
            ),
        )
    # 搜索用：整本和合本一个文件（约 3.1MB，Cloudflare 自动压缩），第一次搜索时才取
    whole = {b["id"]: json.loads((CUV / f"{b['id']}.json").read_text(encoding="utf-8"))["chapters"] for b in BOOKS}
    w(OUT / "data" / "cuv.json", json.dumps(whole, ensure_ascii=False, separators=(",", ":")))
    # 英文对照：App 随包的 WEB（World English Bible，公有领域），同样按章拆
    for f in sorted((APP_RES / "web").glob("*.json")):
        d = json.loads(f.read_text(encoding="utf-8"))
        for i, vs in enumerate(d["chapters"], 1):
            w(OUT / "bible-en" / d["id"] / f"{i}.json", json.dumps(vs, ensure_ascii=False, separators=(",", ":")))
    shutil.copy(APP_RES / "Images" / "parchment.jpg", OUT / "assets" / "parchment.jpg")
    for f in ("app.css", "app.js", "user.js", "NotoSerifSC-Bold.woff2", "NotoSerifSC-Bold-core.woff2", "NotoSerifSC-Bold-ext.woff2"):
        src_f = ROOT / "scripts" / "app" / f
        if src_f.exists():
            shutil.copy(src_f, OUT / "assets" / f)

    # 听到（03听到）按卷分章音频索引：/data/tingdao/<BOOK>.json（66 卷零 404）
    td_path = ROOT / "data" / "tingdao-index.json"
    if td_path.exists():
        td_books = json.loads(td_path.read_text(encoding="utf-8")).get("books", {})
        empty_td = {"bk": "", "enBk": "", "chapters": {}, "bookLessons": []}
        for b in BOOKS:
            payload = td_books.get(b["id"], empty_td)
            w(OUT / "data" / "tingdao" / f"{b['id']}.json", json.dumps(payload, ensure_ascii=False, separators=(",", ":")))

    kernel_dist = ROOT / "kernel" / "dist-pack"
    if (kernel_dist / "index.html").exists():
        preload_tags = (
            '  <link rel="preload" href="/data/index.json" as="fetch" crossorigin>\n'
            '  <link rel="preconnect" href="https://sync.askbible.me" crossorigin>\n'
        )
        for mount_name in ("app", "web"):
            mount_out = OUT / mount_name
            if mount_out.exists():
                shutil.rmtree(mount_out)
            shutil.copytree(kernel_dist, mount_out)
            idx_html = (mount_out / "index.html").read_text(encoding="utf-8")
            if 'href="/data/index.json"' not in idx_html:
                idx_html = idx_html.replace("</head>", preload_tags + "</head>")
            w(mount_out / "index.html", idx_html)
            if mount_name == "web":
                mf_path = mount_out / "manifest.webmanifest"
                if mf_path.exists():
                    mf = json.loads(mf_path.read_text(encoding="utf-8"))
                    mf["start_url"] = "/web/#/"
                    mf["scope"] = "/web/"
                    w(mf_path, json.dumps(mf, ensure_ascii=False, indent=2) + "\n")
        static_pack_out = OUT / "v2-static" / "pack"
        if static_pack_out.exists():
            shutil.rmtree(static_pack_out)
        static_pack_out.parent.mkdir(parents=True, exist_ok=True)
        shutil.copytree(kernel_dist, static_pack_out)
    else:
        w(OUT / "app" / "index.html", """<!doctype html>
<html lang="zh-Hans">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<title>查到 · 小组查经</title>
""" + head_tags("查到 · 小组查经（网页版）", "查到网页版：和 iPad App 一样的排版，左边经文、右边查经，一章一课。", "/app/") + """
<meta name="theme-color" content="#FBF4E4">
<link rel="apple-touch-icon" href="/app-icon.png">
<meta name="apple-itunes-app" content="app-id=6815240486">
<link rel="stylesheet" href="/assets/app.css">
</head>
<body><div id="app"><div class="loading">正在打开…</div></div>
<script>window.__SITE={v:"app"}</script>
<script src="/assets/site.js"></script>
<script src="/assets/user.js"></script>
<script src="/assets/app.js"></script>
</body>
</html>
""")
    privacy_body = (
        '<h1>隐私政策</h1>'
        '<p class="lead">查到（cd.askbible.me）是一款免费的小组查经工具，没有广告，不追踪个人画像，不出售任何用户数据。</p>'
        '<h2>我们保存什么</h2>'
        '<p>如果你不登录，所有查经进度、经文划线、笔记与排期仅保留在你自己的设备本地；如果选择登录 AskBible 通行证账号，我们仅保存用于多设备同步的邮箱与查经记录。</p>'
        '<h2>联系我们</h2>'
        '<p>如有隐私或账号问题，请发送邮件至 <a href="mailto:hello@askbible.me">hello@askbible.me</a>。</p>'
    )
    w(OUT / "privacy.html", page("隐私政策 · 查到", "查到（cd.askbible.me）隐私政策与数据说明。", "/privacy", privacy_body))
    return len(titles)


def build_share_page():
    """独立分享页 /share/（单文件静态壳，noindex，inline 挂载 /assets/share.js）。"""
    html_ = r"""<!doctype html>
<html lang="zh-Hans">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<title>分享查经 · 查到</title>
<meta name="robots" content="noindex">
<meta name="description" content="查到小组查经分享：组长短网址与小组成员无剧透预备问题长图。">
<meta name="theme-color" content="#FBF4E4">
<link rel="icon" href="/app-icon.png">
<link rel="stylesheet" href="/assets/tokens.css">
<style>
:root{--ground:var(--cd-ground);--ink:var(--cd-ink);--ink2:var(--cd-ink-2);--amber-d:var(--cd-clay-text);--edge:var(--cd-edge)}
*{box-sizing:border-box}
body{margin:0;background:var(--ground);color:var(--ink);font-family:"PingFang SC","Hiragino Sans GB","Microsoft YaHei",system-ui,sans-serif;line-height:1.6;-webkit-font-smoothing:antialiased;text-spacing-trim:space-first;hanging-punctuation:first allow-end}
.sh-wrap{max-width:560px;margin:0 auto;padding:max(14px,env(safe-area-inset-top)) 14px max(40px,env(safe-area-inset-bottom))}
.sh-nav{display:flex;align-items:center;justify-content:space-between;gap:12px;margin:0 0 14px;font-size:14px;flex-wrap:wrap}
.sh-nav a{display:inline-flex;align-items:center;gap:4px;color:var(--amber-d);text-decoration:none;font-weight:500}
.sh-nav a:hover{text-decoration:underline}
.sh-nav .links{display:flex;gap:14px;align-items:center;flex-wrap:wrap}
.sh-foot{margin:20px 0 0;text-align:center;font-size:12.5px;color:var(--ink2)}
html[data-embed="1"] .sh-nav,html[data-embed="1"] .sh-foot{display:none!important}
html[data-embed="1"] .sh-wrap{padding-top:10px;padding-bottom:16px}
</style>
<script>if(/[?&]embed=(1|true)(?:&|$)/i.test(location.search))document.documentElement.setAttribute("data-embed","1");</script>
</head>
<body>
<div class="sh-wrap">
  <nav class="sh-nav" aria-label="快捷入口">
    <a id="sh-study-link" href="/study/"><svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M15 5.5 8.5 12 15 18.5"/></svg><span>打开本章查经讲义</span></a>
    <div class="links">
      <a id="sh-read-link" href="/cuv/">打开本章和合本经文</a>
      <a href="/study/">全部书卷</a>
    </div>
  </nav>
  <main id="share-root"></main>
  <footer class="sh-foot">查到 · 免费的小组查经工具 · 经文：和合本（简体）</footer>
</div>
<script>window.__SITE={v:"share",title:"分享查经 · 查到"}</script>
<script src="/assets/share.js"></script>
<script>
(function () {
  var qs = new URLSearchParams(location.search);
  var book = (qs.get('b') || qs.get('book') || '').trim();
  var ch = parseInt(qs.get('c') || qs.get('ch') || '0', 10) || 0;
  var tab = (qs.get('tab') || '').trim();
  var v = (qs.get('v') || 'main').trim();
  if ((!book || !ch) && location.hash) {
    var m = location.hash.replace(/^#\/?/, '').match(/^([1-3][a-zA-Z]{2}|[a-zA-Z]{3})[\/\-]?([1-9]\d{0,2})/);
    if (m) { book = m[1]; ch = parseInt(m[2], 10) || 0; }
  }
  var M = window.cdShareModal;
  var meta = M && M.resolveBook ? M.resolveBook(book) : null;
  var studyLink = document.getElementById('sh-study-link');
  var readLink = document.getElementById('sh-read-link');
  if (meta && ch >= 1 && ch <= meta.chapters) {
    var slug = meta.id.toLowerCase();
    var unit = meta.id === 'PSA' ? '篇' : '章';
    document.title = '分享 · ' + meta.name + ' ' + ch + ' ' + unit + ' · 查到';
    studyLink.href = '/study/' + slug + '/' + ch;
    var studySpan = studyLink.querySelector('span');
    if (studySpan) studySpan.textContent = '打开 ' + meta.name + ' ' + ch + ' ' + unit + ' 讲义';
    else studyLink.textContent = '打开 ' + meta.name + ' ' + ch + ' ' + unit + ' 讲义';
    readLink.href = '/cuv/' + slug + '/' + ch;
  }
  if (M) {
    M.mountInline(document.getElementById('share-root'), { book: book, c: ch, v: v, tab: tab });
  }
})();
</script>
</body>
</html>
"""
    w(OUT / "share" / "index.html", html_)


def build_meta(all_lessons, cuv_urls):
    day = lambda f: datetime.date.fromtimestamp(f.stat().st_mtime).isoformat()
    today = datetime.date.today().isoformat()
    lm = {study_url(b["id"], c): day(WEB / f"{stem}.html") for b, c, stem, _ in all_lessons}
    book_lm = {}
    for b, c, *_ in all_lessons:
        u = f"/study/{slug(b['id'])}/"
        book_lm[u] = max(book_lm.get(u, ""), lm[study_url(b["id"], c)])
    newest = max(lm.values())
    urls = [("/", today), ("/web/", today), ("/app/", today), ("/privacy", today), ("/mcp/", today), ("/study/", newest), ("/method/", None), ("/bible/", None)]
    urls += [(f"/method/{p.stem}", day(p)) for p in sorted((OUT / "method").glob("0*.html"))]
    urls += sorted(book_lm.items())
    urls += [(study_url(b["id"], c), lm[study_url(b["id"], c)]) for b, c, _, _ in all_lessons]
    urls += [(u, None) for u in cuv_urls]
    w(OUT / "sitemap.xml", '<?xml version="1.0" encoding="UTF-8"?>\n'
      '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
      + "".join(f"<url><loc>{SITE}{u}</loc>" + (f"<lastmod>{d}</lastmod>" if d else "") + "</url>\n" for u, d in urls)
      + "</urlset>\n")
    ai_bots = [
        "GPTBot", "OAI-SearchBot", "ChatGPT-User",
        "ClaudeBot", "Claude-Web", "Claude-SearchBot", "anthropic-ai",
        "PerplexityBot", "Google-Extended", "Googlebot", "Bingbot",
        "Applebot", "Applebot-Extended", "CCBot", "Meta-ExternalAgent", "Bytespider",
    ]
    robots_lines = []
    for bot in ai_bots:
        robots_lines.extend([f"User-agent: {bot}", "Allow: /", ""])
    robots_lines.extend([
        "User-agent: *",
        "Allow: /",
        "",
        f"Sitemap: {SITE}/sitemap.xml",
        f"# AI Discovery: {SITE}/llms.txt",
        f"# Full Index: {SITE}/llms-full.txt",
        f"# Remote MCP: {SITE}/.well-known/mcp.json",
        "",
    ])
    w(OUT / "robots.txt", "\n".join(robots_lines))
    # IndexNow 钥匙文件（scripts/indexnow.py 发布后推网址给 Bing 等用）
    key = re.search(r'KEY = "(\w+)"', (ROOT / "scripts" / "indexnow.py").read_text(encoding="utf-8")).group(1)
    w(OUT / f"{key}.txt", key)
    w(OUT / "healthz.txt", "ok\n")
    icon_src = ROOT / "docs" / "app-icon-1024.png"
    if icon_src.exists():
        icon_bytes = icon_src.read_bytes()
        for target_name in ("app-icon.png", "favicon.ico"):
            target_path = OUT / target_name
            if not target_path.exists():
                target_path.write_bytes(icon_bytes)
    # 静态内容不过 Functions（省调用、快）；/mcp 交由 functions/mcp.js 处理人机分流与 Worker 代理
    w(OUT / "_routes.json", json.dumps({"version": 1, "include": ["/*"],
      "exclude": ["/", "/index.html", "/favicon.ico", "/app-icon.png", "/account", "/account.html", "/privacy", "/privacy.html", "/share", "/share/*", "/study/*", "/bible/*", "/cuv/*", "/method/*", "/assets/*", "/app/*", "/web", "/web/*", "/v2-static/*", "/data/*", "/bible-en/*",
                  "/sitemap.xml", "/robots.txt", "/llms.txt", "/llms-full.txt", "/.well-known/*", "/404.html", "/healthz.txt", f"/{key}.txt"]}, indent=1))
    w(OUT / "_headers", "\n".join([
        "/account",
        "  X-Frame-Options: DENY",
        "  Content-Security-Policy: frame-ancestors 'none'",
        "  X-Robots-Tag: noindex, nofollow",
        "/account.html",
        "  X-Frame-Options: DENY",
        "  Content-Security-Policy: frame-ancestors 'none'",
        "  X-Robots-Tag: noindex, nofollow",
        "/study/*.md",
        "  Content-Type: text/markdown; charset=utf-8",
        "  Cache-Control: public, max-age=3600, stale-while-revalidate=86400",
        "/cuv/*.md",
        "  Content-Type: text/markdown; charset=utf-8",
        "  Cache-Control: public, max-age=3600, stale-while-revalidate=86400",
        "/llms.txt",
        "  Content-Type: text/plain; charset=utf-8",
        "/llms-full.txt",
        "  Content-Type: text/plain; charset=utf-8",
        "/app/assets/*",
        "  Cache-Control: public, max-age=31536000, immutable",
        "/web/assets/*",
        "  Cache-Control: public, max-age=31536000, immutable",
        "/assets/NotoSerifSC-Bold-core.woff2",
        "  Cache-Control: public, max-age=31536000, immutable",
        "/assets/NotoSerifSC-Bold-ext.woff2",
        "  Cache-Control: public, max-age=31536000, immutable",
        "/assets/NotoSerifSC-Bold.woff2",
        "  Cache-Control: public, max-age=31536000, immutable",
        "/assets/parchment.jpg",
        "  Cache-Control: public, max-age=2592000",
        "/assets/tokens.css",
        "  Cache-Control: public, max-age=3600, stale-while-revalidate=86400",
        "/assets/site.js",
        "  Cache-Control: public, max-age=3600, stale-while-revalidate=86400",
        "/assets/site-version.json",
        "  Cache-Control: no-cache",
        "/app/pack-manifest.json",
        "  Cache-Control: no-cache",
        "/app/sw.js",
        "  Cache-Control: no-cache",
        "/app/index.html",
        "  Cache-Control: public, max-age=0, must-revalidate",
        "/web/pack-manifest.json",
        "  Cache-Control: no-cache",
        "/web/sw.js",
        "  Cache-Control: no-cache",
        "/web/index.html",
        "  Cache-Control: public, max-age=0, must-revalidate",
        "/v2-static/pack/pack-manifest.json",
        "  Cache-Control: no-cache",
        "/v2-static/pack/pack-manifest-preview.json",
        "  Cache-Control: no-cache",
        "/v2-static/pack/index.html",
        "  Cache-Control: public, max-age=0, must-revalidate",
        "/v2-static/pack/assets/*",
        "  Cache-Control: public, max-age=31536000, immutable",
        "/bible/*",
        "  Cache-Control: public, max-age=2592000, stale-while-revalidate=86400",
        "/bible-en/*",
        "  Cache-Control: public, max-age=2592000, stale-while-revalidate=86400",
        "/data/meta/*",
        "  Cache-Control: public, max-age=86400, stale-while-revalidate=604800",
        "/data/lessons/*",
        "  Cache-Control: public, max-age=3600, stale-while-revalidate=86400",
        "/data/tingdao/*",
        "  Cache-Control: public, max-age=3600, stale-while-revalidate=86400",
        "/data/index.json",
        "  Cache-Control: public, max-age=300, stale-while-revalidate=86400",
        "/.well-known/apple-app-site-association",
        "  Content-Type: application/json; charset=utf-8",
        "  Cache-Control: public, max-age=3600",
        "/.well-known/assetlinks.json",
        "  Content-Type: application/json; charset=utf-8",
        "  Cache-Control: public, max-age=3600",
        "",
    ]))
    w(OUT / ".well-known" / "apple-app-site-association", json.dumps({
        "applinks": {
            "details": [
                {
                    "appIDs": ["AJ2998VZH6.app.joshlabs.chadao"],
                    "components": [
                        {"/": "/app/*"},
                        {"/": "/web/*"},
                        {"/": "/study/*"},
                        {"/": "/cuv/*"},
                        {"/": "/s/*"},
                    ],
                }
            ]
        }
    }, ensure_ascii=False, indent=2) + "\n")
    w(OUT / ".well-known" / "assetlinks.json", json.dumps([
        {
            "relation": ["delegate_permission/common.handle_all_urls"],
            "target": {
                "namespace": "android_app",
                "package_name": "app.joshlabs.chadao",
                "sha256_cert_fingerprints": [
                    "91:98:36:08:38:EB:2A:88:20:D4:A0:BF:7D:F0:35:A4:3F:4E:01:CD:9F:A1:8F:A8:FF:E0:54:A0:4C:54:7D:2F"
                ],
            },
        }
    ], ensure_ascii=False, indent=2) + "\n")
    for asset_name in ("tokens.css", "site.js", "tingdao-bar.js"):
        src_asset = ROOT / "scripts" / asset_name
        if src_asset.exists():
            shutil.copy(src_asset, OUT / "assets" / asset_name)
    ranges_file = ROOT / "scripts" / "app" / "font-ranges.json"
    tokens_out = OUT / "assets" / "tokens.css"
    if tokens_out.exists():
        extra_css = '@font-face{font-family:"ChaDao Song";src:url(/assets/NotoSerifSC-Bold.woff2) format("woff2");font-weight:400 900;font-display:swap}'
        if ranges_file.exists():
            ranges = json.loads(ranges_file.read_text(encoding="utf-8"))
            core_r = ranges.get("coreRange", "")
            ext_r = ranges.get("extRange", "")
            if core_r and ext_r:
                extra_css = (
                    f'@font-face{{font-family:"ChaDao Song";src:url(/assets/NotoSerifSC-Bold-ext.woff2) format("woff2");font-weight:400 900;font-display:swap;unicode-range:{ext_r}}}\n'
                    f'@font-face{{font-family:"ChaDao Song";src:url(/assets/NotoSerifSC-Bold-core.woff2) format("woff2");font-weight:400 900;font-display:swap;unicode-range:{core_r}}}'
                )
        tokens_out.write_text(tokens_out.read_text(encoding="utf-8") + "\n" + extra_css + "\n", encoding="utf-8")
    res = subprocess.run(
        ["node", str(ROOT / "scripts" / "build-share.mjs"), "--out", str(OUT / "assets" / "share.js")],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )
    if res.returncode != 0:
        raise RuntimeError(f"build-share.mjs 执行失败:\n{res.stderr or res.stdout}")
    pkg_ver = "1.1.0"
    pkg_file = ROOT / "package.json"
    if pkg_file.exists():
        pkg_ver = json.loads(pkg_file.read_text(encoding="utf-8")).get("version", pkg_ver)
    try:
        git_sha = subprocess.check_output(["git", "rev-parse", "--short", "HEAD"], cwd=ROOT, text=True).strip()
    except Exception:
        git_sha = "local"
    w(OUT / "assets" / "site-version.json", json.dumps({
        "version": pkg_ver,
        "gitSha": git_sha,
        "buildId": f"{pkg_ver}+{git_sha}",
    }, ensure_ascii=False, separators=(",", ":")) + "\n")
    return len(urls)
