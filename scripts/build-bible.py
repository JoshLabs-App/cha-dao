#!/usr/bin/env python3
"""生成 web/圣经.html：和合本（简体）全本，离线，可从各课出处直接跳进来。

用法：python3 scripts/build-bible.py
"""
import json, sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

ROOT = Path(__file__).resolve().parent.parent
CUV = ROOT / "data" / "cuv"
CAT = json.loads((ROOT / "catalog.json").read_text(encoding="utf-8"))
HOME = CAT.get("home", "")
BIBLE = CAT.get("bible", "")

CSS = """
:root{
  --sans:"PingFang SC","Hiragino Sans GB","Microsoft YaHei",system-ui,-apple-system,sans-serif;
  --serif:"Songti SC","STSong","SimSun",serif;
  --ground:#FBF4E4; --card:#FFFDF7; --edge:#EADFC6;
  --ink:#2C2A24; --ink2:#6B6456; --ink3:#A09884;
  --amber:#FFB100; --amber-d:#DB9600; --amber-bg:#FFEFD4;
  --leaf:#79B457; --leaf-d:#5C9040; --leaf-bg:#ECF4E2;
  --clay:#C9603F;
  --dock:64px;
}
@media (prefers-color-scheme:dark){:root:not([data-theme="light"]){
  --ground:#191713; --card:#221F19; --edge:#38322A;
  --ink:#F0EADD; --ink2:#B0A794; --ink3:#7C7565;
  --amber:#F2A90D; --amber-d:#C88B00; --amber-bg:#2E2312;
  --leaf:#8CC169; --leaf-d:#5E8B44; --leaf-bg:#1D2618; --clay:#DE8362;
}}
:root[data-theme="dark"]{
  --ground:#191713; --card:#221F19; --edge:#38322A;
  --ink:#F0EADD; --ink2:#B0A794; --ink3:#7C7565;
  --amber:#F2A90D; --amber-d:#C88B00; --amber-bg:#2E2312;
  --leaf:#8CC169; --leaf-d:#5E8B44; --leaf-bg:#1D2618; --clay:#DE8362;
}
*{box-sizing:border-box}
html{font-size:16px;-webkit-text-size-adjust:100%}
html[data-fs="l"]{font-size:17.5px} html[data-fs="xl"]{font-size:19px}
html,body{overflow-x:hidden}
body{margin:0;background:var(--ground);color:var(--ink);font-family:var(--sans);
  font-size:1rem;line-height:1.62;-webkit-font-smoothing:antialiased;
  text-spacing-trim:space-first;hanging-punctuation:first allow-end}
:focus-visible{outline:3px solid var(--leaf-d);outline-offset:2px}
p,h1,h2,h3,li,div,span{white-space:normal;min-width:0}

.app{position:relative;background:var(--ground);display:flex;flex-direction:column;
  height:100dvh;overflow:hidden}
.notch{display:none}
@media(min-width:760px){
  body{background:#D9D4C8;display:flex;align-items:center;justify-content:center;min-height:100vh;padding:22px}
  :root[data-theme="dark"] body,:root:not([data-theme="light"]) body{background:#0E0D0B}
  .app{width:412px;height:min(880px,calc(100vh - 44px));border-radius:46px;
    border:11px solid #1B1A17;box-shadow:0 26px 60px rgba(0,0,0,.34)}
  .notch{display:block;position:absolute;top:9px;left:50%;transform:translateX(-50%);
    width:118px;height:26px;background:#1B1A17;border-radius:99px;z-index:60}
}
.bar{flex:none;display:flex;align-items:center;gap:8px;padding:14px 14px 9px;
  padding-top:max(14px,env(safe-area-inset-top));background:var(--ground);z-index:20}
@media(min-width:760px){.bar{padding-top:42px}}
.bar h1{font-size:1rem;font-weight:800;margin:0;flex:1;overflow:hidden;
  text-overflow:ellipsis;white-space:nowrap;min-width:0}
.tb{flex:none;display:flex;align-items:center;gap:3px;text-decoration:none;border:1.5px solid var(--edge);
  font-size:.76rem;font-weight:700;color:var(--ink2);background:var(--card);
  border-radius:99px;padding:7px 11px;cursor:pointer;font-family:inherit;
  -webkit-tap-highlight-color:transparent}
.tb:active{border-color:var(--amber)}
.tb.on{background:var(--amber);border-color:var(--amber);color:#2C2A24}

.scroll{flex:1;overflow-y:auto;overflow-x:hidden;touch-action:pan-y;
  scrollbar-width:none;padding:0 16px calc(var(--dock) + env(safe-area-inset-bottom) + 22px)}
.scroll::-webkit-scrollbar{display:none}

/* 目录 */
.tt{display:flex;gap:8px;margin:2px 0 14px}
.tt button{flex:1;border:1.5px solid var(--edge);background:var(--card);color:var(--ink2);
  font-family:inherit;font-weight:800;font-size:.86rem;padding:10px;border-radius:14px;cursor:pointer}
.tt button.on{background:var(--amber);border-color:var(--amber);color:#2C2A24}
.grp{margin:0 0 6px;font-size:.74rem;font-weight:800;color:var(--ink3);letter-spacing:.06em}
.bks{display:grid;grid-template-columns:repeat(4,1fr);gap:7px;margin:0 0 16px}
.bks button,.chs button{border:1.5px solid var(--edge);background:var(--card);color:var(--ink);
  font-family:inherit;font-size:.82rem;font-weight:600;padding:10px 2px;border-radius:12px;
  cursor:pointer;-webkit-tap-highlight-color:transparent;line-height:1.25}
.bks button:active,.chs button:active{border-color:var(--amber);background:var(--amber-bg)}
.chs{display:grid;grid-template-columns:repeat(6,1fr);gap:7px;margin:4px 0 16px}
.chs button{font-variant-numeric:tabular-nums;font-weight:700}

/* 经文 */
.vs{font-family:var(--serif);font-size:1.06rem;line-height:1.9;margin:6px 0 0;text-wrap:pretty}
.vs .v{display:block;padding:3px 8px;margin:0 -8px;border-radius:9px;scroll-margin-top:64px}
.vs .v.hit{background:var(--amber-bg);box-shadow:inset 3px 0 0 var(--amber)}
.vs sup{font-family:var(--sans);font-size:.66rem;font-weight:800;color:var(--amber-d);
  margin-right:4px;vertical-align:.34em;font-variant-numeric:oldstyle-nums tabular-nums}
.ct{font-family:var(--sans);font-size:1.24rem;font-weight:800;margin:6px 0 2px;text-wrap:balance}
.cs{font-size:.76rem;color:var(--ink3);margin:0 0 10px}

/* 这一章有查经 */
.les{border:1.5px solid var(--leaf);background:var(--leaf-bg);border-radius:16px;
  padding:11px 13px;margin:2px 0 14px}
.les .h{font-size:.74rem;font-weight:800;color:var(--leaf-d);letter-spacing:.05em;margin:0 0 7px}
.les a{display:flex;align-items:center;gap:8px;text-decoration:none;color:inherit;
  background:var(--card);border:1.5px solid var(--edge);border-radius:12px;
  padding:9px 11px;margin-top:6px;-webkit-tap-highlight-color:transparent}
.les a:first-of-type{margin-top:0}
.les a:active{border-color:var(--leaf)}
.les .tx{flex:1;min-width:0}
.les .n{display:block;font-size:.94rem;font-weight:700;line-height:1.35}
.les .s{display:block;font-size:.74rem;color:var(--ink3);margin-top:1px}
.les .go{flex:none;font-size:.72rem;font-weight:800;color:#2C2A24;background:var(--leaf);
  border-radius:99px;padding:4px 10px;white-space:nowrap}
.les .alt{font-size:.72rem;color:var(--ink3);margin:7px 0 0}
.les .alt a{display:inline;background:none;border:0;padding:0;margin:0;
  color:var(--leaf-d);font-weight:700;text-decoration:underline}
.chs button.has{border-color:var(--leaf);box-shadow:inset 0 -3px 0 var(--leaf-bg)}
.chs button.has::after{content:"·";color:var(--leaf-d);font-weight:900}

/* 搜索 */
.sf{display:flex;gap:8px;margin:2px 0 12px}
.sf input{flex:1;min-width:0;font-family:inherit;font-size:1rem;padding:11px 13px;
  border:1.5px solid var(--edge);border-radius:14px;background:var(--card);color:var(--ink)}
.hitc{font-size:.76rem;color:var(--ink3);margin:0 0 8px}
.res{border:1.5px solid var(--edge);background:var(--card);border-radius:14px;padding:10px 12px;
  margin:0 0 8px;cursor:pointer;-webkit-tap-highlight-color:transparent}
.res:active{border-color:var(--amber)}
.res .r{font-size:.74rem;font-weight:800;color:var(--amber-d);margin-bottom:2px}
.res .x{font-family:var(--serif);font-size:.94rem;line-height:1.7}
.res mark{background:var(--amber-bg);color:inherit;font-weight:700;padding:0 1px;border-radius:3px}

.dock{flex:none;height:calc(var(--dock) + env(safe-area-inset-bottom));
  padding:0 14px env(safe-area-inset-bottom);background:var(--card);border-top:1.5px solid var(--edge);
  display:flex;align-items:center;gap:8px}
@media(min-width:760px){.dock{border-radius:0 0 34px 34px}}
.dock button{flex:none;border:1.5px solid var(--edge);background:var(--ground);color:var(--ink2);
  font-family:inherit;font-weight:800;font-size:.82rem;padding:9px 13px;border-radius:99px;cursor:pointer}
.dock button:disabled{opacity:.32}
.dock .now{flex:1;text-align:center;font-weight:800;font-size:.86rem;cursor:pointer;
  overflow:hidden;text-overflow:ellipsis;white-space:nowrap;min-width:0;
  background:none;border:0;color:var(--ink);font-family:inherit}
.empty{color:var(--ink3);font-size:.88rem;padding:18px 2px}
"""

