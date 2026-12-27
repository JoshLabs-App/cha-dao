#!/usr/bin/env python3
"""把方法论（docs/00–09）出成公开网页：`cd.askbible.me/method/`。

    python3 scripts/import_docs.py        # 先把 docs 编成块（App 也用这一份）
    python3 scripts/build_method_web.py   # 再出网页
    cd cd-site && npx wrangler pages deploy public --project-name chadao --branch main

读 `ios/ChaDao/Resources/method/*.json`（和 App 内「方法」页同一份块），
写 `cd-site/public/method/index.html` + 每篇一个 `<id>.html`。
cd-site 的 functions 先查 R2 桶，桶里没有才回落到这些静态页，所以不用往桶里传。

为什么要有（JOSHUA 2026-10-06「我们的方法论公开，我们的理念公开」→ O-44「要的」）：
没装 App 的人也能看我们怎么做、凭什么做。重跑安全：输出目录先清后写。
"""
from __future__ import annotations

import html
import json
import os
import re
import shutil

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "ios/ChaDao/Resources/method")
OUT = os.path.join(ROOT, "cd-site/public/method")

CSS = """
:root{
  --serif:"Songti SC","STSong","Noto Serif SC","SimSun",serif;
  --sans:"PingFang SC","Hiragino Sans GB","Microsoft YaHei",system-ui,-apple-system,sans-serif;
  --ground:var(--cd-ground); --card:var(--cd-card); --edge:var(--cd-edge);
  --ink:var(--cd-ink); --ink2:var(--cd-ink-2); --amber:var(--cd-amber); --amber-d:var(--cd-amber-d); --amber-bg:var(--cd-amber-bg);
}
*{box-sizing:border-box}
html{-webkit-text-size-adjust:100%}
body{margin:0;background:var(--ground);color:var(--ink);font-family:var(--serif);
  font-size:17px;line-height:1.75;-webkit-font-smoothing:antialiased;
  text-spacing-trim:space-first;hanging-punctuation:first allow-end}
.wrap{max-width:42rem;margin:0 auto;padding:0 max(16px,env(safe-area-inset-right)) 64px max(16px,env(safe-area-inset-left))}
a{color:var(--amber-d)}
nav.top{padding:max(16px,env(safe-area-inset-top)) 0 0;font-family:var(--sans);font-size:14px}
nav.top a{text-decoration:none}
h1,h2,h3{text-wrap:balance}
h1{font-size:28px;line-height:1.35;margin:20px 0 12px}
h2{font-size:22px;line-height:1.4;margin:36px 0 10px}
h3{font-size:18px;margin:26px 0 6px}
p{margin:0 0 14px}
p,li,blockquote{text-wrap:pretty}
hr{border:0;border-top:1px solid var(--edge);margin:28px 0}
ul.l,ol.l{margin:0 0 14px;padding-left:1.4em}
li{margin:4px 0}
blockquote{margin:0 0 16px;padding:10px 14px;border-left:3px solid var(--amber);background:var(--amber-bg);border-radius:0 8px 8px 0}
pre{overflow-x:auto;background:var(--card);border:1px solid var(--edge);border-radius:8px;padding:12px;font-size:13px;line-height:1.5}
code{font-family:ui-monospace,Menlo,monospace;font-size:.9em}
.tbl{overflow-x:auto;margin:0 0 16px}
table{border-collapse:collapse;min-width:100%;font-size:15px;line-height:1.55}
th,td{border:1px solid var(--edge);padding:8px 10px;text-align:left;vertical-align:top}
th{background:var(--card);font-family:var(--sans);font-size:14px}
.lead{color:var(--ink2)}
.stance{border-top:1px solid var(--edge);border-bottom:1px solid var(--edge);padding:20px 0;margin:24px 0}
.stance h2{margin:0 0 8px}
.life{border-left:2px solid var(--amber);padding-left:12px;margin:12px 0}
.life .k{font-size:13px;color:var(--amber-d);font-family:var(--sans)}
.life div{font-size:19px}
.life small{font-size:13px;color:var(--ink2);margin-left:8px}
.small{font-size:14px;color:var(--ink2)}
a.doc{display:block;text-decoration:none;color:inherit;background:var(--card);border:1px solid var(--edge);
  border-radius:12px;padding:14px 16px;margin:0 0 10px}
a.doc b{display:block;font-size:18px}
a.doc span{font-size:15px;color:var(--ink2)}
footer{margin-top:40px;font-family:var(--sans);font-size:13px;color:var(--ink2)}
html[data-embed="1"] nav.top,html[data-embed="1"] footer{display:none!important}
html[data-embed="1"] .wrap{padding-top:12px;padding-bottom:24px}
"""


