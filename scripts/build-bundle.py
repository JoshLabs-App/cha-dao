#!/usr/bin/env python3
"""单文件打包：目录 + 全部课 + 和合本全本，装进一个 HTML。

为什么要它：每个 artifact 都是自包含的单文件，样式在每个页面里各存一份。
分成 22 个页面发，改一行样式就要重发 22 次。合成一个包，改样式只发 1 次。
这个包同时就是离线分发的母版——发给人的就是这一个文件。

用法：python3 scripts/build-bundle.py [输出.html]
"""
import importlib.util as _u, json, re, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(Path(__file__).resolve().parent))
import scripture as SC, refui


def _load(name, file):
    sp = _u.spec_from_file_location(name, str(ROOT / "scripts" / file))
    m = _u.module_from_spec(sp); sp.loader.exec_module(m); return m

BF = _load("bf", "build-flow.py")
BB = _load("bb", "build-bible.py")
CAT = json.loads((ROOT / "catalog.json").read_text(encoding="utf-8"))
CUV = ROOT / "data" / "cuv"

CSS = """
/* build-flow 的 CSS 带着「手机外壳」：宽屏时把 body 刷成桌面灰衬托手机。
   这里没有手机外壳，压掉。只能用 100dvh，不能用 height:100% —— 后者在 artifact 里塌成零高。 */
@media(min-width:760px){
  body,:root[data-theme="dark"] body,:root:not([data-theme="light"]) body{background:var(--ground)}
}
html,body{overflow-x:hidden}
html{font-size:16px}
html[data-fs="l"]{font-size:17.5px} html[data-fs="xl"]{font-size:19px}
body{margin:0;background:var(--ground);color:var(--ink);font-family:var(--sans);
  font-size:1rem;line-height:1.62;-webkit-font-smoothing:antialiased}
*{box-sizing:border-box}
.sp{display:flex;flex-direction:column;height:100dvh;overflow:hidden}
.tbar{flex:none;display:flex;align-items:center;gap:8px;flex-wrap:wrap;
  padding:9px 14px;padding-top:max(9px,env(safe-area-inset-top));
  border-bottom:1.5px solid var(--edge);background:var(--ground)}
.tbar select,.tbar button,.tbar a{font-family:inherit;font-size:.76rem;font-weight:700;
  color:var(--ink2);background:var(--card);border:1.5px solid var(--edge);border-radius:99px;
  padding:6px 11px;cursor:pointer;text-decoration:none;white-space:nowrap;
  -webkit-tap-highlight-color:transparent}
#pick{flex:1;min-width:9em;max-width:22em;font-weight:800;color:var(--ink)}
.tbar button[aria-pressed="true"]{background:var(--amber);border-color:var(--amber);color:#2C2A24}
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
  .gut{display:block;flex:0 0 9px;cursor:col-resize;position:relative;background:var(--ground)}
  .gut::after{content:"";position:absolute;top:0;bottom:0;left:3px;width:3px;border-radius:99px}
  .gut:hover::after,.gut.drag::after{background:var(--amber)}
  body.resizing{cursor:col-resize;user-select:none}
  .c-bib{flex:0 0 34%;min-width:220px} .c-les{flex:1;min-width:280px}}

.bwrap .ct{font-size:1.18rem;font-weight:800;color:var(--ink);margin:12px 0 2px}
.bwrap .cs{font-size:.76rem;color:var(--ink3);margin:0 0 10px}
.bwrap .card{background:var(--card);border:1.5px solid var(--edge);border-radius:16px;
  padding:12px 15px;margin:0 0 10px}
.bnav{display:flex;gap:6px;align-items:center;margin:10px 0 0;position:sticky;top:0;
  background:var(--ground);padding:8px 0;z-index:5}
.bnav select,.bnav button{font-family:inherit;font-size:.8rem;font-weight:700;color:var(--ink);
  background:var(--card);border:1.5px solid var(--edge);border-radius:99px;padding:6px 10px;cursor:pointer}
.bnav select{flex:1;min-width:0}
.vs{font-family:var(--serif);font-size:1.06rem;line-height:1.9;color:var(--ink);margin:2px 0 0}
.vs .v{display:block;padding:3px 8px;margin:0 -8px;border-radius:9px;scroll-margin-top:70px}
.vs .v.hit{background:var(--amber-bg);box-shadow:inset 3px 0 0 var(--amber)}
.vs sup{font-family:var(--sans);font-size:.66rem;font-weight:800;color:var(--amber-d);
  margin-right:4px;vertical-align:.34em}
.bhint{font-size:.8rem;color:var(--ink2);background:var(--card);border:1.5px solid var(--edge);
  border-radius:12px;padding:9px 12px;margin:0 0 10px}
.lit{box-shadow:0 0 0 2px var(--amber);transition:box-shadow .2s}
.sf{display:flex;gap:8px;margin:8px 0 10px}
.sf input{flex:1;min-width:0;font-family:inherit;font-size:1rem;padding:9px 12px;
  border:1.5px solid var(--edge);border-radius:14px;background:var(--card);color:var(--ink)}
.res{border:1.5px solid var(--edge);background:var(--card);border-radius:14px;padding:9px 12px;
  margin:0 0 7px;cursor:pointer}
.res .r{font-size:.74rem;font-weight:800;color:var(--amber-d)}
.res .x{font-family:var(--serif);font-size:.92rem;line-height:1.7}
.res mark{background:var(--amber-bg);color:inherit;padding:0 1px;border-radius:3px}
"""