JS = r"""
var B=window.__B, BK={}, ORD=[];
B.books.forEach(function(b){BK[b.id]=b;ORD.push(b.id)});
var H=document.documentElement, root=document.getElementById('sc'),
    ttl=document.getElementById('ttl'), now=document.getElementById('now'),
    pv=document.getElementById('pv'), nx=document.getElementById('nx');
try{var s=localStorage.getItem('bib.fs'); if(s)H.dataset.fs=s;
    var t=localStorage.getItem('bib.th'); if(t)H.dataset.theme=t;}catch(e){}
document.getElementById('fs').onclick=function(){
  var o={'':'l',l:'xl',xl:''}, n=o[H.dataset.fs||''];
  if(n)H.dataset.fs=n; else H.removeAttribute('data-fs');
  try{localStorage.setItem('bib.fs',n||'')}catch(e){}};
document.getElementById('th').onclick=function(){
  var d=H.dataset.theme==='dark'?'light':'dark'; H.dataset.theme=d;
  try{localStorage.setItem('bib.th',d)}catch(e){}};

function esc(s){return s.replace(/[&<>]/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;'}[c]})}
function go(h){if(location.hash===h)render();else location.hash=h}

function catalog(){
  var tst=(sessionStorage.getItem('bib.t')||'旧约');
  var h='<div class="tt"><button data-t="旧约">旧约</button><button data-t="新约">新约</button></div>';
  var g=null;
  B.books.forEach(function(b){
    if(b.testament!==tst)return;
    if(b.group!==g){if(g)h+='</div>';g=b.group;h+='<p class="grp">'+g+'</p><div class="bks">'}
    h+='<button data-b="'+b.id+'">'+b.name+'</button>';
  });
  if(g)h+='</div>';
  root.innerHTML=h; root.scrollTop=0;
  ttl.textContent='和合本 · 目录'; now.textContent='圣经目录'; pv.disabled=nx.disabled=true;
  root.querySelectorAll('.tt button').forEach(function(x){
    if(x.dataset.t===tst)x.classList.add('on');
    x.onclick=function(){sessionStorage.setItem('bib.t',x.dataset.t);catalog()}});
  root.querySelectorAll('.bks button').forEach(function(x){
    x.onclick=function(){chapters(x.dataset.b)}});
}

function lessonCard(id,c){
  var L=(window.__L||{})[id+'.'+c]; if(!L||!L.length)return '';
  var h='<div class="les"><p class="h">这一章有查经</p>';
  var docs=[],sps=[];
  L.forEach(function(x){
    h+='<a href="'+(x.app||x.doc)+'" target="_blank" rel="noopener"><span class="tx">'+
       '<span class="n">'+esc(x.n)+'</span><span class="s">'+esc(x.s)+'</span></span>'+
       '<span class="go">带组 ›</span></a>';
    if(x.doc&&docs.indexOf(x.doc)<0)docs.push(x.doc);
    if(x.split&&sps.indexOf(x.split)<0)sps.push(x.split);
  });
  var alt=docs.map(function(u,i){
    return '<a href="'+u+'" target="_blank" rel="noopener">文档版'+(docs.length>1?' '+(i+1):'')+' ›</a>'})
    .concat(sps.map(function(u,i){
    return '<a href="'+u+'" target="_blank" rel="noopener">并排版'+(sps.length>1?' '+(i+1):'')+' ›</a>'}));
  if(alt.length)h+='<p class="alt">备课用 '+alt.join(' · ')+'</p>';
  return h+'</div>';
}

function chapters(id){
  var b=BK[id],h='<p class="ct">'+b.name+'</p><p class="cs">共 '+b.chapters+' 章 · 选一章</p><div class="chs">';
  for(var i=1;i<=b.chapters;i++){var has=(window.__L||{})[id+'.'+i];
    h+='<button class="'+(has?'has':'')+'" data-c="'+i+'">'+i+'</button>'}
  root.innerHTML=h+'</div>'; root.scrollTop=0;
  ttl.textContent=b.name; now.textContent=b.name; pv.disabled=nx.disabled=true;
  root.querySelectorAll('.chs button').forEach(function(x){
    x.onclick=function(){go('#'+id+'.'+x.dataset.c)}});
}

function chapter(id,c,hi){
  var b=BK[id], vs=B.t[id][c-1];
  if(!vs){catalog();return}
  var h='<p class="ct">'+b.name+' 第 '+c+' 章</p><p class="cs">和合本（简体）· '+vs.length+' 节</p>'+
        lessonCard(id,c)+'<div class="vs">';
  vs.forEach(function(x,i){
    var n=i+1, on=hi&&n>=hi[0]&&n<=hi[1];
    h+='<span class="v'+(on?' hit':'')+'" id="v'+n+'"><sup>'+n+'</sup>'+esc(x)+'</span>';
  });
  root.innerHTML=h+'</div>'; root.scrollTop=0;
  ttl.textContent=b.name+' '+c; now.textContent=b.name+' 第 '+c+' 章';
  var bi=ORD.indexOf(id);
  pv.disabled=(bi===0&&c===1); nx.disabled=(bi===ORD.length-1&&c===b.chapters);
  pv.onclick=function(){c>1?go('#'+id+'.'+(c-1)):go('#'+ORD[bi-1]+'.'+BK[ORD[bi-1]].chapters)};
  nx.onclick=function(){c<b.chapters?go('#'+id+'.'+(c+1)):go('#'+ORD[bi+1]+'.1')};
  if(hi){var e=document.getElementById('v'+hi[0]); if(e)setTimeout(function(){
    e.scrollIntoView({block:'center'})},30)}
}

function search(q){
  ttl.textContent='搜索'; now.textContent='搜索经文'; pv.disabled=nx.disabled=true;
  var h='<div class="sf"><input id="q" placeholder="搜索和合本…" value="'+esc(q||'')+'"></div>';
  if(q&&q.length>=2){
    var hits=[],cap=120,stop=false;
    for(var i=0;i<ORD.length&&!stop;i++){var id=ORD[i],ch=B.t[id];
      for(var c=0;c<ch.length&&!stop;c++){var vs=ch[c];
        for(var v=0;v<vs.length;v++){ if(vs[v].indexOf(q)>=0){
          hits.push([id,c+1,v+1,vs[v]]); if(hits.length>=cap){stop=true;break}}}}}
    h+='<p class="hitc">'+(stop?'超过 ':'')+hits.length+' 处'+(stop?'（只列前 '+cap+' 处）':'')+'</p>';
    hits.forEach(function(x){
      h+='<div class="res" data-g="'+x[0]+'.'+x[1]+'.'+x[2]+'"><div class="r">'+BK[x[0]].name+' '+x[1]+':'+x[2]+
         '</div><div class="x">'+esc(x[3]).split(esc(q)).join('<mark>'+esc(q)+'</mark>')+'</div></div>';
    });
    if(!hits.length)h+='<p class="empty">没有找到。</p>';
  }else if(q){h+='<p class="empty">至少输入两个字。</p>'}
  else{h+='<p class="empty">输入两个字以上，在整本和合本里找。</p>'}
  root.innerHTML=h; root.scrollTop=0;
  var inp=document.getElementById('q'); inp.focus();
  inp.onkeydown=function(e){if(e.key==='Enter'){location.hash='#q='+encodeURIComponent(inp.value.trim())}};
  root.querySelectorAll('.res').forEach(function(x){
    x.onclick=function(){go('#'+x.dataset.g)}});
}

function render(){
  var h=decodeURIComponent(location.hash.replace(/^#/,''));
  if(h.indexOf('q=')===0){search(h.slice(2));return}
  var m=h.match(/^([A-Z0-9]{3})(?:\.(\d+))?(?:\.(\d+))?(?:-(?:(\d+)\.)?(\d+))?$/);
  if(m&&BK[m[1]]){
    if(!m[2]){chapters(m[1]);return}
    var c=+m[2], v=m[3]?+m[3]:0, v2=m[5]?+m[5]:v, c2=m[4]?+m[4]:c;
    chapter(m[1],c,v?[v,c2>c?9999:v2]:null); return;
  }
  catalog();
}
window.addEventListener('hashchange',render);
window.addEventListener('message',function(e){
  var d=e.data; if(d&&d.bibleGo){var h='#'+d.bibleGo; if(location.hash===h)render(); else location.hash=h}});
if(window.parent!==window){try{window.parent.postMessage({bibleReady:1},'*')}catch(_){}}
document.getElementById('sr').onclick=function(){location.hash='#q='};
now.onclick=function(){location.hash=''};
render();
"""


