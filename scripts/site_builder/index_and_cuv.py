"""网站介绍首页、66 卷查经目录、和合本按章 JSON 与 /cuv/ 静态 SEO 页生成。"""
import json
import re
import urllib.parse

from site_builder.common import (
    APP_RES,
    BOOKS,
    BY_ID,
    CUV,
    OUT,
    PUBLISHER,
    SITE,
    esc,
    jsonld,
    page,
    slug,
    study_url,
    w,
)


def build_bible():
    n = 0
    for b in BOOKS:
        d = json.loads((CUV / f"{b['id']}.json").read_text(encoding="utf-8"))
        for i, vs in enumerate(d["chapters"], 1):
            p = OUT / "bible" / b["id"] / f"{i}.json"
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(json.dumps(vs, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
            n += 1
    return n


def build_index_pages(all_lessons):
    by_book = {}
    for b, c, stem, meta in all_lessons:
        by_book.setdefault(b["id"], []).append((c, meta))

    def grid(testament):
        cells = []
        for b in BOOKS:
            if b["testament"] != testament:
                continue
            n = len(by_book.get(b["id"], []))
            if n:
                cells.append(f'<a href="/study/{slug(b["id"])}/">{esc(b["name"])}<small>{n} 课</small></a>')
            else:
                cells.append(f'<span>{esc(b["name"])}<small>还没有</small></span>')
        return '<div class="grid">' + "".join(cells) + "</div>"

    n_books = len(by_book)
    body = (f'<h1>查经目录</h1><p class="lead">共 {len(all_lessons)} 课，覆盖 {n_books} 卷。默认一章一课；'
            '每课有三种看法：<b>讲义</b>（带领者备课）、<b>现场版</b>（聚会时手机上用）、<b>并排版</b>（左边经文、右边讲义）。</p>'
            f'<h2>旧约</h2>{grid("旧约")}<h2>新约</h2>{grid("新约")}')
    w(OUT / "study" / "index.html",
      page("查经目录 · 查到", f"查到小组查经：{len(all_lessons)} 课，覆盖圣经 {n_books} 卷，一章一课，观察 · 解释 · 神学综合 · 应用。",
           "/study/", body))

    for bid, items in by_book.items():
        b = BY_ID[bid]
        rows = []
        for c, meta in items:
            sub = meta.get("subtitle") or ""
            idea = meta.get("bigIdea") or ""
            rows.append(f'<a class="ch" href="{study_url(bid, c)}"><b>第 {c} 章'
                        f'{"　" + esc(sub) if sub else ""}</b><span>{esc(idea)}</span></a>')
        body = (f'<p class="small"><a href="/study/">‹ 查经目录</a></p><h1>{esc(b["name"])}</h1>'
                f'<p class="lead">{len(items)} 课 · {esc(b["group"])}</p>' + "".join(rows))
        w(OUT / "study" / slug(bid) / "index.html",
          page(f"{b['name']}查经 · 全卷 {len(items)} 课小组查经讲义 · 查到",
               f"{b['name']}小组查经讲义，共 {len(items)} 课，一章一课，每课按观察 · 解释 · 神学综合 · 应用设计讨论问题，免费公开。",
               f"/study/{slug(bid)}/", body, extra_head=jsonld([{"@type": "BreadcrumbList", "itemListElement": [
                   {"@type": "ListItem", "position": 1, "name": "查经目录", "item": f"{SITE}/study/"},
                   {"@type": "ListItem", "position": 2, "name": b["name"], "item": f"{SITE}/study/{slug(bid)}/"}]}])))

    # 首页 = 介绍页（JOSHUA 2026-10-13「首页还是进行介绍，然后可以打开，打开就是匹配用户屏幕做正式网站的展示」）。
    # 右边的 iPad 只当预览（不能点进去操作），点「打开查到」或点 iPad → /app/ 全屏，按访客自己的屏幕排版。
    feats = [
        ("一章一课", f"{len(all_lessons)} 课，按「观察 · 解释 · 神学综合 · 应用」四步走，带领者拿来就能用。"),
        ("左边经文，右边查经", "和合本经文和讲义并排，题目引到的经文直接摊开，不用来回翻。"),
        ("写下领受", "「这段怎样指向基督」「圣灵光照了什么」随手记，还有笔记、四色重点、经节收藏。"),
        ("带组现场模式", "聚会时一题一屏，大字号，适合投屏或拿在手上带。"),
        ("日程与组员", "排好每周查哪一章、谁带领，组员名单一起管。"),
        ("网页和 App 同步", "登录后，网页上记的东西回到 iPhone / iPad / 安卓 App 里都在；不登录也能用，存在本机。"),
    ]
    feat_html = "".join(f'<div class="feat"><b>{esc(t)}</b><span>{esc(d)}</span></div>' for t, d in feats)
    home = f"""
<style>
.hero{{display:grid;grid-template-columns:minmax(280px,380px) 1fr;gap:44px;align-items:center;margin:28px 0 8px}}
.hero h1{{font-size:36px;margin:0 0 10px}}
.hero .lead{{font-size:17px}}
.go{{display:flex;align-items:center;justify-content:center;gap:8px;margin:22px 0 10px;padding:15px 20px;border-radius:14px;
  background:var(--amber);color:#2C2A24;font:600 18px/1.2 var(--sans);text-decoration:none;box-shadow:0 6px 16px rgba(184,128,27,.28)}}
.go:hover{{filter:brightness(1.05)}}
.go-note{{font-size:13px;color:var(--ink2);font-family:var(--sans);text-align:center;margin:0 0 16px}}
.store{{display:flex;gap:10px;margin:0 0 12px}}
.store a{{flex:1 1 0;min-width:0;display:flex;align-items:center;justify-content:center;gap:8px;text-decoration:none;border-radius:12px;padding:9px 10px;font-family:var(--sans);
  background:#1d1d1f;color:#fff}}
.store a.and{{background:var(--card);color:var(--ink);border:1px solid var(--edge)}}
.store a b{{display:block;font-size:15px;white-space:nowrap}} .store a small{{display:block;font-size:11px;opacity:.75}}
.store svg{{width:22px;height:22px;flex:none}}
.pad{{display:block;position:relative;background:#1d1d1f;border-radius:36px;padding:18px;box-shadow:0 30px 60px rgba(60,40,10,.22),inset 0 0 0 2px #3a3a3c;text-decoration:none;color:var(--ink)}}
.pad::before{{content:"";position:absolute;top:50%;left:8px;width:6px;height:6px;margin-top:-3px;border-radius:50%;background:#2c2c2e}}
.screen{{position:relative;overflow:hidden;border-radius:20px;background:var(--ground);padding:16px 18px 14px;display:flex;flex-direction:column;gap:12px}}
.pv-head{{display:flex;align-items:center;justify-content:space-between}}
.pv-title{{font-family:var(--song);font-weight:700;font-size:24px;line-height:1.1;color:var(--ink)}}
.pv-sub{{font-family:var(--sans);font-size:11px;color:var(--ink2)}}
.pv-cols{{display:grid;grid-template-columns:1fr 1.15fr;gap:12px}}
.pv-col{{display:flex;flex-direction:column;gap:9px;min-width:0}}
.pv-verse{{background:var(--card);border:1px solid var(--edge);border-radius:12px;padding:10px 12px}}
.pv-verse small{{display:block;font-size:10px;color:var(--amber-d);font-weight:600;margin-bottom:3px}}
.pv-verse p{{margin:0;font-size:12.5px;line-height:1.55;color:var(--ink)}}
.pv-hero{{background:var(--cd-hero-bg);color:var(--cd-hero-fg);border-radius:14px;padding:12px 13px}}
.pv-hero small{{display:inline-block;font-size:10px;padding:2px 8px;border-radius:999px;background:var(--cd-hero-pill-bg);margin-bottom:6px}}
.pv-hero b{{display:block;font-family:var(--song);font-size:16px;margin-bottom:3px}}
.pv-hero span{{display:block;font-size:11.5px;color:var(--cd-hero-sub);line-height:1.45}}
.pv-card{{background:var(--card);border:1px solid var(--edge);border-radius:12px;padding:11px 12px}}
.pv-card__h{{display:flex;align-items:center;justify-content:space-between;font-size:11.5px;font-weight:600;color:var(--amber-d);margin-bottom:6px}}
.pv-card p{{margin:0 0 6px;font-size:12px;line-height:1.55;color:var(--ink)}}
.pv-steps{{display:flex;flex-wrap:wrap;gap:5px;margin-top:4px}}
.pv-steps span{{font-size:10.5px;padding:3px 8px;border-radius:999px;background:var(--amber-bg);color:var(--amber-d);font-weight:600}}
.pv-tabbar{{display:flex;align-items:center;justify-content:space-around;max-width:260px;width:100%;margin:2px auto 0;padding:7px 10px;border-radius:999px;background:var(--cd-tabbar-bg);border:1px solid var(--cd-tabbar-border);color:var(--cd-tabbar-ink)}}
.pv-tabbar span{{display:inline-flex;align-items:center;justify-content:center;width:28px;height:24px;border-radius:999px}}
.pv-tabbar span.is-on{{background:var(--cd-tabbar-active-bg);color:var(--cd-tabbar-active-fg)}}
.pad .hint{{position:absolute;right:30px;bottom:28px;padding:8px 14px;border-radius:999px;background:rgba(29,29,31,.82);color:#fff;
  font:600 13px/1 var(--sans);opacity:0;transition:opacity .2s}}
.pad:hover .hint,.pad:focus .hint{{opacity:1}}
.tagline{{font-size:13px;color:var(--ink2);font-family:var(--sans);margin-top:10px;text-align:center}}
.feats{{display:grid;grid-template-columns:repeat(3,1fr);gap:14px;margin:40px 0 8px}}
.feat{{background:var(--card);border:1px solid var(--edge);border-radius:14px;padding:16px 18px}}
.feat b{{display:block;font-size:17px;margin-bottom:6px;text-wrap:balance}} .feat span{{font-size:14px;color:var(--ink2);line-height:1.6;text-wrap:pretty}}
.wrap.home{{max-width:84rem}}
@media (max-width:900px){{
  .hero{{grid-template-columns:1fr;gap:18px;margin-top:16px}}
  .hero h1{{font-size:30px}}
  .pad{{border-radius:22px;padding:10px}} .screen{{border-radius:12px;padding:12px}} .pv-cols{{grid-template-columns:1fr}} .pad::before,.pad .hint{{display:none}}
  .feats{{grid-template-columns:1fr 1fr;margin-top:28px}}
}}
@media (max-width:560px){{
  .feats{{grid-template-columns:1fr}}
  .store a small{{display:none}} .store svg{{width:18px;height:18px}}
}}
</style>
<div class="hero">
<div>
<h1>查到 · 小组查经</h1>
<p class="lead">给小组带领者和组员用的免费查经工具。{len(all_lessons)} 课，一章一课，按「观察 · 解释 · 神学综合 · 应用」走。讲义全部公开，不用注册就能用。</p>
<a class="go" href="/web/"><span>网页版直接使用</span><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m9 18 6-6-6-6"/></svg></a>
<p class="go-note">手机 App 同款体验，按你的屏幕排版；手机、平板、电脑都能用</p>
<div class="store">
<a href="https://apps.apple.com/app/id6815240486"><svg viewBox="0 0 24 24" fill="currentColor"><path d="M16.4 12.6c0-2.6 2.1-3.8 2.2-3.9-1.2-1.8-3.1-2-3.7-2-1.6-.2-3.1.9-3.9.9-.8 0-2-.9-3.4-.9-1.7 0-3.3 1-4.2 2.6-1.8 3.1-.5 7.7 1.3 10.2.8 1.2 1.8 2.6 3.1 2.6 1.3-.1 1.7-.8 3.3-.8 1.5 0 1.9.8 3.3.8 1.4 0 2.2-1.2 3.1-2.5 1-1.4 1.4-2.8 1.4-2.9 0 0-2.7-1-2.5-4.1zM13.9 4.9c.7-.9 1.2-2 1.1-3.2-1 0-2.3.7-3 1.6-.7.8-1.2 2-1.1 3.1 1.1.1 2.3-.6 3-1.5z"/></svg><span><small>iPhone / iPad</small><b>App Store</b></span></a>
<a class="and" href="/download"><svg viewBox="0 0 24 24" fill="#3DDC84"><path d="M17.5 9.4l1.6-2.8a.4.4 0 00-.7-.4l-1.6 2.8a9.8 9.8 0 00-8.6 0L6.6 6.2a.4.4 0 00-.7.4l1.6 2.8A9.4 9.4 0 003 16.8h18a9.4 9.4 0 00-3.5-7.4zM8 14.2a1 1 0 110-2 1 1 0 010 2zm8 0a1 1 0 110-2 1 1 0 010 2z"/></svg><span><small>Android 7.0+</small><b>安卓下载</b></span></a>
</div>
</div>
<div>
<a class="pad" href="/web/" aria-label="打开查到网页版"><div class="screen" aria-hidden="true">
  <div class="pv-head"><span class="pv-title">查到</span><span class="pv-sub">观察 · 解释 · 神学综合 · 应用</span></div>
  <div class="pv-cols">
    <div class="pv-col">
      <div class="pv-verse"><small>定盘经文 · 路加福音 24:27</small><p>于是从摩西和众先知起，凡经上所指着自己的话都给他们讲解明白了。</p></div>
      <div class="pv-hero"><small>继续上次查经</small><b>约翰福音 第 5 章</b><span>毕士大池旁的医治 · 接着查</span></div>
    </div>
    <div class="pv-col">
      <div class="pv-card"><div class="pv-card__h"><span>和合本经文</span><span>约翰福音 5:1–9</span></div><p>这事以后，到了犹太人的一个节期，耶稣就上耶路撒冷去……耶稣看见他躺着，知道他病了许久，就问他说：「你要痊愈吗？」</p></div>
      <div class="pv-card"><div class="pv-card__h"><span>归纳查经引导</span><span>4 步问题</span></div><p>1. 耶稣在提问之前先「看见」并「知道」什么？</p><div class="pv-steps"><span>观察</span><span>解释</span><span>神学综合</span><span>应用</span></div></div>
    </div>
  </div>
  <div class="pv-tabbar">
    <span class="is-on"><svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><path d="M4 10.6L12 3.8l8 6.8V19a1.5 1.5 0 0 1-1.5 1.5H14.3v-5.6H9.7v5.6H5.5A1.5 1.5 0 0 1 4 19Z"/></svg></span>
    <span><svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><rect x="4" y="4.5" width="4" height="15" rx="1"/><rect x="10" y="4.5" width="4" height="15" rx="1"/><path d="M16.2 5.2L20 18.9"/></svg></span>
    <span><svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><path d="M12 6.5C10.2 5.2 7.4 4.7 4.5 5v13c2.9-.3 5.7.2 7.5 1.5m0-13c1.8-1.3 4.6-1.8 7.5-1.5v13c-2.9-.3-5.7.2-7.5 1.5m0-13v13"/></svg></span>
    <span><svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><rect x="3.5" y="5" width="17" height="15.5" rx="2.5"/><path d="M3.5 9.5h17M8 3.5v3M16 3.5v3"/></svg></span>
    <span><svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><circle cx="12" cy="9.5" r="2.8"/><path d="M6.8 18.4a6.2 6.2 0 0 1 10.4 0"/></svg></span>
  </div>
</div><span class="hint">点开全屏使用</span></a>
<div class="tagline">iPad 上的样子 · 点一下全屏打开</div>
</div>
</div>
<div class="feats">{feat_html}</div>
<section class="stance">
<h2>工具只做参考</h2>
<p class="lead">智能工具能帮我们更方便地查找资料、提供线索，却不能叫人认识神。真正的生命来自上帝（约 3:16）、来自基督耶稣的救赎（弗 1:7）、来自圣灵的感动（约 16:13）。</p>
<p class="small">「你们查考圣经……然而，你们不肯到我这里来得生命。」约翰福音 5:39-40 · <a href="/method/">我们的理念与方法</a> · <a href="/study/">讲义目录（可打印）</a></p>
</section>
"""
    # Google Search Console 所有权验证（网址前缀资源 https://cd.askbible.me/，2026-10-07），删了会掉验证
    gsc = '<meta name="google-site-verification" content="0-BRZ7dJAqz5VXt33ZjnCXApftSk23B4yBaXIsjpOb4">'
    # Bing Webmaster Tools 所有权验证（2026-10-13），删了会掉验证
    gsc += '<meta name="msvalidate.01" content="58B4F8DF49D63A755F25C297D8483A5B">'
    w(OUT / "index.html", page("查到 · 小组查经", "查到：免费的小组查经工具，讲义全部公开，一章一课，观察 · 解释 · 神学综合 · 应用。", "/", home,
                               extra_head=gsc + '<meta name="apple-itunes-app" content="app-id=6815240486">' + jsonld([
                                   {"@type": "WebSite", "name": "查到", "alternateName": "查到 · 小组查经", "url": f"{SITE}/", "inLanguage": "zh-Hans"},
                                   PUBLISHER,
                                   {"@type": "MobileApplication", "name": "查到", "operatingSystem": "iOS, Android",
                                    "applicationCategory": "EducationApplication", "url": "https://apps.apple.com/app/id6815240486",
                                    "offers": {"@type": "Offer", "price": "0", "priceCurrency": "USD"}}]), wrap_cls=" home"))

    w(OUT / "404.html", page("找不到这一页 · 查到", "", "/404",
                             '<h1>找不到这一页</h1><p class="lead">可能地址打错了，或这一章还没有查经。</p>'
                             '<div class="cta"><a class="p" href="/study/">查经目录</a><a href="/">首页</a></div>'))


BIBLE_PAGE = r"""
<h1 id="t">圣经</h1>
<p class="small">和合本（简体）· <select id="sel" aria-label="选择书卷章"></select> <a id="les" hidden></a> · <a href="/cuv/">按卷浏览 ›</a></p>
<div id="vs" class="vs"></div>
<p class="cta"><a id="pv" href="#">‹ 上一章</a><a id="nx" href="#">下一章 ›</a></p>
<style>
.vs{background:var(--card);border:1px solid var(--edge);border-radius:12px;padding:14px 18px;font-size:18px;line-height:1.9;text-wrap:pretty}
.vs span sup{font-family:var(--sans);font-size:11px;color:var(--ink2);margin:0 3px 0 6px;white-space:nowrap;font-variant-numeric:oldstyle-nums tabular-nums}
.vs span.hit{background:var(--amber-bg)}
select{font:inherit;font-size:14px;background:var(--card);color:var(--ink);border:1px solid var(--edge);border-radius:8px;padding:3px 6px}
</style>
<script>
(function(){
var B=__BOOKS__, L=__LESSONS__, BK={}; B.forEach(function(b,i){b.i=i;BK[b.id]=b});
var sel=document.getElementById('sel'), out=document.getElementById('vs');
sel.innerHTML=B.map(function(b){var o='';for(var i=1;i<=b.chapters;i++)o+='<option value="'+b.id+'.'+i+'">'+b.name+' '+i+'</option>';return o}).join('');
function esc(s){return s.replace(/[&<>]/g,function(c){return{'&':'&amp;','<':'&lt;','>':'&gt;'}[c]})}
var MERGED_RE=/^[\s]*(?:[并並併][于於]上[节節][。.]?|[（(][见見]上[节節][）)][。.]?)[\s]*$/;
function go(){
  var m=(location.hash.slice(1)||'GEN.1').match(/^([A-Z0-9]{3})(?:\.(\d+))?(?:\.(\d+))?(?:-(?:\d+\.)?(\d+))?/);
  var b=m&&BK[m[1]]||B[0], c=Math.min(+(m&&m[2]||1),b.chapters), v=m&&m[3]?+m[3]:0, v2=m&&m[4]?+m[4]:v;
  sel.value=b.id+'.'+c;
  document.getElementById('t').textContent=b.name+' 第 '+c+' 章';
  document.title=b.name+' '+c+' 章 · 和合本 · 查到';
  var a=document.getElementById('les');
  if(L.indexOf(b.id+'.'+c)>=0){a.href='/study/'+b.id.toLowerCase()+'/'+c;a.textContent='这一章有查经 ›';a.hidden=false}else a.hidden=true;
  var p=c>1?[b,c-1]:(b.i>0?[B[b.i-1],B[b.i-1].chapters]:null), n=c<b.chapters?[b,c+1]:(b.i<B.length-1?[B[b.i+1],1]:null);
  document.getElementById('pv').href=p?'#'+p[0].id+'.'+p[1]:'#';
  document.getElementById('nx').href=n?'#'+n[0].id+'.'+n[1]:'#';
  out.textContent='…';
  fetch('/bible/'+b.id+'/'+c+'.json').then(function(r){return r.json()}).then(function(vs){
    var groups=[], primaryOf={};
    vs.forEach(function(x,i){
      var k=i+1;
      if(MERGED_RE.test(x)&&groups.length){
        var prev=groups[groups.length-1]; prev.end=k; primaryOf[k]=prev.start;
      }else{
        groups.push({start:k,end:k,text:x}); primaryOf[k]=k;
      }
    });
    out.innerHTML=groups.map(function(g){
      var lab=g.end>g.start?g.start+'-'+g.end:String(g.start);
      var on=v&&!(g.end<v||g.start>(v2||v));
      return '<span id="v'+g.start+'"'+(on?' class="hit"':'')+'><sup>'+lab+'</sup>'+esc(g.text)+'</span>';
    }).join('');
    var tv=v?(primaryOf[v]||v):0, e=tv&&document.getElementById('v'+tv); if(e)e.scrollIntoView({block:'center'}); else scrollTo(0,0);
  });
}
sel.onchange=function(){location.hash=sel.value};
addEventListener('hashchange',go); go();
})();
</script>
"""


def build_bible_page(all_lessons):
    books = [{k: b[k] for k in ("id", "name", "chapters")} for b in BOOKS]
    ids = [f"{b['id']}.{c}" for b, c, _, _ in all_lessons]
    body = (BIBLE_PAGE.replace("__BOOKS__", json.dumps(books, ensure_ascii=False, separators=(",", ":")))
            .replace("__LESSONS__", json.dumps(ids, separators=(",", ":"))))
    w(OUT / "bible" / "index.html", page("圣经 · 和合本 · 查到", "和合本（简体）圣经全文，按章阅读。", "/bible/", body))


# ── 和合本静态页 /cuv/<卷>/<章>（SEO，2026-10-13，OPEN-ITEMS #50）──────────────
CUV_CSS = """<style>
.crumb{font-family:var(--sans);font-size:14px;color:var(--ink2);margin-top:18px}
.crumb a{text-decoration:none}
.les{display:block;text-decoration:none;color:inherit;background:var(--amber-bg);border:1px solid var(--amber);border-radius:12px;padding:12px 16px;margin:14px 0 18px}
.les b{display:block;font-size:17px} .les span{font-size:14px;color:var(--ink2)}
.cv{background:var(--card);border:1px solid var(--edge);border-radius:12px;padding:6px 18px 10px;font-size:18px;line-height:1.95;text-wrap:pretty}
.cv h2{font-size:17px;margin:18px 0 4px;color:var(--amber-d);text-wrap:balance}
.cv p{margin:0 0 10px} .cv .q{margin:0;padding-left:1em;text-indent:-1em} .cv .q2{padding-left:2.5em}
.cv sup{font-family:var(--sans);font-size:11px;color:var(--ink2);margin:0 3px 0 4px;white-space:nowrap;font-variant-numeric:oldstyle-nums tabular-nums}
.chs{display:flex;flex-wrap:wrap;gap:6px;margin:10px 0}
.chs a{min-width:2.6em;text-align:center;text-decoration:none;font-family:var(--sans);font-size:14px;background:var(--card);border:1px solid var(--edge);border-radius:8px;padding:6px 4px}
.chs a.on{background:var(--amber);border-color:var(--amber);color:#2C2A24}
.chs a.l{border-color:var(--amber)}
</style>"""


def build_cuv_pages(all_lessons):
    heads = json.loads((APP_RES / "headings.json").read_text(encoding="utf-8"))
    paras = json.loads((APP_RES / "paragraphs.json").read_text(encoding="utf-8"))
    meta_of = {(b["id"], c): m for b, c, _, m in all_lessons}
    urls = []
    for bi, b in enumerate(BOOKS):
        u = "篇" if b["id"] == "PSA" else "章"
        chs = json.loads((CUV / f"{b['id']}.json").read_text(encoding="utf-8"))["chapters"]
        base = f"/cuv/{slug(b['id'])}/"

        def chip_row(cur=0):
            return '<div class="chs">' + "".join(
                f'<a href="{base}{i}"' + (' class="on"' if i == cur else (' class="l" title="有查经"' if (b["id"], i) in meta_of else ""))
                + f'>{i}</a>' for i in range(1, len(chs) + 1)) + "</div>"

        crumb_root = [{"@type": "ListItem", "position": 1, "name": "圣经和合本", "item": f"{SITE}/cuv/"},
                      {"@type": "ListItem", "position": 2, "name": b["name"], "item": f"{SITE}{base}"}]
        body = (f'<p class="crumb"><a href="/cuv/">圣经和合本</a> › {esc(b["name"])}</p>'
                f'<h1>{esc(b["name"])}（和合本）</h1><p class="lead">共 {len(chs)} {u}。'
                f'带框的{u}有小组查经讲义。</p>{chip_row()}')
        w(OUT / "cuv" / slug(b["id"]) / "index.html",
          page(f"{b['name']}全文 · 和合本 · 查到", f"{b['name']}和合本（简体）全文，共 {len(chs)} {u}，按{u}阅读，附小组查经讲义。",
               base, CUV_CSS + body, extra_head=jsonld([{"@type": "BreadcrumbList", "itemListElement": crumb_root}])))
        urls.append(base)

        hs, ps = heads.get(b["id"], {}), paras.get(b["id"], {})
        merged_re = re.compile(r"^[\s]*(?:[并並併][于於]上[节節][。.]?|[（(][见見]上[节節][）)][。.]?)[\s]*$")
        for c, vs in enumerate(chs, 1):
            # 诗篇的小标题自带「诗篇 23 – 」，标题里已经有了，去掉
            hmap = {h["v"]: re.sub(r"^诗篇\s*\d+\s*[–—-]\s*", "", h["zh"]) for h in hs.get(str(c), []) if h.get("zh")}
            kmap = {p["v"]: p["k"] for p in ps.get(str(c), [])}
            groups = []
            for v, t in enumerate(vs, 1):
                if merged_re.match(t) and groups:
                    groups[-1]["end"] = v
                else:
                    groups.append({"start": v, "end": v, "text": t})
            out, open_p = [], False
            for g in groups:
                v, end_v, t = g["start"], g["end"], g["text"]
                lab = f"{v}-{end_v}" if end_v > v else str(v)
                k = kmap.get(v, "")
                if v in hmap:
                    if open_p: out.append("</p>"); open_p = False
                    out.append(f"<h2>{esc(hmap[v])}</h2>")
                if k.startswith("q"):
                    if open_p: out.append("</p>"); open_p = False
                    out.append(f'<p class="q{" q2" if k in ("q2", "q3") else ""}"><sup>{lab}</sup>{esc(t)}</p>')
                    continue
                if k in ("p", "m") or not open_p:
                    if open_p: out.append("</p>")
                    out.append("<p>"); open_p = True
                out.append(f"<sup>{lab}</sup>{esc(t)}")
            if open_p: out.append("</p>")
            m = meta_of.get((b["id"], c))
            les = ""
            if m is not None:
                sub = re.sub(r"^一课走完[：:]", "", m.get("subtitle") or "").strip()
                idea = m.get("bigIdea") or ""
                les = (f'<a class="les" href="{study_url(b["id"], c)}"><b>这一{u}有小组查经讲义' + (f"：{esc(sub)}" if sub else "")
                       + f' ›</b><span>{esc(idea)}</span></a>')
            prev = (b, c - 1) if c > 1 else ((BOOKS[bi - 1], BOOKS[bi - 1]["chapters"]) if bi else None)
            nxt = (b, c + 1) if c < len(chs) else ((BOOKS[bi + 1], 1) if bi < len(BOOKS) - 1 else None)
            nav = '<p class="cta">' + (f'<a href="/cuv/{slug(prev[0]["id"])}/{prev[1]}">‹ {esc(prev[0]["name"])} {prev[1]}</a>' if prev else "") \
                + (f'<a href="/cuv/{slug(nxt[0]["id"])}/{nxt[1]}">{esc(nxt[0]["name"])} {nxt[1]} ›</a>' if nxt else "") \
                + f'<a href="/app/#/{b["id"]}/{c}">在网页版里读（可画重点、写笔记）›</a></p>'
            body = (f'<p class="crumb"><a href="/cuv/">圣经和合本</a> › <a href="{base}">{esc(b["name"])}</a> › 第 {c} {u}</p>'
                    f'<h1>{esc(b["name"])} 第 {c} {u}</h1>{les}<div class="cv">{"".join(out)}</div>{nav}'
                    f'<h2>{esc(b["name"])}其它{u}</h2>{chip_row(c)}')
            first = re.sub(r"\s+", "", "".join(g["text"] for g in groups[:3]))[:60]
            topics = "、".join(list(hmap.values())[:4])
            desc = f"{b['name']}第{c}{u}和合本经文" + (f"（{topics}）" if topics else "") + f"：{first}…"
            path = f"{base}{c}"
            oembed_href = f"{SITE}/oembed?url={urllib.parse.quote(SITE + path, safe='')}&format=json"
            cuv_alt = (
                f'<link rel="alternate" type="text/markdown" href="{SITE}/cuv/{slug(b["id"])}/{c}.md">'
                f'<link rel="alternate" type="application/json" href="{SITE}/bible/{b["id"]}/{c}.json">'
                f'<link rel="alternate" type="application/json+oembed" href="{oembed_href}">'
            )
            w(OUT / "cuv" / slug(b["id"]) / f"{c}.html",
              page(f"{b['name']} {c} {u}" + (f"：{topics}" if topics and len(topics) <= 18 else "") + " · 和合本 · 查到",
                   desc, path, CUV_CSS + body,
                   extra_head=cuv_alt + jsonld([{"@type": "BreadcrumbList", "itemListElement": crumb_root + [
                       {"@type": "ListItem", "position": 3, "name": f"第 {c} {u}", "item": f"{SITE}{path}"}]}])))
            urls.append(path)
    groups = []
    for t in ("旧约", "新约"):
        cells = "".join(f'<a href="/cuv/{slug(b["id"])}/">{esc(b["name"])}<small>{b["chapters"]} {"篇" if b["id"] == "PSA" else "章"}</small></a>'
                        for b in BOOKS if b["testament"] == t)
        groups.append(f'<h2>{t}</h2><div class="grid">{cells}</div>')
    w(OUT / "cuv" / "index.html",
      page("圣经和合本全文（简体）· 66 卷按章阅读 · 查到", "圣经和合本（简体）全文，旧约 39 卷、新约 27 卷，按章阅读，附小组查经讲义。", "/cuv/",
           '<h1>圣经和合本</h1><p class="lead">和合本（简体）全文，66 卷按章阅读。有小组查经讲义的章会在页面上方标出来。</p>' + "".join(groups)))
    return ["/cuv/"] + urls
