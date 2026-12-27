#!/usr/bin/env python3
"""从 series/<系列>/json/ 生成「手机版」——app 界面的现场带组页。

与 build-web.py（文档版）共用同一份 JSON。
用法：python3 scripts/build-flow.py series/创世记32 [输出.html]
"""
import html, json, sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import refui, scripture as SC

ROOT = Path(__file__).resolve().parent.parent
_TAGS = {"&lt;b&gt;": "<b>", "&lt;/b&gt;": "</b>", "&lt;i&gt;": "<i>",
         "&lt;/i&gt;": "</i>", "&lt;br&gt;": "<br>"}


def E(x):
    """正文用：转义之后放行 <b> <i> <br> 这几个我们自己写在 JSON 里的标记。"""
    out = html.escape(str(x), quote=False)
    for a, b in _TAGS.items():
        out = out.replace(a, b)
    return out


A = lambda x: html.escape(str(x), quote=True)   # 属性用：一律严格

_CAT = json.loads((ROOT/"catalog.json").read_text(encoding="utf-8"))
HOME = _CAT.get("home", "")
BIBLE = _CAT.get("bible", "")
KIND_SHOW = ["朗读", "观察", "解释", "神学综合", "应用"]
# 34-35 手机版的叫法：环节名要像人话，不像目录
LABEL = {"朗读": "读经", "观察": "观察", "解释": "解释",
         "神学综合": "这位神是谁", "应用": "轮到我们"}
TIER = {"A": ("A 级 · 必守", "var(--clay)"),
        "B": ("B 级 · 呈现各方", "var(--amber-d)"),
        "C": ("C 级 · 不裁决", "var(--leaf-d)")}
CF = {"经文明说": "cf-say", "已核": "cf-chk", "推算": "cf-est"}

