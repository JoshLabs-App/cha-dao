#!/usr/bin/env python3
"""并排页：一页三栏——左边和合本，右边组长版与组员版并列。宽屏电脑上用这个备课。

窄屏退回三选一。全部在同一个文档里（不套 iframe），点右边正文里的出处，左边跟着翻。
文档版只在打印时用，不进这一页，只在顶栏留一个链接。

用法：python3 scripts/build-split.py series/约翰福音06
"""
import importlib.util as _u, json, re, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(Path(__file__).resolve().parent))
import scripture as SC


def _load(name, file):
    sp = _u.spec_from_file_location(name, str(ROOT / "scripts" / file))
    m = _u.module_from_spec(sp); sp.loader.exec_module(m); return m

BF = _load("bf", "build-flow.py")
CAT = json.loads((ROOT / "catalog.json").read_text(encoding="utf-8"))
HOME = CAT.get("home", "")
BIBLE = CAT.get("bible", "")
CUV = ROOT / "data" / "cuv"

CSS = """
/* build-flow 的 CSS 里有「手机外壳」那一套：宽屏时把 body 底色刷成桌面灰／近黑，
   衬托中间那台手机。并排页没有手机外壳，那条必须压掉，否则底色乱成两截。 */
@media(min-width:760px){
  body,:root[data-theme="dark"] body,:root:not([data-theme="light"]) body{background:var(--ground)}
}
.sp{--dock:0px}
html,body{overflow-x:hidden}
body{margin:0;background:var(--ground);color:var(--ink);font-family:var(--sans);
  font-size:1rem;line-height:1.62;-webkit-font-smoothing:antialiased;
  text-spacing-trim:space-first;hanging-punctuation:first allow-end}
h1,h2,h3,.bwrap .ct{text-wrap:balance}
html{font-size:16px}
html[data-fs="l"]{font-size:17.5px} html[data-fs="xl"]{font-size:19px}
*{box-sizing:border-box}
:focus-visible{outline:3px solid var(--leaf-d);outline-offset:2px}
.sp{display:flex;flex-direction:column;height:100dvh;overflow:hidden}
.tbar{flex:none;display:flex;align-items:center;gap:8px;flex-wrap:wrap;
  padding:9px 14px;padding-top:max(9px,env(safe-area-inset-top));
  border-bottom:1.5px solid var(--edge);background:var(--ground)}
.tbar h1{flex:1;min-width:8em;margin:0;font-size:.98rem;font-weight:800;
  overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.tbar a,.tbar button{flex:none;font-family:inherit;font-size:.75rem;font-weight:700;
  color:var(--ink2);background:var(--card);border:1.5px solid var(--edge);border-radius:99px;
  padding:6px 11px;text-decoration:none;cursor:pointer;white-space:nowrap;
  -webkit-tap-highlight-color:transparent}
.tbar button[aria-pressed="true"]{background:var(--amber);border-color:var(--amber);color:#2C2A24}
#vw[aria-pressed="false"]{background:var(--card);color:var(--ink2)}
.grp{display:flex;gap:4px}
.cols{flex:1;display:flex;min-height:0}
.col{flex:1;min-width:0;display:flex;flex-direction:column;border-right:1.5px solid var(--edge)}
.col:last-child{border-right:0}
.col>.lab{flex:none;font-size:.7rem;font-weight:800;letter-spacing:.06em;color:var(--ink3);
  padding:6px 16px 5px;border-bottom:1.5px solid var(--edge);background:var(--card)}
.col.c-les>.lab{color:var(--amber-d)} 
.col>.body{flex:1;overflow-y:auto;overflow-x:hidden;scrollbar-width:none;background:var(--ground);
  padding:0 16px calc(28px + env(safe-area-inset-bottom))}
.col>.body::-webkit-scrollbar{display:none}
.gut{display:none}
@media(max-width:899px){.col{display:none}.col.on{display:flex}}
@media(min-width:900px){.grp.tabs{display:none}
  /* 三栏之间可以拖 */
  .gut{display:block;flex:0 0 9px;cursor:col-resize;position:relative;
    background:var(--ground);-webkit-tap-highlight-color:transparent}
  .gut::after{content:"";position:absolute;top:0;bottom:0;left:3px;width:3px;border-radius:99px}
  .gut:hover::after,.gut.drag::after{background:var(--amber)}
  body.resizing{cursor:col-resize;user-select:none}
  .c-bib{flex:0 0 34%;min-width:220px} .c-les{flex:1;min-width:280px}}

/* 左栏经文 */
.bwrap .ct{font-size:1.18rem;font-weight:800;color:var(--ink);margin:12px 0 2px}
.bwrap .cs{font-size:.76rem;color:var(--ink3);margin:0 0 10px}
.bwrap .card{background:var(--card);border:1.5px solid var(--edge);border-radius:16px;
  padding:12px 15px;margin:0 0 10px}
.bnav{display:flex;gap:6px;align-items:center;margin:10px 0 0;position:sticky;top:0;
  background:var(--ground);padding:8px 0;z-index:5}
.bnav select,.bnav button{font-family:inherit;font-size:.8rem;font-weight:700;color:var(--ink);
  background:var(--card);border:1.5px solid var(--edge);border-radius:99px;padding:6px 10px;cursor:pointer}
.bnav select{flex:1;min-width:0}
.vs{font-family:var(--serif);font-size:1.06rem;line-height:1.9;color:var(--ink);margin:2px 0 0;
  -webkit-font-smoothing:auto;text-wrap:pretty}
.vs .v{display:block;padding:3px 8px;margin:0 -8px;border-radius:9px;scroll-margin-top:70px}
.vs .v.hit{background:var(--amber-bg);box-shadow:inset 3px 0 0 var(--amber)}
.vs sup{font-family:var(--sans);font-size:.66rem;font-weight:800;color:var(--amber-d);
  margin-right:4px;vertical-align:.34em;font-variant-numeric:oldstyle-nums tabular-nums}
.full{display:block;font-size:.75rem;color:var(--ink3);margin:14px 0 0}
.bhint{font-size:.8rem;color:var(--ink2);background:var(--card);border:1.5px solid var(--edge);
  border-radius:12px;padding:9px 12px;margin:0 0 10px}
.bhint b{color:var(--ink)} .bhint a{color:var(--amber-d);font-weight:700;white-space:nowrap}
/* 连动过去时闪一下，让眼睛知道跳到哪儿了 */
.lit{box-shadow:0 0 0 2px var(--amber);transition:box-shadow .2s}
"""