def lesson_index():
    """哪一章有查经 → {"GEN.34": [{n,s,doc,app}, ...]}。靠 catalog.json 里的 series 字段。"""
    import scripture as SC
    idx = {}
    for g in CAT.get("groups", []):
        for it in g["items"]:
            sd = it.get("series")
            if not sd: continue
            jd = ROOT / "series" / sd / "json"
            if not (jd / "series.json").exists(): continue
            S = json.loads((jd / "series.json").read_text(encoding="utf-8"))
            files = S["lessons"]
            for i, f in enumerate(files):
                L = json.loads((jd / f).read_text(encoding="utf-8"))
                p = L["passage"]
                bid = SC.FULL.get(p["book"])
                if not bid: continue
                sub = (f'{it["ref"]} · 第 {i+1}/{len(files)} 课'
                       if len(files) > 1 else it["ref"])
                sub += f' · {p["start"]["chapter"]}:{p["start"]["verse"]}–'
                sub += (f'{p["end"]["chapter"]}:{p["end"]["verse"]}'
                        if p["end"]["chapter"] != p["start"]["chapter"] else str(p["end"]["verse"]))
                for c in range(p["start"]["chapter"], p["end"]["chapter"] + 1):
                    idx.setdefault(f"{bid}.{c}", []).append(
                        {"n": L["title"], "s": sub, "doc": it.get("doc") or "",
                         "app": it.get("app") or "", "split": it.get("split") or ""})
    return idx