CSS = """
:root{
  --sans:"PingFang SC","Hiragino Sans GB","Microsoft YaHei",system-ui,-apple-system,sans-serif;
  --serif:"Songti SC","STSong","SimSun",serif;
  --ground:#FBF4E4; --card:#FFFDF7; --edge:#EADFC6;
  --ink:#2C2A24; --ink2:#6B6456; --ink3:#A09884;
  --amber:#FFB100; --amber-d:#DB9600; --amber-bg:#FFEFD4;
  --leaf:#79B457; --leaf-d:#5C9040; --leaf-bg:#ECF4E2;
  --clay:#C9603F; --clay-bg:#FAE9E2;
  --tone:var(--amber); --tone-d:var(--amber-d); --tone-bg:var(--amber-bg); --tone-ink:#2C2A24;
  --dock:88px;
}
@media (prefers-color-scheme:dark){:root:not([data-theme="light"]){
  --ground:#191713; --card:#221F19; --edge:#38322A;
  --ink:#F0EADD; --ink2:#B0A794; --ink3:#7C7565;
  --amber:#F2A90D; --amber-d:#C88B00; --amber-bg:#2E2312;
  --leaf:#8CC169; --leaf-d:#5E8B44; --leaf-bg:#1D2618;
  --clay:#DE8362; --clay-bg:#2C1C16;
}}
:root[data-theme="dark"]{
  --ground:#191713; --card:#221F19; --edge:#38322A;
  --ink:#F0EADD; --ink2:#B0A794; --ink3:#7C7565;
  --amber:#F2A90D; --amber-d:#C88B00; --amber-bg:#2E2312;
  --leaf:#8CC169; --leaf-d:#5E8B44; --leaf-bg:#1D2618;
  --clay:#DE8362; --clay-bg:#2C1C16;
}
*{box-sizing:border-box}
html{font-size:16px;-webkit-text-size-adjust:100%}
html[data-fs="l"]{font-size:17.5px} html[data-fs="xl"]{font-size:19px}
body{margin:0;background:var(--ground);color:var(--ink);font-family:var(--sans);
  font-size:1rem;line-height:1.62;-webkit-font-smoothing:antialiased;
  text-spacing-trim:space-first;hanging-punctuation:first allow-end}
h1,h2,h3,.hero h2,.sec>h2{text-wrap:balance}
p,li,.hero .big,.box p,.land p,.tier .pos{text-wrap:pretty}
:focus-visible{outline:3px solid var(--leaf-d);outline-offset:2px}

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
.bar{flex:none;display:flex;align-items:center;gap:9px;padding:14px 16px 8px;
  padding-top:max(14px,env(safe-area-inset-top));background:var(--ground);z-index:20}
@media(min-width:760px){.bar{padding-top:42px}}
.bar h1{font-size:1.02rem;font-weight:800;margin:0;flex:1;overflow:hidden;
  text-overflow:ellipsis;white-space:nowrap}
.home{flex:none;display:flex;align-items:center;gap:3px;text-decoration:none;
  font-size:.78rem;font-weight:700;color:var(--ink2);background:var(--card);
  border:1.5px solid var(--edge);border-radius:99px;padding:7px 12px 7px 9px;
  -webkit-tap-highlight-color:transparent}
.home:active{border-color:var(--tone)}
.pill{border:0;background:#79B457;color:#2C2A24;font-family:inherit;font-weight:700;
  font-size:.76rem;padding:8px 13px;border-radius:99px;cursor:pointer;flex:none;
  -webkit-tap-highlight-color:transparent}
.pill[aria-pressed="true"]{background:var(--tone);color:var(--tone-ink)}
.rows{flex:none;background:var(--ground);z-index:20}
.row1,.chips{display:flex;gap:7px;overflow-x:auto;scrollbar-width:none;padding:0 16px 9px}
.row1::-webkit-scrollbar,.chips::-webkit-scrollbar{display:none}
.row1 button,.chips button{flex:none;border:1.5px solid var(--edge);background:var(--card);
  color:var(--ink2);font-family:inherit;font-size:.78rem;font-weight:600;padding:7px 13px;
  border-radius:99px;cursor:pointer;-webkit-tap-highlight-color:transparent}
.row1 button.on{background:var(--tone);border-color:var(--tone);color:var(--tone-ink);font-weight:800}
.chips button.on{background:var(--ink);color:var(--ground);border-color:var(--ink)}

.scroll{flex:1;overflow-y:auto;-webkit-overflow-scrolling:touch;
  padding:4px 16px calc(var(--dock) + 18px);scroll-behavior:smooth;
  /* 滚动条若占宽度，内容会被推向左，右边距就比左边窄 */
  scrollbar-width:none}
.scroll::-webkit-scrollbar{display:none}
.lesson[hidden]{display:none}
/* 简化：收起带领材料；单条点开时只放出那一道题的 */
[data-v="brief"] .lead-only{display:none}
[data-v="brief"] .q.open>.lead-only{display:block}
[data-v="brief"] .q.open>.alts.lead-only{display:flex}
.peek{display:none;border:1.5px solid var(--edge);background:none;color:var(--ink3);
  font-family:inherit;font-size:.7rem;font-weight:800;padding:2px 10px;border-radius:99px;
  margin-top:9px;margin-left:34px;cursor:pointer;-webkit-tap-highlight-color:transparent}
.peek:active{border-color:var(--amber)}
[data-v="brief"] .q.has .peek{display:inline-block}
.sec{scroll-margin-top:6px;padding-top:8px}
.sec+.sec{padding-top:20px}
.sec>h2{font-size:1.28rem;font-weight:800;margin:0 0 11px;letter-spacing:-.01em}
h3{margin:0;font-size:1.06rem;font-weight:700;line-height:1.5}
p{margin:0 0 .6em;color:var(--ink2)} p:last-child{margin-bottom:0}

.c{background:var(--card);border:1.5px solid var(--edge);border-radius:18px;
  padding:14px 15px;margin-bottom:8px}
.hero{background:var(--card);border:1.5px solid var(--edge);border-radius:22px;
  padding:19px 17px;margin-bottom:8px}
.hero .kicker{font-size:.74rem;font-weight:700;color:var(--clay);margin-bottom:7px}
.hero h2{font-size:1.44rem;font-weight:800;margin:0 0 9px;line-height:1.3;letter-spacing:-.02em}
.hero .big{font-family:var(--serif);font-size:1.02rem;color:var(--ink);background:var(--tone-bg);
  border-radius:14px;padding:13px 14px;line-height:1.72;font-weight:600;margin:0}
.q{background:var(--card);border:1.5px solid var(--edge);border-radius:18px;
  padding:13px 14px;margin-bottom:8px}
.qh{display:flex;gap:9px;align-items:flex-start}
.qh h3{font-size:1.06rem;line-height:1.5}
.no{flex:none;width:25px;height:25px;border-radius:9px;background:var(--tone);
  color:var(--tone-ink);font-size:.78rem;font-weight:800;display:flex;align-items:center;
  justify-content:center;margin-top:1px}
/* ── 标签统一成一个圈：描边、不填色、不带图标 ── */
.lb,.cf,.kind,.dep,.al,.sv{display:inline-block;font-size:.68rem;font-weight:800;
  color:var(--ink3);border:1.5px solid var(--edge);background:none;
  padding:1px 9px;border-radius:99px;white-space:nowrap;vertical-align:1.5px}
.lb{margin-right:7px}

.box{border-radius:14px;padding:10px 12px;margin-top:7px}
.box p{font-size:.9rem;line-height:1.62;margin:0}
.box b{color:var(--ink);font-weight:700}
/* 全页只有「参考」带底色——它是最常看的那一块 */
.ans{background:var(--leaf-bg)} .ans .lb{color:var(--leaf-d);border-color:var(--leaf)}
.tip{background:var(--ground);border:1.5px solid var(--edge)}
.guard{background:var(--clay-bg);border:1.5px solid var(--clay);border-radius:18px;
  padding:15px 16px;margin-bottom:8px}
.guard .lb{color:var(--clay);border-color:var(--clay)}
.guard p{font-size:.89rem;line-height:1.66;margin:0 0 8px}
.guard ul{margin:0;padding:0;list-style:none}
.guard li{font-size:.88rem;color:var(--ink2);padding-left:16px;position:relative;margin-bottom:5px}
.guard li::before{content:"";position:absolute;left:4px;top:.6em;width:5px;height:5px;
  border-radius:50%;background:var(--clay)}
.fc{border:1.5px solid var(--edge);border-radius:14px;padding:11px 13px;margin-bottom:7px;background:var(--card)}
.fc .cl{font-size:.9rem;font-weight:600;margin-bottom:6px}
.fc .ev{display:flex;flex-wrap:wrap;gap:5px}
.fc .ev span{font-size:.74rem;color:var(--ink3);border:1.5px solid var(--edge);
  padding:1px 8px;border-radius:99px;white-space:nowrap}
.fc .cf{margin-left:7px}
.fc .nt{font-size:.8rem;color:var(--ink3);margin-top:6px}
.tier{border-left:5px solid var(--tc);background:var(--card);border:1.5px solid var(--edge);
  border-radius:14px;padding:12px 14px;margin-bottom:8px}
.tier .lb{margin:0 0 6px}
.tier h3{font-size:.98rem;margin-bottom:6px}
.tier .pos{font-size:.86rem;color:var(--ink2);margin:3px 0;white-space:normal}
.tier .pos i{font-style:normal;font-size:.78rem;color:var(--ink3)}
.pit{background:var(--card);border:1.5px solid var(--edge);border-radius:14px;
  padding:12px 14px;margin-bottom:8px}
/* 类型标签接在引号后面同一行，不另起一行 */
.pit .said{font-size:.94rem;font-weight:600;margin-bottom:7px}
.pit .kind{margin-left:7px}
.xr{display:flex;gap:10px;padding:9px 0;border-top:1.5px solid var(--edge);font-size:.88rem}
.xr:first-child{border-top:0}
.xr .r{flex:none;width:6.4rem;font-weight:700;color:var(--ink2)}
.xr .p{color:var(--ink2)}
.xr .al{margin-right:6px}
/* 换个问法：同一个点，另一条路。不是另一个版本 */
.alts{display:flex;flex-wrap:wrap;gap:5px;margin-top:9px}
.alts .alt{border:1.5px solid var(--edge);background:var(--card);color:var(--ink2);
  font-family:inherit;font-size:.72rem;font-weight:700;padding:4px 10px;border-radius:99px;
  cursor:pointer;-webkit-tap-highlight-color:transparent}
.alts .alt.on{background:var(--ink);border-color:var(--ink);color:var(--ground)}
.dep{margin-top:8px}
.sv{margin-top:8px;margin-right:6px}
/* 本章的大问题：主旨句的问句形态，开场可以从这里想（用自己的话说） */
.c .why{font-size:.86rem;color:var(--ink2);margin:0 0 9px}
/* 大问题下面接着它的答案：同一张卡，带领者一眼看见两面 */
.land{background:var(--leaf-bg);border-radius:14px;padding:11px 13px;margin-top:8px}
.land p{font-family:var(--serif);font-size:.98rem;color:var(--ink);line-height:1.7;
  font-weight:600;margin:7px 0 0}
.land .lb{color:var(--leaf-d);border-color:var(--leaf)}
.land .hold{display:block;font-size:.76rem;color:var(--ink3);margin-top:7px}
ol.sk{margin:8px 0 0;padding-left:1.2em}
ol.sk li{font-size:.9rem;color:var(--ink);margin-bottom:7px}
ol.sk i{display:block;font-style:normal;font-size:.84rem;color:var(--ink2);margin-top:2px}
#audbar{font-size:.74rem;color:var(--ink3);padding:0 16px 8px;font-weight:700}
#audbar b{color:var(--ink2)}
.end{padding-bottom:6px;font-size:.8rem;color:var(--ink3);text-align:center}

.dock{flex:none;position:absolute;left:0;right:0;bottom:0;height:var(--dock);
  padding:0 16px calc(env(safe-area-inset-bottom) + 12px);display:flex;flex-direction:column;
  justify-content:center;gap:9px;background:linear-gradient(transparent,var(--ground) 26%);z-index:30}
.track{height:5px;background:var(--edge);border-radius:99px;overflow:hidden}
.track i{display:block;height:100%;width:8%;background:var(--leaf);border-radius:99px;transition:width .3s}
.rw{display:flex;gap:10px;align-items:center}
.btn{flex:1;display:inline-flex;align-items:center;justify-content:center;gap:6px;border:0;border-radius:15px;font-family:inherit;font-size:.97rem;font-weight:800;
  padding:13px 0;cursor:pointer;color:#2C2A24;-webkit-tap-highlight-color:transparent;
  transition:transform .06s,box-shadow .06s}
.btn.a{background:var(--tone);box-shadow:0 4px 0 var(--tone-d)}
.btn.b{background:var(--leaf);box-shadow:0 4px 0 var(--leaf-d)}
.btn:active{transform:translateY(3px);box-shadow:0 1px 0 rgba(0,0,0,.2)}
.btn:disabled{opacity:.4;box-shadow:none;transform:none}
.pgn{font-size:.76rem;color:var(--ink3);font-weight:700;white-space:nowrap;min-width:52px;text-align:center}
.fab{position:absolute;right:16px;bottom:calc(var(--dock) + 8px);width:46px;height:46px;
  display:inline-flex;align-items:center;justify-content:center;
  border:0;border-radius:50%;background:var(--ink);color:var(--ground);font-size:1.15rem;
  cursor:pointer;box-shadow:0 5px 14px rgba(0,0,0,.28);z-index:40;-webkit-tap-highlight-color:transparent}
.sheet{position:absolute;left:12px;right:12px;bottom:calc(var(--dock) + 62px);background:var(--card);
  border:1.5px solid var(--edge);border-radius:20px;padding:14px;z-index:50;
  box-shadow:0 12px 34px rgba(0,0,0,.16)}
.sheet .r{display:flex;align-items:center;gap:8px;margin-bottom:9px}
.sheet .r:last-child{margin-bottom:0}
.sheet .k{font-size:.85rem;font-weight:700;flex:1}
.sheet .pill{background:var(--tone-bg);color:var(--ink2)}
.sheet .pill[aria-pressed="true"]{background:var(--tone);color:var(--tone-ink)}

/* ── 只准上下，不准左右 ────────────────────────────────
   横向溢出的三个常见来源：flex 子元素默认 min-width:auto、
   长串不换行的文字、以及带 nowrap 的小胶囊。逐个堵掉。 */
html,body{overflow-x:hidden;overscroll-behavior-x:none}
body{overflow-wrap:anywhere;word-break:break-word}
.scroll{touch-action:pan-y;overscroll-behavior-x:contain}
.row1,.chips{touch-action:pan-x}          /* 这两条本来就该横滑 */
.qh h3,.bar h1,.xr .p,.tier .pos,.fc .cl,.box p,.sub{min-width:0}
.fc .ev span,.xr .r{white-space:normal}   /* 长出处允许折行 */
/* 兜底：正文块一律可换行，防止低优先级的 nowrap 漏进来 */
p,h1,h2,h3,li,.pos,.said,.cl,.q,.sub{white-space:normal}
.xr{flex-wrap:wrap}

@media(prefers-reduced-motion:reduce){*{transition:none!important;scroll-behavior:auto!important}}
"""

