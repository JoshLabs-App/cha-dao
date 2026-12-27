"""整站静态构建共用路径、书卷元数据、课程收集与 HTML 页壳模板。"""
import html
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
WEB = ROOT / "web"
SERIES = ROOT / "series"
CUV = ROOT / "data" / "cuv"
OUT = ROOT / "cd-site" / "public"
APP_RES = ROOT / "ios" / "ChaDao" / "Resources"
SITE = "https://cd.askbible.me"
MCP_PUBLIC_URL = "https://chadao-bible.joshlabs.app/mcp"

BOOKS = json.loads((CUV / "_books.json").read_text(encoding="utf-8"))["books"]
BY_NAME = {b["name"]: b for b in BOOKS}
BY_ID = {b["id"]: b for b in BOOKS}
VERSIONS = {"main": ("", "讲义"), "live": ("-现场版", "现场版"), "split": ("-并排版", "并排版")}
ARTIFACT = re.compile(r"https://claude\.ai/code/artifact/[0-9a-f-]+")
PUBLISHER = {"@type": "Organization", "name": "查到", "url": f"{SITE}/", "logo": f"{SITE}/app-icon.png"}


def esc(s):
    return html.escape(str(s or ""), quote=True)


def slug(bid):
    return bid.lower()


def study_url(bid, c, v="main"):
    u = f"/study/{slug(bid)}/{c}"
    return u if v == "main" else f"{u}/{v}"


def artifact_map():
    """catalog.json 里登记的 claude.ai 地址 → 站内地址（目录 / 圣经 / 方法 / 各课三种版式）。"""
    cat = json.loads((ROOT / "catalog.json").read_text(encoding="utf-8"))
    m = {cat.get("home", ""): "/study/", cat.get("bible", ""): "/bible/"}
    for g in cat["groups"]:
        for it in g["items"]:
            st = it.get("series")
            mm = re.fullmatch(r"(.+?)(\d{2,3})", st or "")
            if mm and mm.group(1) in BY_NAME:
                bid, c = BY_NAME[mm.group(1)]["id"], int(mm.group(2))
                for k, v in (("doc", "main"), ("app", "live"), ("split", "split")):
                    if it.get(k):
                        m[it[k]] = study_url(bid, c, v)
            elif g["name"] == "方法":
                for k in ("doc", "app"):
                    if it.get(k):
                        m[it[k]] = "/method/"
    m.pop("", None)
    return m


def lessons():
    """[(book, chapter, stem, meta)]，按圣经顺序。"""
    order = {b["id"]: i for i, b in enumerate(BOOKS)}
    out = []
    for f in WEB.glob("*.html"):
        m = re.fullmatch(r"(.+?)(\d{2,3})\.html", f.name)
        if not m or m.group(1) not in BY_NAME:
            continue
        b, c = BY_NAME[m.group(1)], int(m.group(2))
        stem = f.stem
        meta = {}
        sj = SERIES / stem / "json" / "series.json"
        if sj.exists():
            meta = json.loads(sj.read_text(encoding="utf-8"))
        out.append((b, c, stem, meta))
    out.sort(key=lambda x: (order[x[0]["id"]], x[1]))
    return out


def head_tags(title, desc, path, extra="", canonical=None):
    t, d = esc(title), esc(desc)
    return (f'<meta name="description" content="{d}">'
            f'<link rel="canonical" href="{SITE}{canonical or path}">'
            f'<meta property="og:type" content="article"><meta property="og:site_name" content="查到">'
            f'<meta property="og:title" content="{t}"><meta property="og:description" content="{d}">'
            f'<meta property="og:url" content="{SITE}{path}">'
            f'<meta property="og:image" content="{SITE}/app-icon.png">'
            f'<link rel="icon" href="/app-icon.png">'
            f'<link rel="alternate" type="text/plain" title="LLMs.txt" href="{SITE}/llms.txt">'
            f'<link rel="mcp-server" href="{MCP_PUBLIC_URL}">'
            f'<link rel="stylesheet" href="/assets/tokens.css">{extra}')


def jsonld(items):
    """结构化数据（Google 富结果：面包屑等）。items 是若干 schema.org 对象。"""
    return ('<script type="application/ld+json">'
            + json.dumps({"@context": "https://schema.org", "@graph": items}, ensure_ascii=False, separators=(",", ":"))
            .replace("</", "<\\/") + "</script>")


def site_script(info):
    return (f'<script>window.__SITE={json.dumps(info, ensure_ascii=False)}</script>'
            '<script src="/assets/site.js" defer></script>')


def desc_of(b, c, meta):
    d = meta.get("bigIdea") or meta.get("subtitle") or ""
    u = "篇" if b["id"] == "PSA" else "章"
    return f"{b['name']} {c} {u}小组查经：{d}" if d else f"{b['name']} {c} {u}小组查经讲义（观察 · 解释 · 神学综合 · 应用）"


