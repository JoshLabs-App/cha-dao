"""静态 Markdown 直出（/study/<book>/<ch>.md 与 /cuv/<book>/<ch>.md），供 AI 与外部工具免解析直读引用。"""
import json
import re

from site_builder.common import APP_RES, BOOKS, BY_NAME, CUV, OUT, SITE, slug, study_url, w

MERGED_RE = re.compile(r"^[\s]*(?:[并並併][于於]上[节節][。.]?|[（(][见見]上[节節][）)][。.]?)[\s]*$")


def _verse_groups(verses):
    groups = []
    for v, raw in enumerate(verses, 1):
        txt = (raw or "").strip()
        if MERGED_RE.match(txt) and groups:
            groups[-1]["end"] = v
        else:
            groups.append({"start": v, "end": v, "text": txt})
    return groups


def _lesson_map():
    by_key = {}
    for f in sorted((APP_RES / "lessons").glob("*.json")):
        data = json.loads(f.read_text(encoding="utf-8"))
        p = data.get("passage") or {}
        b = BY_NAME.get(p.get("book") or "")
        if not b:
            continue
        ch = int((p.get("start") or {}).get("chapter") or 0)
        if ch >= 1:
            by_key[(b["id"], ch)] = data
    return by_key


def _cuv_chapters(bid):
    return json.loads((CUV / f"{bid}.json").read_text(encoding="utf-8"))["chapters"]


def build_study_markdown(all_lessons):
    """生成 /study/<book>/<ch>.md（全部 1,189 课查经讲义纯 Markdown 直出）。"""
    lessons_by_key = _lesson_map()
    cuv_cache = {}
    count = 0

    for b, c, _, meta in all_lessons:
        bid = b["id"]
        bslug = slug(bid)
        unit = "篇" if bid == "PSA" else "章"
        lesson = lessons_by_key.get((bid, c)) or {}
        title = (lesson.get("title") or meta.get("subtitle") or "").strip()
        genre = (lesson.get("genre") or "").strip()
        big_idea = (lesson.get("bigIdea") or meta.get("bigIdea") or "").strip()

        if bid not in cuv_cache:
            cuv_cache[bid] = _cuv_chapters(bid)
        verses = cuv_cache[bid][c - 1]
        groups = _verse_groups(verses)

        lines = [
            f"# {b['name']} 第 {c} {unit}查经" + (f"：{title}" if title else ""),
            "",
            f"- 永久链接：{SITE}{study_url(bid, c)}",
            f"- 经文范围：{b['name']} 第 {c} {unit}（和合本简体，公有领域）",
        ]
        if genre:
            lines.append(f"- 文体：{genre}")
        lines.extend([
            f"- 网页版 App：{SITE}/app/#/{bid}/{c}?tab=study",
            f"- 结构化 JSON：{SITE}/data/lessons/{bid}/{c}.json",
            f"- 纯净嵌入：{SITE}{study_url(bid, c)}?embed=1",
            "- 无剧透小组预习单：调用 Remote MCP `get_lesson(mode=\"member\")` 或 `build_group_handout`",
            "",
        ])

        if big_idea:
            lines.extend(["## 核心大意", "", big_idea, ""])

        structure = lesson.get("structure") or []
        if structure:
            lines.extend(["## 经文结构", ""])
            for item in structure:
                label = (item.get("label") or "").strip()
                vs_ref = (item.get("verses") or "").strip()
                summary = (item.get("summary") or "").strip()
                head = f"**{label}**" if label else ""
                if vs_ref:
                    head = f"{head}（{vs_ref}）" if head else vs_ref
                lines.append(f"- {head}：{summary}" if head and summary else f"- {head or summary}")
            lines.append("")

        lines.extend(["## 经文（和合本简体）", ""])
        for g in groups:
            lab = f"{g['start']}-{g['end']}" if g["end"] > g["start"] else str(g["start"])
            lines.append(f"{lab}. {g['text']}")
        lines.append("")

        flow = lesson.get("flow") or []
        if flow:
            lines.extend(["## 归纳法查经引导", ""])
            for step in flow:
                kind = (step.get("kind") or step.get("stage") or "").strip()
                if not kind:
                    continue
                lines.extend([f"### {kind}", ""])
                rm = (step.get("readingMode") or "").strip()
                if rm:
                    lines.extend([f"- 朗读方式：{rm}", ""])
                for qi, q in enumerate(step.get("questions") or [], 1):
                    q_text = (q.get("text") or "").strip()
                    if not q_text:
                        continue
                    basis = (q.get("textualBasis") or "").strip()
                    ans = (q.get("expectedAnswer") or "").strip()
                    lines.append(f"{qi}. {q_text}" + (f"（经文依据：{basis}）" if basis else ""))
                    if ans:
                        lines.append(f"   - 参考思路：{ans}")
                lines.append("")

        lines.extend(["---", "", "资料只做参考，请拿圣经来核对（使徒行传 17:11）。", ""])
        w(OUT / "study" / bslug / f"{c}.md", "\n".join(lines))
        count += 1

    return count


def build_cuv_markdown(all_lessons):
    """生成 /cuv/<book>/<ch>.md（圣经 66 卷 1,189 章和合本纯 Markdown 直出）。"""
    heads = json.loads((APP_RES / "headings.json").read_text(encoding="utf-8"))
    lesson_keys = {(b["id"], c) for b, c, _, _ in all_lessons}
    count = 0

    for b in BOOKS:
        bid = b["id"]
        bslug = slug(bid)
        unit = "篇" if bid == "PSA" else "章"
        chs = _cuv_chapters(bid)
        hs = heads.get(bid, {})

        for c, vs in enumerate(chs, 1):
            hmap = {
                h["v"]: re.sub(r"^诗篇\s*\d+\s*[–—-]\s*", "", h["zh"])
                for h in hs.get(str(c), [])
                if h.get("zh")
            }
            groups = _verse_groups(vs)
            lines = [
                f"# {b['name']} 第 {c} {unit}（和合本简体）",
                "",
                f"- 永久链接：{SITE}/cuv/{bslug}/{c}",
                f"- 结构化 JSON：{SITE}/bible/{bid}/{c}.json",
                f"- 纯净嵌入：{SITE}/cuv/{bslug}/{c}?embed=1",
            ]
            if (bid, c) in lesson_keys:
                lines.append(f"- 对应查经讲义：{SITE}{study_url(bid, c)} （Markdown：{SITE}{study_url(bid, c)}.md）")
            lines.append("")

            for g in groups:
                v = g["start"]
                if v in hmap:
                    lines.extend([f"## {hmap[v]}", ""])
                lab = f"{v}-{g['end']}" if g["end"] > v else str(v)
                lines.append(f"{lab}. {g['text']}")

            lines.extend(["", "---", "", "经文：和合本（简体，公有领域） · 查到（cd.askbible.me）", ""])
            w(OUT / "cuv" / bslug / f"{c}.md", "\n".join(lines))
            count += 1

    return count