JS = """
const LS=__LESSONS__;
const root=document.documentElement, scroll=document.getElementById("scroll"),
      fill=document.getElementById("fill"), pos=document.getElementById("pos"),
      prev=document.getElementById("prev"), next=document.getElementById("next"),
      chipBox=document.getElementById("chips"), K="__KEY__";
let li=0, si=0;

function drawChips(){
  chipBox.innerHTML=LS[li].secs.map((s,j)=>
    `<button data-i="${j}">${s[1]}</button>`).join("");
  [...chipBox.children].forEach(b=>b.onclick=()=>goSec(+b.dataset.i));
}
function goSec(i){
  const secs=LS[li].secs;
  si=Math.max(0,Math.min(secs.length-1,i));
  document.getElementById(secs[si][0]).scrollIntoView({block:"start"});
  mark();
}
function mark(){
  const secs=LS[li].secs;
  [...chipBox.children].forEach((c,j)=>c.classList.toggle("on",j===si));
  chipBox.children[si]?.scrollIntoView({inline:"center",block:"nearest"});
  fill.style.width=((si+1)/secs.length*100)+"%";
  pos.textContent=`${si+1} / ${secs.length}`;
  prev.disabled=si===0; next.disabled=si===secs.length-1;
}
function goLesson(i){
  li=i; si=0;
  document.querySelectorAll(".lesson").forEach((el,j)=>el.hidden=(j!==i));
  [...document.querySelectorAll("#row1 button")].forEach((b,j)=>b.classList.toggle("on",j===i));
  drawChips(); scroll.scrollTop=0; mark();
  try{localStorage.setItem(K+"-l",String(i));}catch(e){}
}
[...document.querySelectorAll("#row1 button")].forEach((b,j)=>b.onclick=()=>goLesson(j));
prev.onclick=()=>goSec(si-1); next.onclick=()=>goSec(si+1);
let tk; scroll.addEventListener("scroll",()=>{
  clearTimeout(tk);
  tk=setTimeout(()=>{
    const top=scroll.scrollTop+90, secs=LS[li].secs; let i=0;
    secs.forEach(([id],j)=>{const el=document.getElementById(id); if(el&&el.offsetTop<=top) i=j;});
    if(i!==si){si=i;mark();}
  },90);
},{passive:true});

/* 只有一个版本，两种密度：详细＝全展开，简化＝收起参考思路与带领材料。
   简化时每道题还能单独点开——这样带组时屏幕清爽，需要哪一条就翻哪一条。 */
const vb=document.getElementById("view"), APP=document.querySelector(".app");
let LOCK=false;
function setView(full){
  APP.dataset.v = full ? "full" : "brief";
  vb.setAttribute("aria-pressed",String(full)); vb.textContent = full ? "详细" : "简化";
  if(!full) document.querySelectorAll(".q.open").forEach(q=>{
    q.classList.remove("open"); const b=q.querySelector(".peek"); if(b)b.textContent="看参考";});
  if(LOCK) return;
  try{localStorage.setItem(K+"-v",full?"1":"0");}catch(e){}
}
vb.onclick=()=>setView(vb.getAttribute("aria-pressed")!=="true");

document.querySelectorAll(".q").forEach(q=>{
  if(![...q.children].some(c=>c.classList.contains("lead-only"))) return;
  q.classList.add("has");
  const b=document.createElement("button"); b.className="peek"; b.textContent="看参考";
  b.onclick=()=>{b.textContent = q.classList.toggle("open") ? "收起" : "看参考";};
  q.querySelector(".qh").after(b);
});

/* 并排页把这一份钉成某一种密度，并让课号跟着走 */
let SYNC=false;
window.addEventListener("message",e=>{
  const d=e.data||{};
  if(d.lockView){LOCK=true; setView(d.lockView!=="brief"); vb.hidden=true;}
  if(d.goLesson!==undefined){SYNC=true; goLesson(d.goLesson); SYNC=false;}
});

const fab=document.getElementById("fab"), sheet=document.getElementById("sheet");
fab.onclick=e=>{e.stopPropagation();sheet.hidden=!sheet.hidden;};
document.addEventListener("click",e=>{
  if(!sheet.hidden && !sheet.contains(e.target) && e.target!==fab) sheet.hidden=true;
});
const FS=["","l","xl"];
function setFs(i){
  if(FS[i]) root.dataset.fs=FS[i]; else delete root.dataset.fs;
  document.querySelectorAll("[data-fs]").forEach(b=>b.setAttribute("aria-pressed",String(+b.dataset.fs===i)));
  try{localStorage.setItem(K+"-fs",String(i));}catch(e){}
}
function setTh(t){
  if(t==="auto") delete root.dataset.theme; else root.dataset.theme=t;
  document.querySelectorAll("[data-th]").forEach(b=>b.setAttribute("aria-pressed",String(b.dataset.th===t)));
  try{localStorage.setItem(K+"-th",t);}catch(e){}
}
document.querySelectorAll("[data-fs]").forEach(b=>b.onclick=()=>setFs(+b.dataset.fs));
document.querySelectorAll("[data-th]").forEach(b=>b.onclick=()=>setTh(b.dataset.th));

/* 换个问法：点一下换成另一条路的问题 */
document.querySelectorAll(".alts").forEach(box=>{
  const h3=box.closest(".q").querySelector("h3");
  [...box.children].forEach(b=>b.onclick=()=>{
    [...box.children].forEach(x=>x.classList.toggle("on",x===b));
    h3.textContent = b.dataset.t || h3.dataset.base;
  });
});

const _gl=goLesson;
goLesson=function(i){_gl(i); if(!SYNC&&window.parent!==window){
  try{window.parent.postMessage({lesson:i},"*")}catch(e){}}};

let fs=0,th="auto",lead=true,l0=0;
try{fs=+(localStorage.getItem(K+"-fs")||0); th=localStorage.getItem(K+"-th")||"auto";
    lead=localStorage.getItem(K+"-v")!=="0"; l0=+(localStorage.getItem(K+"-l")||0)||0;}catch(e){}
setFs(fs); setTh(th); setView(lead); goLesson(Math.min(l0,LS.length-1));
"""