JS = r"""
var B=window.__B, BK={}; B.books.forEach(function(b){BK[b.id]=b});
var R=document.documentElement;
var sel=document.getElementById('bsel'), bp=document.getElementById('bprev'),
    bn=document.getElementById('bnext'), out=document.getElementById('bout'),
    bcol=document.getElementById('c-bib');
var cur=window.__START.split('.');
function esc(s){return s.replace(/[&<>]/g,function(c){
  return {'&':'&amp;','<':'&lt;','>':'&gt;'}[c]})}
function fill(){
  sel.innerHTML=B.books.map(function(b){
    var o=''; for(var i=1;i<=b.chapters;i++)
      o+='<option value="'+b.id+'.'+i+'">'+b.name+' '+i+'</option>';
    return o}).join('');
}
/* ── 三栏连动：左栏翻到哪一章，右边两栏就滚到讲这一章的地方 ── */
function bc(k){var m=String(k).match(/^([A-Z0-9]{3})\.(\d+)(?:\.(\d+))?/);
  return m?[m[1],+m[2],m[3]?+m[3]:0]:null}
function syncCols(key,except){
  var t=bc(key), hit=false; if(!t)return false;
  ['les'].forEach(function(k){
    var col=document.getElementById('c-'+k); if(!col||col===except)return;
    var box=col.querySelector('.body'), best=null, bd=1e9;
    col.querySelectorAll('a.rf[data-r]').forEach(function(a){
      var p=bc(a.dataset.r); if(!p||p[0]!==t[0]||p[1]!==t[1])return;
      var d=t[2]?Math.abs((p[2]||1)-t[2]):(p[2]||1);
      if(d<bd){bd=d;best=a}
    });
    if(!best)return;
    hit=true;
    var card=(best.closest&&best.closest('.q,.fc,.tier,.pit,.guard,.c,.hero'))||best;
    var y=box.scrollTop+card.getBoundingClientRect().top-box.getBoundingClientRect().top-12;
    box.scrollTop=Math.max(0,y);   /* 直接跳；隔着几千像素做平滑滚动只会让人晕 */
    card.classList.add('lit'); setTimeout(function(){card.classList.remove('lit')},1400);
  });
  return hit;
}

/* 右边两栏没有讲到这一章时，说清楚，并指出它是不是另有一课 */
function hint(id,c){
  var el=document.getElementById('bhint'), L=(window.__L||{})[id+'.'+c];
  if(L){el.innerHTML='这一章不在本课里，它自己是一课：<b>'+esc(L.n)+'</b> '+
    (L.u?'<a href="'+L.u+'" target="_blank" rel="noopener">打开并排版 ›</a>':''); el.hidden=false; return}
  el.textContent='本课没有讲到这一章——右边留在原处。'; el.hidden=false;
}

function draw(id,c,hi,except){
  var b=BK[id]; if(!b){return}
  var vs=B.t[id][c-1]; if(!vs){return}
  var h='<p class="ct">'+b.name+' 第 '+c+' 章</p><p class="cs">和合本（简体）· '+vs.length+
        ' 节</p><div class="card"><div class="vs">';
  vs.forEach(function(x,i){var n=i+1,on=hi&&n>=hi[0]&&n<=hi[1];
    h+='<span class="v'+(on?' hit':'')+'" id="bv'+n+'"><sup>'+n+'</sup>'+esc(x)+'</span>'});
  out.innerHTML=h+'</div></div>';
  sel.value=id+'.'+c; cur=[id,String(c)];
  var box=bcol.querySelector('.body');
  var h=document.getElementById('bhint'); if(h)h.hidden=true;
  if(!syncCols(id+'.'+c+(hi?'.'+hi[0]:''), except)) hint(id,c);
  if(hi){var e=document.getElementById('bv'+hi[0]);
    if(e){box.scrollTop = e.offsetTop - box.offsetTop - 90; return}}
  box.scrollTop=0;
}
function goRef(k,except){
  var m=k.match(/^([A-Z0-9]{3})(?:\.(\d+))?(?:\.(\d+))?(?:-(?:(\d+)\.)?(\d+))?$/);
  if(!m||!BK[m[1]]){window.open(window.__BIB+'#'+k,'_blank');return}
  var c=+(m[2]||1), v=m[3]?+m[3]:0, c2=m[4]?+m[4]:c, v2=m[5]?+m[5]:v;
  draw(m[1],c,v?[v,c2>c?9999:v2]:null,except);
  show('bib');
}
sel.onchange=function(){var p=sel.value.split('.');draw(p[0],+p[1],null)};
function step(d){
  var id=cur[0],c=+cur[1],b=BK[id],i=B.books.indexOf(b);
  if(c+d>=1&&c+d<=b.chapters)return draw(id,c+d,null);
  if(d<0&&i>0){var p=B.books[i-1];draw(p.id,p.chapters,null)}
  if(d>0&&i<B.books.length-1)draw(B.books[i+1].id,1,null);
}
bp.onclick=function(){step(-1)}; bn.onclick=function(){step(1)};

/* 出处：点一下左栏翻过去 */
document.addEventListener('click',function(e){
  var a=e.target.closest&&e.target.closest('a.rf'); if(!a)return;
  e.preventDefault();
  /* 点谁谁不动——只让另外两栏跟过去 */
  goRef(a.dataset.r, a.closest('.col'));
},true);

/* 三栏 / 窄屏三选一 */
var cols=[].slice.call(document.querySelectorAll('.col')),
    tabs=[].slice.call(document.querySelectorAll('.tabs button'));
function show(k){
  cols.forEach(function(c){c.classList.toggle('on',c.dataset.k===k)});
  tabs.forEach(function(b){b.setAttribute('aria-pressed',String(b.dataset.k===k))});
  if(window.innerWidth<900){try{localStorage.setItem('sp-k',k)}catch(e){}}
}
tabs.forEach(function(b){b.onclick=function(){show(b.dataset.k)}});
var k0='lead'; try{k0=localStorage.getItem('sp-k')||'lead'}catch(e){}
show(k0);

/* 课次：一处切，两栏一起走 */
var lt=[].slice.call(document.querySelectorAll('.lt button'));
function goLesson(i){
  document.querySelectorAll('.lesson').forEach(function(d){d.hidden=(+d.dataset.i!==i)});
  lt.forEach(function(b,j){b.setAttribute('aria-pressed',String(j===i))});
  document.querySelectorAll('.col>.body').forEach(function(x){x.scrollTop=0});
  try{localStorage.setItem('sp-l',String(i))}catch(e){}
}
lt.forEach(function(b,i){b.onclick=function(){goLesson(i)}});
var l0=0; try{l0=+(localStorage.getItem('sp-l')||0)||0}catch(e){}
goLesson(Math.min(l0,Math.max(lt.length-1,0)));

/* 字号 / 深浅 */
var FS=['','l','xl'];
document.getElementById('fs').onclick=function(){
  var i=(FS.indexOf(R.dataset.fs||'')+1)%3;
  if(FS[i])R.dataset.fs=FS[i]; else R.removeAttribute('data-fs');
  try{localStorage.setItem('sp-fs',FS[i])}catch(e){}};
/* ── 一个版本，两种密度；简化时每道题还能单独点开 ── */
var LES=document.getElementById('c-les'), vw=document.getElementById('vw'), VK='sp-v';
function setView(full){
  LES.dataset.v = full ? 'full' : 'brief';
  vw.setAttribute('aria-pressed',String(full)); vw.textContent = full ? '详细' : '简化';
  if(!full)LES.querySelectorAll('.q.open').forEach(function(q){
    q.classList.remove('open'); var b=q.querySelector('.peek'); if(b)b.textContent='看参考'});
  try{localStorage.setItem(VK,full?'1':'0')}catch(e){}
}
vw.onclick=function(){setView(vw.getAttribute('aria-pressed')!=='true')};
LES.querySelectorAll('.q').forEach(function(q){
  if(![].slice.call(q.children).some(function(c){return c.classList.contains('lead-only')}))return;
  q.classList.add('has');
  var b=document.createElement('button'); b.className='peek'; b.textContent='看参考';
  b.onclick=function(){b.textContent = q.classList.toggle('open') ? '收起' : '看参考'};
  q.querySelector('.qh').after(b);
});
var v0=true; try{v0=localStorage.getItem(VK)!=='0'}catch(e){}
setView(v0);

/* ── 两栏宽度可以手动拖，双击那根线复位 ── */
var COLS=['c-bib','c-les'], WK='sp-w';
function setW(w){COLS.forEach(function(id,i){
  var e=document.getElementById(id); if(e&&w[i])e.style.flex='0 0 '+Math.round(w[i])+'px'})}
function clearW(){COLS.forEach(function(id){var e=document.getElementById(id); if(e)e.style.flex=''});
  try{localStorage.removeItem(WK)}catch(e){}}
try{var sw=JSON.parse(localStorage.getItem(WK)||'null');
    if(sw&&sw.length===2&&innerWidth>=900)setW(sw)}catch(e){}
[].slice.call(document.querySelectorAll('.gut')).forEach(function(g){
  g.addEventListener('dblclick',clearW);
  g.addEventListener('pointerdown',function(ev){
    if(innerWidth<900)return;
    ev.preventDefault(); try{g.setPointerCapture(ev.pointerId)}catch(_){}
    g.classList.add('drag'); document.body.classList.add('resizing');
    var i=+g.dataset.i, wa=document.getElementById(COLS[i]).offsetWidth,
        wb=document.getElementById(COLS[i+1]).offsetWidth, x0=ev.clientX, MIN=170;
    var all=COLS.map(function(id){return document.getElementById(id).offsetWidth});
    function move(e){
      var d=Math.max(MIN-wa,Math.min(wb-MIN,e.clientX-x0));
      all[i]=wa+d; all[i+1]=wb-d; setW(all);
    }
    function up(){
      g.classList.remove('drag'); document.body.classList.remove('resizing');
      removeEventListener('pointermove',move); removeEventListener('pointerup',up);
      removeEventListener('pointercancel',up);
      try{localStorage.setItem(WK,JSON.stringify(all))}catch(e){}
    }
    addEventListener('pointermove',move); addEventListener('pointerup',up);
    addEventListener('pointercancel',up);
  });
});
addEventListener('resize',function(){if(innerWidth<900)COLS.forEach(function(id){
  var e=document.getElementById(id); if(e)e.style.flex=''})});

document.getElementById('th').onclick=function(){
  var d=R.dataset.theme==='dark'?'light':'dark'; R.dataset.theme=d;
  try{localStorage.setItem('sp-th',d)}catch(e){}};
try{var a=localStorage.getItem('sp-fs'); if(a)R.dataset.fs=a;
    var b2=localStorage.getItem('sp-th'); if(b2)R.dataset.theme=b2}catch(e){}

/* 换个问法 */
document.querySelectorAll('.alts').forEach(function(box){
  var h3=box.closest('.q').querySelector('h3');
  [].slice.call(box.children).forEach(function(b){b.onclick=function(){
    [].slice.call(box.children).forEach(function(x){x.classList.toggle('on',x===b)});
    h3.textContent=b.dataset.t||h3.dataset.base;
  }});
});

fill(); draw(window.__START.split('.')[0], +(window.__START.split('.')[1]||1), null);
"""


