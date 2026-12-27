"""三版式查经课页（讲义 / 现场版 / 并排版）HTML 补丁与写出。"""
import json
import re
import urllib.parse

from site_builder.common import (
    ARTIFACT,
    BOOKS,
    OUT,
    PUBLISHER,
    SITE,
    VERSIONS,
    WEB,
    desc_of,
    esc,
    head_tags,
    jsonld,
    site_script,
    slug,
    study_url,
)


def patch_common(s, b, c, v, meta, all_lessons):
    s = s.replace('window.__BIB="https://claude.ai/code/artifact/eea4b629-e56b-42af-a6ac-92e46fe14157"',
                  'window.__BIB="/bible/"')
    # 左上「‹ 目录」原来指向 claude.ai 上的目录页 → 本卷章节页
    s = re.sub(r'(<a\b[^>]*?)href="https://claude\.ai/code/artifact/73b83db2-[0-9a-f-]+"([^>]*)>‹ 目录</a>',
               lambda m: f'{m.group(1)}href="/study/{slug(b["id"])}/"{m.group(2)}>‹ {esc(b["name"])}</a>', s)
    # SEO（2026-10-13）：标题带本课小标题（搜「约翰福音5章查经」时一眼看出讲什么）；
    # 现场版 / 并排版和讲义内容几乎一样，canonical 指回讲义，免得三页互相抢排名
    sub = re.sub(r"^一课走完[：:]", "", meta.get("subtitle") or "").strip()
    unit = "篇" if b["id"] == "PSA" else "章"   # 大家搜「诗篇 23 篇」
    title = (f"{b['name']} {c} {unit}查经" + (f"：{sub}" if sub and v == "main" else "")
             + ("" if v == "main" else f" · {VERSIONS[v][1]}") + " · 小组查经讲义 · 查到")
    s = re.sub(r"<title>[^<]*</title>", f"<title>{esc(title)}</title>", s, count=1)
    tags = head_tags(
        title,
        desc_of(b, c, meta),
        study_url(b["id"], c, v),
        extra=(
            f'<link rel="alternate" type="application/json" href="{SITE}/data/lessons/{b["id"]}/{c}.json">'
            f'<link rel="alternate" type="text/markdown" href="{SITE}/study/{slug(b["id"])}/{c}.md">'
            f'<link rel="alternate" type="application/json+oembed" href="{SITE}/oembed?url={urllib.parse.quote(SITE + study_url(b["id"], c), safe="")}&format=json" title="{esc(title)}">'
            '<script>if(/[?&]embed=(1|true)(?:&|$)/i.test(location.search))document.documentElement.setAttribute("data-embed","1");</script>'
            '<style>html[data-embed="1"] .cd-bar,html[data-embed="1"] .top .home{display:none!important}</style>'
        ),
        canonical=study_url(b["id"], c),
    )
    if v == "main":
        tags += jsonld([
            {"@type": "BreadcrumbList", "itemListElement": [
                {"@type": "ListItem", "position": 1, "name": "查经目录", "item": f"{SITE}/study/"},
                {"@type": "ListItem", "position": 2, "name": b["name"], "item": f"{SITE}/study/{slug(b['id'])}/"},
                {"@type": "ListItem", "position": 3, "name": f"第 {c} {unit}", "item": f"{SITE}{study_url(b['id'], c)}"}]},
            {"@type": "LearningResource", "name": f"{b['name']} {c} {unit}小组查经" + (f"：{sub}" if sub else ""),
             "description": desc_of(b, c, meta), "url": f"{SITE}{study_url(b['id'], c)}", "inLanguage": "zh-Hans",
             "learningResourceType": "查经讲义", "educationalUse": "小组查经",
             "about": {"@type": "Thing", "name": f"{b['name']} {c} 章"},
             "isAccessibleForFree": True, "publisher": PUBLISHER}])
    s = s.replace("</title>", "</title>" + tags, 1)
    info = {"book": b["id"], "name": b["name"], "c": c, "v": v,
            "title": f"{b['name']} {c} 章查经", "base": study_url(b["id"], c)}
    s = s.replace("</body>", site_script(info) + "</body>", 1) if "</body>" in s else s + site_script(info)
    # build.py 出的是 artifact 片段（从 <title> 开始，没有文档骨架）：补 doctype / 字符集 / viewport，
    # 否则手机按 980 宽渲染、页面被缩成一小块
    if not s.lstrip().lower().startswith("<!doctype"):
        s = ('<!doctype html>\n<html lang="zh-Hans">\n<meta charset="utf-8">\n'
             '<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">\n' + s)
    return s


def patch_split(s, all_ids):
    # 整卷经文不再内嵌：books 换成全部 66 卷（只有目录），经文按章去 /bible/ 取
    m = re.search(r"window\.__B=(\{.*?\});\s*window\.__L=(\{.*?\});</script>", s, re.S)
    if not m:
        raise ValueError("并排版找不到 __B / __L")
    L = json.loads(m.group(2))
    for k, x in L.items():
        bid, c = k.split(".")[:2]
        x["u"] = study_url(bid, int(c), "split") if f"{bid}.{int(c)}" in all_ids else ""
    books = [{k: b[k] for k in ("id", "name", "chapters")} for b in BOOKS]
    s = (s[:m.start()] + "window.__B=" + json.dumps({"books": books}, ensure_ascii=False, separators=(",", ":"))
         + ";window.__L=" + json.dumps(L, ensure_ascii=False, separators=(",", ":")) + ";</script>" + s[m.end():])
    old = "var vs=B.t[id][c-1]; if(!vs){return}"
    if old not in s:
        raise ValueError("并排版 draw() 变了，按新代码改 patch_split")
    s = s.replace(old, (
        "var T=B.t||(B.t={}),key=id+'.'+c,vs=T[key];"
        "if(!vs){out.innerHTML='<p class=\"cs\">正在取 '+b.name+' 第 '+c+' 章…</p>';"
        "fetch('/bible/'+id+'/'+c+'.json').then(function(r){return r.json()})"
        ".then(function(v){T[key]=v;draw(id,c,hi,except)});return}"))
    s = re.sub(r'<a class="full" href="[^"]*"[^>]*>[^<]*</a>',
               '<a class="full" href="/bible/">看和合本全本 ›</a>', s)
    s = s.replace('href="\'+L.u+\'" target="_blank" rel="noopener"', 'href="\'+L.u+\'"')
    return s


def build_lessons(all_lessons, amap):
    ids = {f"{b['id']}.{c}" for b, c, _, _ in all_lessons}
    total = 0
    for b, c, stem, meta in all_lessons:
        for v, (suffix, _) in VERSIONS.items():
            src = WEB / f"{stem}{suffix}.html"
            if not src.exists():
                continue
            s = src.read_text(encoding="utf-8")
            if v == "split":
                s = patch_split(s, ids)
            s = patch_common(s, b, c, v, meta, all_lessons)
            s = ARTIFACT.sub(lambda m: amap.get(m.group(0), m.group(0)), s)
            left = ARTIFACT.findall(s)
            if left:
                raise ValueError(f"{src.name} 还剩 claude.ai 链接：{left[:3]}")
            dest = OUT / "study" / slug(b["id"]) / (f"{c}.html" if v == "main" else f"{c}/{v}.html")
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_text(s, encoding="utf-8")
            total += len(s.encode())
    return total