def lesson_html(L, idx, bid=None, seen=None):
    # 「依据／对照」整段就是出处，所以这里放开「只认本课那几章」的限制——
    # 写 31:19 也该能点开，虽然本课讲的是 35 章
    def basis(t):
        return SC.linkify(E(t), bid, seen) if bid else E(t)

    p, secs, o = L["passage"], [], []
    ref = f'{p["book"]} {p["start"]["chapter"]}:{p["start"]["verse"]}-{p["end"]["verse"]}'
    o.append(f'<div class="lesson"{"" if idx==0 else " hidden"}>')

    sid = f"l{idx}s0"; secs.append((sid, "开场"))
    o.append(f'<section class="sec" id="{sid}"><div class="hero">'
             f'<div class="kicker">{E(ref)}</div>'
             f'<h2>{E(L["title"])}</h2>')
    dq = L.get("drivingQuestion")
    sk = L.get("skeleton") or []
    if dq:
        # 问句和陈述句是同一件事的两面，放在同一张卡里：上面是问题（屋里看得见），
        # 下面是它的答案（只给带领者，标明不要提前说）
        o.append(f'<p class="big">{E(dq["ask"])}</p>'
                 f'<div class="land lead-only"><span class="lb">落点</span>'
                 f'<p>{E(L["bigIdea"])}</p>'
                 f'<span class="hold">不要提前说——这是他们该走到的地方，不是起点</span></div></div>')
    else:
        o.append(f'<p class="big">{E(L["bigIdea"])}</p></div>')
    if sk:
        o.append('<div class="c lead-only"><h3>路线（不当众宣布）</h3>')
        if dq and dq.get("why"):
            o.append(f'<p class="why">{E(dq["why"])}</p>')
        o.append('<ol class="sk">')
        for k in sk:
            n = f'<i>{E(k["note"])}</i>' if k.get("note") else ""
            o.append(f'<li><b>{E(k["ask"])}</b>{n}</li>')
        o.append('</ol></div>')
    pc = L.get("pastoralCare")
    if pc:
        o.append('<div class="guard lead-only"><p><span class="lb">护栏</span>'
                 + E(pc["sensitivity"]) + "</p>"
                 f'<p><b>会前必须做</b>：{E(pc["advanceNotice"])}</p><ul>'
                 + "".join(f"<li>{E(b)}</li>" for b in pc["boundaries"]) + "</ul>")
        if pc.get("referral"):
            o.append(f'<p style="margin-top:8px"><b>转介</b>：{E(pc["referral"])}</p>')
        o.append("</div>")
    # 有大问题的课，三层目标是备课时定的，现场不会去查——留在文档版就够了
    if not dq:
        ob = L["objectives"]
        o.append('<div class="c lead-only"><h3>三层目标</h3>'
                 + "".join(f'<div class="box tip"><p><span class="lb">{k}</span>{E(ob[v])}</p></div>'
                           for k, v in [("知道","head"),("感受","heart"),("去做","hands")]) + "</div>")
    o.append("</section>")

    seen, tot = {}, {}
    for s2 in L["flow"]:
        if s2["kind"] in KIND_SHOW: tot[s2["kind"]] = tot.get(s2["kind"], 0) + 1
    n = 0
    for seg in L["flow"]:
        k = seg["kind"]
        if k not in KIND_SHOW: continue
        seen[k] = seen.get(k, 0) + 1
        n += 1
        base = LABEL[k]
        label = base + (f" · 第 {seen[k]} 轮" if tot[k] > 1 else "")
        sid = f"l{idx}s{n}"; secs.append((sid, label))
        o.append(f'<section class="sec" id="{sid}"><h2>{E(label)}</h2>')
        if seg.get("pastoralNote"):
            o.append(f'<div class="guard lead-only"><p><span class="lb">牧养</span>{E(seg["pastoralNote"])}</p></div>')

        if k == "朗读":
            mode = seg.get("readingMode", "一人通读")
            o.append(f'<div class="c"><h3>{E(mode)}</h3>')
            if seg.get("leaderNote"):
                # 这也是带领材料：它先说破了本段的味道，组员不该在观察之前看见
                o.append(f'<div class="box tip lead-only"><p><span class="lb">留意</span>{E(seg["leaderNote"])}</p></div>')
            o.append("</div></section>")
            continue

        if seg.get("leaderNote"):
            o.append(f'<div class="c lead-only"><div class="box tip"><p><span class="lb">提示</span>{E(seg["leaderNote"])}</p></div></div>')
        for i, q in enumerate(seg.get("questions", []), 1):
            alts = q.get("alts", [])
            depth = q.get("depth", 0)
            sv = ""
            if sk and q.get("serves") is not None and q["serves"] < len(sk):
                sv = f'<span class="sv">{q["serves"]+1} · {E(sk[q["serves"]]["ask"])}</span>'
            dtag = sv + (f'<span class="dep">需要背景 L{depth}</span>' if depth else "")
            o.append(f'<div class="q">'
                     f'<div class="qh"><span class="no">{i}</span>'
                     f'<h3 data-base="{A(q["text"])}">{E(q["text"])}</h3></div>')
            if alts:
                btns = "".join(f'<button class="alt" data-t="{A(a["text"])}">{E(a["when"])}</button>'
                               for a in alts)
                o.append('<div class="alts lead-only">'
                         '<button class="alt on" data-t="">原问法</button>' + btns + "</div>")
            if dtag:
                o.append(f'<div class="lead-only">{dtag}</div>')
            if q.get("expectedAnswer"):
                b = f'　<b>依据 {basis(q["textualBasis"])}</b>' if q.get("textualBasis") else ""
                o.append(f'<div class="box ans lead-only"><p><span class="lb">参考</span>{E(q["expectedAnswer"])}{b}</p></div>')
            fu = q.get("followUps", [])
            if fu:   # 每题固定两个盒子：参考 + 提示，追问合并进提示
                o.append(f'<div class="box tip lead-only"><p><span class="lb">提示</span>{E("　".join(fu))}</p></div>')
            o.append("</div>")
        o.append("</section>")

    if L.get("crossReferences"):
        n += 1; sid = f"l{idx}s{n}"; secs.append((sid, "经文"))
        o.append(f'<section class="sec" id="{sid}"><h2>平行经文</h2><div class="c">'
                 + "".join(f'<div class="xr"><span class="r">{E(x["ref"])}</span><span class="p">'
                           + ('<span class="al">现场读</span>' if x.get("readAloud") else "")
                           + f'{E(x.get("purpose") or x.get("why", ""))}</span></div>' for x in L["crossReferences"])
                 + "</div></section>")

    if L.get("factChecks"):
        n += 1; sid = f"l{idx}s{n}"; secs.append((sid, "核查"))
        o.append(f'<section class="sec" id="{sid}"><h2>事实核查</h2>'
                 '<div class="c"><p style="font-size:.88rem">组员当场能翻圣经核对的断言。'
                 '<b>被质疑时一起数，数错了就认。</b></p></div><div class="lead-only">')
        for fc in L["factChecks"]:
            o.append(f'<div class="fc" data-t="{E(fc["type"])}"><div class="cl">{E(fc["claim"])}'
                     f'<span class="cf {CF[fc["confidence"]]}">{E(fc["confidence"])}</span></div>'
                     '<div class="ev">' + "".join(f"<span>{E(e)}</span>" for e in fc["evidence"]) + "</div>"
                     + (f'<div class="nt">{E(fc["note"])}</div>' if fc.get("note") else "") + "</div>")
        o.append("</div></section>")

    if L.get("disputedIssues"):
        n += 1; sid = f"l{idx}s{n}"; secs.append((sid, "分级"))
        o.append(f'<section class="sec" id="{sid}"><h2>议题分级</h2><div class="lead-only">')
        for d in L["disputedIssues"]:
            nm, col = TIER[d["tier"]]
            o.append(f'<div class="tier" data-tier="{d["tier"]}" style="--tc:{col}"><div class="lb">{nm}</div>'
                     f'<h3>{E(d["issue"])}</h3>')
            for ps in d.get("positions", []):
                o.append(f'<p class="pos">{E(ps["view"])} <i>{E(ps["basis"])}</i></p>')
            if d.get("leaderScript"):
                o.append(f'<div class="box tip" style="margin-top:8px"><p><span class="lb">回应</span>{E(d["leaderScript"])}</p></div>')
            o.append("</div>")
        o.append("</div></section>")

    if L.get("pitfalls"):
        n += 1; sid = f"l{idx}s{n}"; secs.append((sid, "偏差"))
        o.append(f'<section class="sec" id="{sid}"><h2>预判偏差</h2><div class="lead-only">')
        for pf in L["pitfalls"]:
            kd = f'<span class="kind">{E(pf["type"])}</span>' if pf.get("type") else ""
            o.append(f'<div class="pit"><div class="said">「{E(pf["misreading"])}」{kd}</div>'
                     f'<div class="box tip"><p><span class="lb">回应</span>{E(pf["response"])}</p></div></div>')
        o.append("</div></section>")

    n += 1; sid = f"l{idx}s{n}"; secs.append((sid, "收尾"))
    o.append(f'<section class="sec" id="{sid}"><h2>回应与代祷</h2><div class="c">'
             '<p>留几分钟安静，各人在神面前回应：这段经文对我说了什么，我要怎样回应祂。<b>愿意说的就说，不点名、不写下来，下次也不汇报。</b>然后彼此代祷——有人说了具体的事，就为那件事具体地祷告。</p>')
    if L.get("leaderSelfApplication"):
        o.append(f'<div class="box tip lead-only"><p><span class="lb">自己先做</span>{E(L["leaderSelfApplication"])}</p></div>')
    o.append('</div><p class="end">「简化」收起参考思路与带领材料，单条可以点开 · 这一页不收集任何内容</p></section>')
    o.append("</div>")
    return "".join(o), secs