def page(only=None, home=True):
    """only=['JHN'] 时只装这几卷，用于并排页；home 控制左上角有没有「‹ 目录」。"""
    books = json.loads((CUV / "_books.json").read_text(encoding="utf-8"))["books"]
    if only: books = [b for b in books if b["id"] in only]
    t = {}
    for b in books:
        d = json.loads((CUV / f"{b['id']}.json").read_text(encoding="utf-8"))
        t[b["id"]] = d["chapters"]
    data = json.dumps({"books": books, "t": t}, ensure_ascii=False, separators=(",", ":"))
    lessons = json.dumps(lesson_index(), ensure_ascii=False, separators=(",", ":"))
    home = f'<a class="tb" href="{HOME}" target="_blank" rel="noopener">‹ 目录</a>' if (HOME and home) else ""
    full = (f'<a class="tb" href="{BIBLE}" target="_blank" rel="noopener">全本 ›</a>'
            if (only and BIBLE) else "")
    out = f"""<title>和合本圣经</title>
<style>{CSS}</style>
<div class="app"><div class="notch"></div>
<div class="bar">{home}<h1 id="ttl">和合本</h1>
{full}<button class="tb" id="sr" title="搜索">搜索</button>
<button class="tb" id="fs" title="字号">Aa</button>
<button class="tb" id="th" title="深浅">◐</button></div>
<div class="scroll" id="sc"></div>
<div class="dock"><button id="pv">‹</button>
<button class="now" id="now">圣经目录</button><button id="nx">›</button></div>
</div>
<script>window.__B={data};window.__L={lessons};</script>
<script>{JS}</script>
"""
    return out


def main():
    out = page()
    p = ROOT / "web" / "圣经.html"
    p.write_text(out, encoding="utf-8")
    print(f"已生成 {p}（66 卷 / {len(out.encode()):,} 字节）")


if __name__ == "__main__":
    main()