def build(series_dir, dest):
    sd = Path(series_dir); jd = sd / "json"
    S = json.loads((jd / "series.json").read_text(encoding="utf-8"))
    Ls = [json.loads((jd / f).read_text(encoding="utf-8")) for f in S["lessons"]]

    bodies, seen = [], {}
    for i, L in enumerate(Ls):
        h, _ = BF.lesson_html(L, i, SC.FULL.get(L["passage"]["book"]), seen)
        h = SC.linkify_html(h, SC.FULL.get(L["passage"]["book"]), seen,
                            SC.span_chapters(L["passage"]))
        h = h.replace('<div class="lesson"', f'<div class="lesson" data-i="{i}"', 1)
        bodies.append(h)

    def col(pre, html):
        # 同一份内容出现两次，id 要各自加前缀，免得撞车
        return re.sub(r'id="(l\d+s\d+)"', lambda m: f'id="{pre}-{m.group(1)}"', html)

    body = "".join(bodies)
    lead = col("A", body)

    books = {k.split(".")[0] for k in seen} | {SC.FULL.get(L["passage"]["book"]) for L in Ls}
    books = [b for b in SC.ORDER if b in books]
    meta = json.loads((CUV / "_books.json").read_text(encoding="utf-8"))["books"]
    meta = [b for b in meta if b["id"] in books]
    idx = {}
    for g in CAT.get("groups", []):
        for it in g["items"]:
            sd2 = it.get("series")
            if not sd2 or sd2 == sd.name: continue
            jd2 = ROOT / "series" / sd2 / "json"
            if not (jd2 / "series.json").exists(): continue
            S2 = json.loads((jd2 / "series.json").read_text(encoding="utf-8"))
            for fn in S2["lessons"]:
                L2 = json.loads((jd2 / fn).read_text(encoding="utf-8"))
                p2 = L2["passage"]; b2 = SC.FULL.get(p2["book"])
                if not b2: continue
                span = p2["end"]["chapter"] - p2["start"]["chapter"] + 1
                for ch in range(p2["start"]["chapter"], p2["end"]["chapter"] + 1):
                    k = f"{b2}.{ch}"
                    # 一章一课的优先于跨章合并的
                    if k not in idx or span < idx[k]["s"]:
                        idx[k] = {"n": L2["title"], "s": span,
                                  "u": it.get("split") or it.get("app") or ""}
    for v in idx.values(): v.pop("s", None)

    data = json.dumps({"books": meta,
                       "t": {b["id"]: json.loads((CUV / f'{b["id"]}.json').read_text(encoding="utf-8"))["chapters"]
                             for b in meta}}, ensure_ascii=False, separators=(",", ":"))

    p0 = Ls[0]["passage"]
    start = f'{SC.FULL.get(p0["book"])}.{p0["start"]["chapter"]}'
    it = next((i for g in CAT.get("groups", []) for i in g["items"]
               if i.get("series") == sd.name), {})
    home = f'<a href="{HOME}">‹ 目录</a>' if HOME else ""
    doc = f'<a href="{it["doc"]}" target="_blank" rel="noopener">打印稿</a>' if it.get("doc") else ""
    lt = ""
    if len(Ls) > 1:
        lt = ('<div class="grp lt">' + "".join(
            f'<button aria-pressed="{"true" if i==0 else "false"}">第 {i+1} 课</button>'
            for i in range(len(Ls))) + "</div>")
    full = (f'<a class="full" href="{BIBLE}" target="_blank" rel="noopener">'
            f'这里只装了本课引到的 {len(meta)} 卷 · 看和合本全本 ›</a>') if BIBLE else ""

    out = f"""<title>{BF.E(S["title"])} · 并排</title>
<style>{BF.CSS}{__import__("refui").css(__import__("refui").APP)}{CSS}</style>
<div class="sp">
<div class="tbar">{home}<h1>{BF.E(S["title"])} · 圣经并排</h1>
  {lt}
  <div class="grp tabs" role="group" aria-label="看哪一栏">
    <button data-k="bib">圣经</button><button data-k="memb">组员</button>
    <button data-k="lead">组长</button></div>
  <button id="vw" aria-pressed="true">详细</button>
  {doc}<button id="fs" title="字号">Aa</button><button id="th" title="深浅">◐</button></div>
<div class="cols">
  <div class="col c-bib" id="c-bib" data-k="bib"><div class="lab">和合本（简体）</div>
    <div class="body"><div class="bwrap">
      <div class="bnav"><button id="bprev">‹</button><select id="bsel" aria-label="选章"></select>
        <button id="bnext">›</button></div>
      <p class="bhint" id="bhint" hidden></p>
      <div id="bout"></div>{full}</div></div></div>
  <div class="gut" data-i="0" title="拖动调整宽度，双击复位"></div>
  <div class="col c-les" id="c-les" data-k="les" data-v="full"><div class="lab">课程</div>
    <div class="body">{lead}</div></div>
</div></div>
<script>window.__START={json.dumps(start)};window.__BIB={json.dumps(BIBLE)};
window.__B={data};window.__L={json.dumps(idx, ensure_ascii=False)};</script>
<script>{JS}</script>
"""
    dest = Path(dest); dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text(out, encoding="utf-8")
    print(f"已生成 {dest}（{len(Ls)} 课 · 左栏 {'/'.join(books)} · {len(out.encode()):,} 字节）")


if __name__ == "__main__":
    s = ROOT / (sys.argv[1] if len(sys.argv) > 1 else "series/约翰福音06")
    d = sys.argv[2] if len(sys.argv) > 2 else ROOT / "web" / (Path(s).name + "-并排版.html")
    build(s, d)