CSS = """
:root{
  --serif:"Songti SC","STSong","Noto Serif SC","SimSun",serif;
  --song:"ChaDao Song","Songti SC","STSong",serif;
  --sans:"PingFang SC","Hiragino Sans GB","Microsoft YaHei",system-ui,-apple-system,sans-serif;
  --ground:var(--cd-ground); --card:var(--cd-card); --edge:var(--cd-edge);
  --ink:var(--cd-ink); --ink2:var(--cd-ink-2); --amber:var(--cd-amber); --amber-d:var(--cd-amber-d); --amber-bg:var(--cd-amber-bg);
}
*{box-sizing:border-box}
html{-webkit-text-size-adjust:100%}
body{margin:0;background:var(--ground);color:var(--ink);font-family:var(--sans);
  font-size:17px;line-height:1.7;-webkit-font-smoothing:antialiased;
  text-spacing-trim:space-first;hanging-punctuation:first allow-end}
/* 大标题、主标题用 App 那款粗宋体，正文黑体（同 App） */
h1,h2,.grid a,.grid span,a.ch b,.store a b{font-family:var(--song);font-weight:700}
h1,h2{text-wrap:balance}
.wrap{max-width:46rem;margin:0 auto;padding:0 max(16px,env(safe-area-inset-right)) 72px max(16px,env(safe-area-inset-left))}
a{color:var(--amber-d)}
nav.top{display:flex;flex-wrap:wrap;gap:10px 16px;align-items:center;padding:max(16px,env(safe-area-inset-top)) 0 0;font-family:var(--sans);font-size:14px}
nav.top a{text-decoration:none} nav.top .sp{flex:1}
h1{font-size:28px;line-height:1.35;margin:20px 0 10px}
h2{font-size:20px;line-height:1.4;margin:32px 0 10px}
p{margin:0 0 14px}
p,li,.lead,a.ch span{text-wrap:pretty}
.lead{color:var(--ink2)}
.small{font-size:14px;color:var(--ink2)}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(8.5rem,1fr));gap:8px}
.grid a,.grid span{display:block;text-decoration:none;color:inherit;background:var(--card);border:1px solid var(--edge);
  border-radius:10px;padding:10px 12px;font-size:16px}
.grid a small,.grid span small{display:block;font-family:var(--sans);font-size:12px;color:var(--ink2)}
.grid span{opacity:.5}
a.ch{display:block;text-decoration:none;color:inherit;background:var(--card);border:1px solid var(--edge);
  border-radius:12px;padding:12px 16px;margin:0 0 8px}
a.ch b{display:block;font-size:17px}
a.ch span{font-size:14px;color:var(--ink2);display:block;line-height:1.6}
.cta{display:flex;flex-wrap:wrap;gap:10px;margin:18px 0}
.cta a{font-family:var(--sans);font-size:15px;text-decoration:none;border-radius:999px;padding:9px 18px;
  border:1px solid var(--amber);color:var(--amber-d)}
.cta a.p{background:var(--amber);border-color:var(--amber);color:#2C2A24;font-weight:600}
.stance{border-top:1px solid var(--edge);border-bottom:1px solid var(--edge);padding:18px 0;margin:28px 0}
.stance h2{margin:0 0 8px}
footer{margin-top:44px;font-family:var(--sans);font-size:13px;color:var(--ink2)}
html[data-embed="1"] nav.top,html[data-embed="1"] footer{display:none!important}
html[data-embed="1"] .wrap{padding-top:12px;padding-bottom:24px}
"""


def page(title, desc, path, body, extra_head="", wrap_cls=""):
    return f"""<!doctype html>
<html lang="zh-Hans">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<title>{esc(title)}</title>
{head_tags(title, desc, path)}{extra_head}
<style>{CSS}</style>
<script>if(/[?&]embed=(1|true)(?:&|$)/i.test(location.search))document.documentElement.setAttribute("data-embed","1");</script>
</head>
<body><div class="wrap{wrap_cls}">
<nav class="top"><a href="/">查到</a><a href="/web/">网页版</a><a href="/study/">查经目录</a><a href="/method/">理念与方法</a><a href="/cuv/">圣经</a><span class="sp"></span></nav>
{body}
<footer>查到 · 免费的小组查经工具 · 经文：和合本（简体，公有领域）· 资料只做参考，请拿圣经来核对（徒 17:11）· <a href="https://askbible.me/">AskBible 信仰平台</a> · <a href="/download">下载 App</a> · <a href="/privacy">隐私政策</a></footer>
</div>{site_script({"v": "index", "title": title})}</body>
</html>
"""


def w(p, s):
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(s, encoding="utf-8")