JS = r"""
var B=window.__B, BK={}; B.books.forEach(function(b){BK[b.id]=b});
var R=document.documentElement,
    sel=document.getElementById('bsel'), out=document.getElementById('bout'),
    bcol=document.getElementById('c-bib'), LES=document.getElementById('c-les'),
    pick=document.getElementById('pick'), vw=document.getElementById('vw');
var cur=['GEN',1];
function esc(s){return s.replace(/[&<>]/g,function(c){
  return {'&':'&amp;','<':'&lt;','>':'&gt;'}[c]})}

/* ── 圣经栏 ── */
sel.innerHTML=B.books.map(function(b){var o='';
  for(var i=1;i<=b.chapters;i++)o+='<option value="'+b.id+'.'+i+'">'+b.name+' '+i+'</option>';
  return o}).join('');
function bc(k){var m=String(k).match(/^([A-Z0-9]{3})\.(\d+)(?:\.(\d+))?/);
  return m?[m[1],+m[2],m[3]?+m[3]:0]:null}
function draw(id,c,hi,except){
  var b=BK[id]; if(!b)return; var vs=B.t[id][c-1]; if(!vs)return;
  var h='<p class="ct">'+b.name+' 第 '+c+' 章</p><p class="cs">和合本（简体）· '+vs.length+
        ' 节</p><div class="card"><div class="vs">';
  vs.forEach(function(x,i){var n=i+1,on=hi&&n>=hi[0]&&n<=hi[1];
    h+='<span class="v'+(on?' hit':'')+'" id="bv'+n+'"><sup>'+n+'</sup>'+esc(x)+'</span>'});
  out.innerHTML=h+'</div></div>';
  sel.value=id+'.'+c; cur=[id,c];
  var hint=document.getElementById('bhint'); hint.hidden=true;
  var hit=syncLes(id+'.'+c+(hi?'.'+hi[0]:''), except);
  /* except===LES 表示是切课带过来的，本来就不该滚课程栏，不算「没讲到」 */
  if(!hit && except!==LES){
    var L=(window.__L||{})[id+'.'+c];
    hint.textContent = L ? ('这一章不在当前这一课里，它自己是一课：'+L)
                         : '本课没有讲到这一章——右边留在原处。';
    hint.hidden=false;
  }
  var box=bcol.querySelector('.body');
  if(hi){var e=document.getElementById('bv'+hi[0]);
    if(e){box.scrollTop=e.offsetTop-box.offsetTop-90; return}}
  box.scrollTop=0;
}
function syncLes(key,except){
  var t=bc(key); if(!t||LES===except)return false;
  var box=LES.querySelector('.body'), best=null, bd=1e9, vis=curLesson();
  vis.querySelectorAll('a.rf[data-r]').forEach(function(a){
    var p=bc(a.dataset.r); if(!p||p[0]!==t[0]||p[1]!==t[1])return;
    var d=t[2]?Math.abs((p[2]||1)-t[2]):(p[2]||1); if(d<bd){bd=d;best=a}});
  if(!best)return false;
  var card=(best.closest&&best.closest('.q,.fc,.tier,.pit,.guard,.c,.hero'))||best;
  box.scrollTop=Math.max(0,box.scrollTop+card.getBoundingClientRect().top-
    box.getBoundingClientRect().top-12);
  card.classList.add('lit'); setTimeout(function(){card.classList.remove('lit')},1400);
  return true;
}
sel.onchange=function(){var p=sel.value.split('.');draw(p[0],+p[1],null)};
function step(d){var b=BK[cur[0]],i=B.books.indexOf(b),c=cur[1];
  if(c+d>=1&&c+d<=b.chapters)return draw(cur[0],c+d,null);
  if(d<0&&i>0){var p=B.books[i-1];draw(p.id,p.chapters,null)}
  if(d>0&&i<B.books.length-1)draw(B.books[i+1].id,1,null)}
document.getElementById('bprev').onclick=function(){step(-1)};
document.getElementById('bnext').onclick=function(){step(1)};
document.addEventListener('click',function(e){
  var a=e.target.closest&&e.target.closest('a.rf'); if(!a)return;
  e.preventDefault();
  var m=a.dataset.r.match(/^([A-Z0-9]{3})(?:\.(\d+))?(?:\.(\d+))?(?:-(?:(\d+)\.)?(\d+))?$/);
  if(!m||!BK[m[1]])return;
  var c=+(m[2]||1), v=m[3]?+m[3]:0, c2=m[4]?+m[4]:c, v2=m[5]?+m[5]:v;
  draw(m[1],c,v?[v,c2>c?9999:v2]:null, a.closest('.col'));
  show('bib');
},true);

/* ── 全文搜索 ── */
var si=document.getElementById('q');
si.addEventListener('keydown',function(e){
  if(e.key!=='Enter')return;
  var q=si.value.trim(); if(q.length<2){out.innerHTML='<p class="cs">至少输入两个字。</p>';return}
  var hits=[],cap=120,stop=false;
  for(var i=0;i<B.books.length&&!stop;i++){var id=B.books[i].id,ch=B.t[id];
    for(var c=0;c<ch.length&&!stop;c++){var vs=ch[c];
      for(var v=0;v<vs.length;v++)if(vs[v].indexOf(q)>=0){
        hits.push([id,c+1,v+1,vs[v]]); if(hits.length>=cap){stop=true;break}}}}
  out.innerHTML='<p class="cs">'+(stop?'超过 ':'')+hits.length+' 处</p>'+hits.map(function(x){
    return '<div class="res" data-g="'+x[0]+'.'+x[1]+'.'+x[2]+'"><div class="r">'+
      BK[x[0]].name+' '+x[1]+':'+x[2]+'</div><div class="x">'+
      esc(x[3]).split(esc(q)).join('<mark>'+esc(q)+'</mark>')+'</div></div>'}).join('');
  out.querySelectorAll('.res').forEach(function(el){el.onclick=function(){
    var p=el.dataset.g.split('.');draw(p[0],+p[1],[+p[2],+p[2]])}});
  document.getElementById('bhint').hidden=true;
});

/* ── 课程：全部装在一个包里，一次显示一课 ── */
var LESSONS=[].slice.call(LES.querySelectorAll('.lesson'));
function curLesson(){return LESSONS[+pick.value]||LESSONS[0]}
function goLesson(i){
  i=Math.max(0,Math.min(LESSONS.length-1,i));
  LESSONS.forEach(function(d,j){d.hidden=(j!==i)});
  pick.value=i; LES.querySelector('.body').scrollTop=0;
  try{localStorage.setItem('bd-l',String(i))}catch(e){}
  var s=(window.__START||[])[i]; if(s){var p=s.split('.');draw(p[0],+p[1],null,LES)}
}
pick.onchange=function(){goLesson(+pick.value)};

/* ── 一个版本，两种密度；简化时每道题可单独点开 ── */
function setView(full){
  LES.dataset.v = full?'full':'brief';
  vw.setAttribute('aria-pressed',String(full)); vw.textContent = full?'详细':'简化';
  if(!full)LES.querySelectorAll('.q.open').forEach(function(q){
    q.classList.remove('open'); var b=q.querySelector('.peek'); if(b)b.textContent='看参考'});
  try{localStorage.setItem('bd-v',full?'1':'0')}catch(e){}
}
vw.onclick=function(){setView(vw.getAttribute('aria-pressed')!=='true')};
LES.querySelectorAll('.q').forEach(function(q){
  if(![].slice.call(q.children).some(function(c){return c.classList.contains('lead-only')}))return;
  q.classList.add('has');
  var b=document.createElement('button'); b.className='peek'; b.textContent='看参考';
  b.onclick=function(){b.textContent=q.classList.toggle('open')?'收起':'看参考'};
  q.querySelector('.qh').after(b);
});

/* ── 两栏切换 / 拖宽 / 字号 / 深浅 ── */
var cols=[].slice.call(document.querySelectorAll('.col')),
    tabs=[].slice.call(document.querySelectorAll('.tabs button'));
function show(k){
  cols.forEach(function(c){c.classList.toggle('on',c.dataset.k===k)});
  tabs.forEach(function(b){b.setAttribute('aria-pressed',String(b.dataset.k===k))});
  if(innerWidth<900){try{localStorage.setItem('bd-k',k)}catch(e){}}
}
tabs.forEach(function(b){b.onclick=function(){show(b.dataset.k)}});
var COLS=['c-bib','c-les'];
function setW(w){COLS.forEach(function(id,i){var e=document.getElementById(id);
  if(e&&w[i])e.style.flex='0 0 '+Math.round(w[i])+'px'})}
try{var sw=JSON.parse(localStorage.getItem('bd-w')||'null');
    if(sw&&sw.length===2&&innerWidth>=900)setW(sw)}catch(e){}
document.querySelectorAll('.gut').forEach(function(g){
  g.addEventListener('dblclick',function(){COLS.forEach(function(id){
    document.getElementById(id).style.flex=''}); try{localStorage.removeItem('bd-w')}catch(e){}});
  g.addEventListener('pointerdown',function(ev){
    if(innerWidth<900)return; ev.preventDefault();
    try{g.setPointerCapture(ev.pointerId)}catch(_){}
    g.classList.add('drag'); document.body.classList.add('resizing');
    var wa=document.getElementById(COLS[0]).offsetWidth,
        wb=document.getElementById(COLS[1]).offsetWidth, x0=ev.clientX, MIN=170,
        all=[wa,wb];
    function mv(e){var d=Math.max(MIN-wa,Math.min(wb-MIN,e.clientX-x0));
      all=[wa+d,wb-d]; setW(all)}
    function up(){g.classList.remove('drag'); document.body.classList.remove('resizing');
      removeEventListener('pointermove',mv); removeEventListener('pointerup',up);
      try{localStorage.setItem('bd-w',JSON.stringify(all))}catch(e){}}
    addEventListener('pointermove',mv); addEventListener('pointerup',up);
  });
});
var FS=['','l','xl'];
document.getElementById('fs').onclick=function(){
  var i=(FS.indexOf(R.dataset.fs||'')+1)%3;
  if(FS[i])R.dataset.fs=FS[i]; else R.removeAttribute('data-fs');
  try{localStorage.setItem('bd-fs',FS[i])}catch(e){}};
document.getElementById('th').onclick=function(){
  var d=R.dataset.theme==='dark'?'light':'dark'; R.dataset.theme=d;
  try{localStorage.setItem('bd-th',d)}catch(e){}};
try{var a=localStorage.getItem('bd-fs'); if(a)R.dataset.fs=a;
    var b2=localStorage.getItem('bd-th'); if(b2)R.dataset.theme=b2}catch(e){}

var k0='les'; try{k0=localStorage.getItem('bd-k')||'les'}catch(e){}
show(k0);
var v0=true; try{v0=localStorage.getItem('bd-v')!=='0'}catch(e){}
setView(v0);
var l0=0; try{l0=+(localStorage.getItem('bd-l')||0)||0}catch(e){}
goLesson(l0);
"""


