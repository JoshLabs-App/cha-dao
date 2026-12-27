#!/usr/bin/env python3
"""从 catalog.json 生成目录页 web/目录.html。

加新课：在 catalog.json 里登记一行，重跑本脚本。
app 字段为 null 表示该课还没有手机版——切到手机版时它会标为「暂无」，仍可点进文档版。
"""
import html, json, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
E = lambda x: html.escape(str(x), quote=False)

CSS = """
:root{
  --sans:"PingFang SC","Hiragino Sans GB","Microsoft YaHei",system-ui,-apple-system,sans-serif;
  --serif:"Songti SC","STSong","SimSun",serif;
  --ground:#FBF4E4; --card:#FFFDF7; --edge:#EADFC6;
  --ink:#2C2A24; --ink2:#6B6456; --ink3:#A09884;
  --amber:#FFB100; --amber-d:#DB9600; --amber-bg:#FFEFD4;
  --leaf:#79B457; --leaf-d:#5C9040; --leaf-bg:#ECF4E2;
  --clay:#C9603F; --clay-bg:#FAE9E2;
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
html{font-size:16px;-webkit-text-size-adjust:100%;scrollbar-gutter:stable both-edges}
body{margin:0;background:var(--ground);color:var(--ink);font-family:var(--sans);
  font-size:1rem;line-height:1.62;-webkit-font-smoothing:antialiased}
:focus-visible{outline:3px solid var(--leaf-d);outline-offset:2px}
.wrap{max-width:34rem;margin:0 auto;
  padding:0 max(16px,env(safe-area-inset-right)) 40px max(16px,env(safe-area-inset-left))}

.bar{position:sticky;top:0;z-index:20;background:color-mix(in srgb,var(--ground) 92%,transparent);
  backdrop-filter:blur(12px);border-bottom:1.5px solid var(--edge)}
.bar .wrap{display:flex;align-items:center;gap:9px;padding-top:max(12px,env(safe-area-inset-top));
  padding-bottom:11px}
.bar h1{font-size:1.05rem;font-weight:800;margin:0;flex:1;white-space:nowrap}
.sw{display:flex;gap:4px;flex:none}
.sw button{border:1.5px solid var(--edge);background:var(--card);color:var(--ink2);
  font-family:inherit;font-weight:700;font-size:.76rem;padding:7px 12px;border-radius:99px;
  cursor:pointer;white-space:nowrap;-webkit-tap-highlight-color:transparent}
.sw button[aria-pressed="true"]{background:var(--amber);border-color:var(--amber);color:#2C2A24}

header.top{padding:26px 0 6px}
header.top p{font-size:.92rem;color:var(--ink2);margin:0}
h2.grp{font-size:.82rem;font-weight:800;color:var(--ink3);letter-spacing:.08em;
  margin:26px 0 4px;display:flex;align-items:center;gap:9px}
h2.grp::after{content:"";flex:1;height:1.5px;background:var(--edge)}
p.gnote{font-size:.8rem;color:var(--ink3);margin:0 0 10px}

a.item{display:block;text-decoration:none;color:inherit;background:var(--card);
  border:1.5px solid var(--edge);border-radius:16px;padding:13px 15px;margin-bottom:8px;
  -webkit-tap-highlight-color:transparent}
a.item:active{border-color:var(--amber)}
a.item[aria-disabled="true"]{opacity:.45;pointer-events:none}
.hd{display:flex;align-items:center;gap:8px;flex-wrap:wrap;margin-bottom:3px}
.ref{font-size:.74rem;font-weight:800;color:#2C2A24;background:var(--amber);
  padding:2px 9px;border-radius:99px;white-space:nowrap}
.ti{font-size:1.02rem;font-weight:700;flex:1;min-width:8em}
.n{font-size:.72rem;font-weight:700;color:var(--leaf-d);border:1.5px solid var(--leaf);
  padding:1px 8px;border-radius:99px;white-space:nowrap}
.care{font-size:.72rem;font-weight:700;color:var(--clay);border:1.5px solid var(--clay);
  padding:1px 8px;border-radius:99px;white-space:nowrap}
.sub{font-size:.86rem;color:var(--ink2);margin:0}
.miss{font-size:.78rem;color:var(--ink3);margin:5px 0 0}

/* ── 只准上下，不准左右 ── */
html,body{overflow-x:hidden;overscroll-behavior-x:none}
body{overflow-wrap:anywhere;word-break:break-word}
.ti,.sub,.bar h1{min-width:0}
.ref,.n,.care{white-space:normal}

footer{margin-top:30px;padding-top:16px;border-top:1.5px solid var(--edge);
  font-size:.8rem;color:var(--ink3)}
footer b{color:var(--ink2)}
"""