def inline(s: str) -> str:
    s = html.escape(s, quote=False)
    s = re.sub(r"`([^`]+)`", r"<code>\1</code>", s)
    s = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", s)
    s = re.sub(r"(?<![*\w])\*([^*\n]+?)\*(?!\*)", r"<em>\1</em>", s)
    return s


# 文档是写给开发和带领者的，里面夹着「Josh 定」、文件路径、`build.py` 这类内部标注。
# 网页是公开的，出页时去掉；源文档不动（App 内方法页照旧显示原文）。
INTERNAL = r"Josh|JOSHUA|ToolNote|build\.py|DECISIONS|OPEN-ITEMS|授权登记|\.md`"
DROP_BLOCK = re.compile(r"^这是 Josh 的核心|^\*\*真要改的话\*\*|授权登记\.md")


def clean(s: str) -> str:
    # 去掉带内部标注的全角括号整段：（2026-09-25 Josh 定）、（`build.py` 缺出处直接拦截）
    s = re.sub(r"（[^（）]*(?:%s)[^（）]*）" % INTERNAL, "", s)
    # 方法论互相引用（`03-提问库.md`、`docs/05`）和模板（`templates/备课工作表.md`）改成书名号篇名
    s = re.sub(r"`(?:\.\./)?(?:docs/)?(\d\d)-([^`/]+?)\.md`", r"《\1 \2》", s)
    s = re.sub(r"`templates/([^`/]+?)\.md`", r"《\1》", s)
    # 剩下指向内部文件的整句（授权明细见 `…`。）才去掉
    s = re.sub(r"[^。；]*`[^`]*\.md`[^。；]*[。；]?", "", s)
    return s.strip()


def render(blocks: list[dict]) -> str:
    blocks = [b for b in blocks if not DROP_BLOCK.search(b.get("text", ""))]
    for b in blocks:
        if "text" in b and b["t"] != "code":
            b["text"] = clean(b["text"])
    blocks = [b for b in blocks if b["t"] in ("hr", "table", "code") or b.get("text")]
    out: list[str] = []
    open_list: str | None = None  # "ul" / "ol"

    def close():
        nonlocal open_list
        if open_list:
            out.append(f"</{open_list}>")
            open_list = None

    for b in blocks:
        t = b["t"]
        if t in ("li", "ol"):
            tag = "ul" if t == "li" else "ol"
            if open_list != tag:
                close()
                start = f' start="{b.get("num", 1)}"' if tag == "ol" and b.get("num", 1) != 1 else ""
                out.append(f'<{tag} class="l"{start}>')
                open_list = tag
            pad = f' style="margin-left:{b.get("level", 0) * 1.2}em"' if b.get("level") else ""
            out.append(f"<li{pad}>{inline(b['text'])}</li>")
            continue
        close()
        if t in ("h1", "h2", "h3"):
            out.append(f"<{t}>{inline(b['text'])}</{t}>")
        elif t == "p":
            out.append(f"<p>{inline(b['text'])}</p>")
        elif t == "quote":
            out.append(f"<blockquote>{inline(b['text'])}</blockquote>")
        elif t == "code":
            out.append(f"<pre>{html.escape(b['text'])}</pre>")
        elif t == "hr":
            out.append("<hr>")
        elif t == "table":
            head = "".join(f"<th>{inline(c)}</th>" for c in b["head"])
            rows = "".join("<tr>" + "".join(f"<td>{inline(c)}</td>" for c in r) + "</tr>" for r in b["rows"])
            out.append(f'<div class="tbl"><table><thead><tr>{head}</tr></thead><tbody>{rows}</tbody></table></div>')
    close()
    return "\n".join(out)