def build(dest):
    items = [(g["name"], it) for g in CAT.get("groups", []) for it in g["items"]
             if it.get("series")]
    bodies, opts, starts, seen, titles = [], [], [], {}, []
    for i, (gname, it) in enumerate(items):
        jd = ROOT / "series" / it["series"] / "json"
        S = json.loads((jd / "series.json").read_text(encoding="utf-8"))
        for fn in S["lessons"]:
            L = json.loads((jd / fn).read_text(encoding="utf-8"))
            idx = len(bodies)
            bid = SC.FULL.get(L["passage"]["book"])
            h, _ = BF.lesson_html(L, idx, bid, seen)
            h = SC.linkify_html(h, bid, seen, SC.span_chapters(L["passage"]))
            if idx: h = h.replace('<div class="lesson"', '<div class="lesson" hidden', 1)
            bodies.append(h)
            titles.append(L["title"])
            p = L["passage"]
            opts.append((gname, idx, f'{it["ref"]} · {L["title"]}'))
            starts.append(f'{bid}.{p["start"]["chapter"]}')

    refs = SC.payload(seen)
    meta = json.loads((CUV / "_books.json").read_text(encoding="utf-8"))["books"]
    data = json.dumps({"books": meta,
                       "t": {b["id"]: json.loads((CUV / f'{b["id"]}.json').read_text(encoding="utf-8"))["chapters"]
                             for b in meta}}, ensure_ascii=False, separators=(",", ":"))
    # 章 → 是哪一课（给圣经栏翻到别处时提示）
    idx = {}
    for i, (gname, it) in enumerate(items):
        jd = ROOT / "series" / it["series"] / "json"
        S = json.loads((jd / "series.json").read_text(encoding="utf-8"))
        for fn in S["lessons"]:
            L = json.loads((jd / fn).read_text(encoding="utf-8"))
            p = L["passage"]; b = SC.FULL.get(p["book"])
            for c in range(p["start"]["chapter"], p["end"]["chapter"] + 1):
                idx.setdefault(f"{b}.{c}", L["title"])

    groups, last = [], None
    for gname, i, label in opts:
        if gname != last:
            if last is not None: groups.append("</optgroup>")
            groups.append(f'<optgroup label="{BF.E(gname)}">'); last = gname
        groups.append(f'<option value="{i}">{BF.E(label)}</option>')
    if last is not None: groups.append("</optgroup>")

    out = f"""<title>小组查经 · 离线本</title>
<style>{BF.CSS}{refui.css(refui.APP)}{CSS}</style>
<div class="sp">
<div class="tbar">
  <select id="pick" aria-label="选一课">{"".join(groups)}</select>
  <div class="grp tabs" role="group" aria-label="看哪一栏">
    <button data-k="bib">圣经</button><button data-k="les">课程</button></div>
  <button id="vw" aria-pressed="true">详细</button>
  <button id="fs" title="字号">Aa</button><button id="th" title="深浅">◐</button></div>
<div class="cols">
  <div class="col c-bib" id="c-bib" data-k="bib"><div class="lab">和合本（简体）· 66 卷</div>
    <div class="body"><div class="bwrap">
      <div class="bnav"><button id="bprev">‹</button><select id="bsel" aria-label="选章"></select>
        <button id="bnext">›</button></div>
      <div class="sf"><input id="q" placeholder="全本搜索，回车…"></div>
      <p class="bhint" id="bhint" hidden></p>
      <div id="bout"></div></div></div></div>
  <div class="gut" title="拖动调整宽度，双击复位"></div>
  <div class="col c-les" id="c-les" data-k="les" data-v="full"><div class="lab">课程</div>
    <div class="body">{"".join(bodies)}</div></div>
</div></div>
<script>window.__B={data};
window.__L={json.dumps(idx, ensure_ascii=False)};
window.__START={json.dumps(starts)};
window.__V={json.dumps(refs, ensure_ascii=False, separators=(",", ":"))};
window.__BIB="";</script>
<!-- 只要 refui 的出处样式，不要它的弹卡片：圣经栏就在左边 -->
<script>{JS}</script>
"""
    dest = Path(dest); dest.write_text(out, encoding="utf-8")
    print(f"已生成 {dest}（{len(bodies)} 课 · 66 卷 · {len(out.encode())/1048576:.2f} MB）")


if __name__ == "__main__":
    build(sys.argv[1] if len(sys.argv) > 1 else ROOT / "web" / "离线本.html")