def build(cat, dest):
    groups = []
    for g in cat["groups"]:
        items = []
        for it in g["items"]:
            n = (f'<span class="n">{E(it["tag"])}</span>' if it.get("tag") else
                 f'<span class="n">{it["lessons"]} 课</span>' if it["lessons"] else
                 '<span class="n">速查</span>')
            care = '<span class="care">牧养预备</span>' if it.get("care") else ""
            items.append(
              f'<a class="item" data-doc="{E(it["doc"])}" data-app="{E(it["app"]) if it.get("app") else ""}" '
              f'data-split="{E(it["split"]) if it.get("split") else ""}" '
              f'href="{E(it["doc"])}" target="_blank" rel="noopener">'
              f'<div class="hd"><span class="ref">{E(it["ref"])}</span>'
              f'<span class="ti">{E(it["title"])}</span>{n}{care}</div>'
              f'<p class="sub">{E(it["sub"])}</p>'
              f'<p class="miss" hidden></p></a>')
        note = f'<p class="gnote">{E(g["note"])}</p>' if g.get("note") else ""
        groups.append(f'<h2 class="grp">{E(g["name"])}</h2>{note}' + "".join(items))

    total = sum(i["lessons"] for g in cat["groups"] for i in g["items"])
    body = f"""<title>{E(cat["title"])}</title>
<style>{CSS}</style>
<div class="bar"><div class="wrap">
  <h1>{E(cat["title"])}</h1>
  <div class="sw" role="group" aria-label="版式">
    <button id="app" aria-pressed="true">手机版</button>
    <button id="doc" aria-pressed="false">文档版</button>
    <button id="spl" aria-pressed="false">并排</button>
  </div>
</div></div>
<div class="wrap">
  <header class="top"><p>共 {total} 课。点一条打开。右上角切版式：<b>手机版</b>带组现场用，<b>文档版</b>备课／打印用，<b>并排</b>是左边圣经、右边课程（电脑上默认这个）。</p></header>
  {"".join(groups)}
  <footer>
    <p><b>文档版</b>适合备课和打印，<b>手机版</b>是带组现场用的一步一屏界面。</p>
    <p>标着「牧养预备」的课涉及创伤性内容，<b>带组前务必先读那一段</b>。</p>
  </footer>
</div>
<script>
const items=[...document.querySelectorAll(".item")], K="bs-catalog-mode",
      B={{doc:document.getElementById("doc"),app:document.getElementById("app"),
         split:document.getElementById("spl")}},
      NAME={{app:"手机版",split:"并排版"}};
function setMode(m){{
  for(const k in B) B[k].setAttribute("aria-pressed",String(k===m));
  items.forEach(a=>{{
    const u=m==="doc"?a.dataset.doc:(a.dataset[m]||"");
    a.href = u || a.dataset.doc;
    const miss=a.querySelector(".miss");
    miss.hidden = !!u || m==="doc";
    if(!miss.hidden) miss.textContent = "这一课还没有"+NAME[m]+" · 点进去看文档版";
  }});
  try{{localStorage.setItem(K,m);}}catch(e){{}}
}}
for(const k in B) B[k].onclick=()=>setMode(k);
let m=""; try{{m=localStorage.getItem(K)||"";}}catch(e){{}}
if(!m) m = (window.innerWidth>=900 ? "split" : "app");
setMode(m);
</script>"""
    Path(dest).write_text(body, encoding="utf-8")
    print(f"已生成 {dest}（{total} 课，{sum(len(g['items']) for g in cat['groups'])} 条）")

if __name__ == "__main__":
    cat = json.loads((ROOT/"catalog.json").read_text(encoding="utf-8"))
    build(cat, sys.argv[1] if len(sys.argv)>1 else ROOT/"web"/"目录.html")