def build(series_dir, dest):
    jd = Path(series_dir) / "json"
    S = json.loads((jd / "series.json").read_text(encoding="utf-8"))
    Ls = [json.loads((jd / f).read_text(encoding="utf-8")) for f in S["lessons"]]

    bodies, metas, seen = [], [], {}
    for i, L in enumerate(Ls):
        bid = SC.FULL.get(L["passage"]["book"])
        h, secs = lesson_html(L, i, bid, seen)
        h = SC.linkify_html(h, bid, seen, SC.span_chapters(L["passage"]))
        bodies.append(h); metas.append({"secs": secs})
    refs = SC.payload(seen)

    home = (f'<a class="home" href="{HOME}">‹ 目录</a>' if HOME else "")
    row1 = ""
    if len(Ls) > 1:
        row1 = ('<div class="row1" id="row1">' + "".join(
            f'<button class="{"on" if i==0 else ""}">第 {i+1} 课</button>' for i in range(len(Ls)))
            + "</div>")

    js = JS.replace("__LESSONS__", json.dumps(metas, ensure_ascii=False)).replace("__KEY__", S["id"])
    out = f"""<title>{E(S["title"])} · 现场版</title>
<style>{CSS}{refui.css(refui.APP)}</style>
<div class="app"><div class="notch"></div>
<div class="bar">{home}<h1>{E(S["title"])}</h1>
  <button class="pill" id="view" aria-pressed="true">详细</button></div>
<div class="rows">{row1}<div class="chips" id="chips"></div></div>
<div class="scroll" id="scroll">{"".join(bodies)}</div>
<button class="fab" id="fab" aria-label="设置"><svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1Z"/></svg></button>
<div class="sheet" id="sheet" hidden>
  <div class="r"><span class="k">字号</span><button class="pill" data-fs="0">标准</button>
    <button class="pill" data-fs="1">大</button><button class="pill" data-fs="2">特大</button></div>
  <div class="r"><span class="k">深浅</span><button class="pill" data-th="auto">跟随</button>
    <button class="pill" data-th="light">浅</button><button class="pill" data-th="dark">深</button></div>
</div>
<div class="dock"><div class="track"><i id="fill"></i></div>
  <div class="rw"><button class="btn a" id="prev"><svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M15 5.5 8.5 12 15 18.5"/></svg><span>上一节</span></button>
    <span class="pgn" id="pos">1 / 1</span>
    <button class="btn b" id="next"><span>下一节</span><svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M9 5.5 15.5 12 9 18.5"/></svg></button></div></div>
</div>
<script>window.__V={json.dumps(refs, ensure_ascii=False, separators=(",", ":"))};window.__BIB={json.dumps(BIBLE)};</script>\n<script>{refui.JS}</script>\n<script>{js}</script>"""
    dest = Path(dest); dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text(out, encoding="utf-8")
    print(f"已生成 {dest}（{len(Ls)} 课，{len(out):,} 字节）")


if __name__ == "__main__":
    sd = ROOT / (sys.argv[1] if len(sys.argv) > 1 else "series/创世记32")
    out = sys.argv[2] if len(sys.argv) > 2 else ROOT / "web" / (Path(sd).name + "-现场版.html")
    build(sd, out)