def page(title: str, desc: str, body: str, back: bool, path: str = "") -> str:
    nav = '<nav class="top"><a href="./">‹ 查到 · 理念与方法</a></nav>' if back else ""
    site_meta = json.dumps({"v": "method", "title": title}, ensure_ascii=False)
    return f"""<!doctype html>
<html lang="zh-Hans">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<title>{html.escape(title)}</title>
<meta name="description" content="{html.escape(desc)}">
<link rel="canonical" href="https://cd.askbible.me/method/{path}">
<meta property="og:type" content="article"><meta property="og:site_name" content="查到">
<meta property="og:title" content="{html.escape(title)}"><meta property="og:description" content="{html.escape(desc)}">
<meta property="og:image" content="https://cd.askbible.me/app-icon.png"><link rel="icon" href="/app-icon.png">
<link rel="alternate" type="text/plain" title="LLMs.txt" href="https://cd.askbible.me/llms.txt">
<link rel="mcp-server" href="https://chadao-bible.joshlabs.app/mcp">
<link rel="stylesheet" href="/assets/tokens.css">
<style>{CSS}</style>
<script>if(/[?&]embed=(1|true)(?:&|$)/i.test(location.search))document.documentElement.setAttribute("data-embed","1");</script>
</head>
<body><div class="wrap">
{nav}
{body}
<footer>查到 · 小组查经 · <a href="/">下载 App</a></footer>
</div><script>window.__SITE={site_meta}</script></body>
</html>
"""


STANCE = """<section class="stance">
<h2>工具只做参考</h2>
<p class="lead">智能工具能帮我们更方便地查找资料、提供线索，却不能叫人认识神。</p>
<div class="life">
<div class="k">真正的生命</div>
<div>来自上帝<small>约翰福音 3:16</small></div>
<div>来自基督耶稣的救赎<small>以弗所书 1:7</small></div>
<div>来自圣灵的感动<small>约翰福音 16:13</small></div>
</div>
<p class="small">「你们查考圣经……然而，你们不肯到我这里来得生命。」约翰福音 5:39-40</p>
<p class="small">圣经才是最终的权威。这里的资料由编者借助智能工具整理，只能帮你查找，不能代替圣经；请亲自查考（使徒行传 17:11），求圣灵光照。</p>
</section>"""


def main() -> None:
    index = json.load(open(os.path.join(SRC, "index.json"), encoding="utf-8"))["docs"]
    shutil.rmtree(OUT, ignore_errors=True)
    os.makedirs(OUT)

    items = []
    for d in index:
        blocks = json.load(open(os.path.join(SRC, f"{d['id']}.json"), encoding="utf-8"))["blocks"]
        with open(os.path.join(OUT, f"{d['id']}.html"), "w", encoding="utf-8") as f:
            f.write(page(f"{d['title']} · 查到", d.get("summary", ""), render(blocks), back=True, path=d["id"]))
        items.append(f'<a class="doc" href="{d["id"]}"><b>{inline(d["title"])}</b>'
                     f'<span>{inline(d.get("summary", ""))}</span></a>')

    body = f"""<h1>查到 · 我们的理念与方法</h1>
<p class="lead">「查到」是一个免费的小组查经 App。下面是它背后的全部理念和方法，公开给所有人看、核对、指正。</p>
{STANCE}
<h2>方法论</h2>
<p class="small">从 00《设计原则》读起：它说明这套材料凭什么这样做。</p>
{''.join(items)}"""
    with open(os.path.join(OUT, "index.html"), "w", encoding="utf-8") as f:
        f.write(page("查到 · 理念与方法", "查到小组查经 App 的理念与方法论，公开给所有人看。", body, back=False))
    print(f"{len(index)} 篇 + 目录 → {OUT}")


if __name__ == "__main__":
    main()
