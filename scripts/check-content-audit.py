#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""check-content-audit.py —— 查到（01查到）内容事实、经文引用、繁简转换与神学红线静态门禁。

一处违规即打印精确文件位置并 exit 1，接入 `npm run check`。
"""
from __future__ import annotations

import glob
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import scripture as SC

EMOJI_RE = re.compile(r"[\U0001F300-\U0001FAFF\u26A0\u2705\u274C]")
VALID_LEVELS = {"观察", "解释", "神学", "神学综合", "应用"}
VALID_CERTAINTY = {"直读", "推论", "并陈"}

FORBIDDEN_LESSON_PATTERNS = [
    (re.compile(r"C\s*级[，、\s]*并列不定案"), "禁止混用“C 级并列不定案”，请用“多解并陈”并将 A/B/C 级保留给 docs/05 教义分级"),
    (re.compile(r"普世得救[^\n。]{0,20}不定案|普救论与传统看法分歧|(?<!绝非[“「])所有人终必得救|(?<!绝非[“「])人人终必得救"), "禁止将普救论列为不定案或并陈分歧选项（违背终局审判基要真理）"),
    (re.compile(r"圣传与圣经并存"), "禁止将天主教圣传与唯独圣经列为同等并陈选项"),
    (re.compile(r"父权|时代局限|文化局限|时代偏见"), "禁止将圣经正典律例归结为父权文化或时代偏见局限（违背圣经默示权威）"),
    (re.compile(r"第二以赛亚|第三以赛亚|托名于以赛亚|以利亚[^\n。]{0,12}托名|抄本插入的旁注|以赛亚（或其后继者）|门徒传统[^\n。]{0,12}编写|归在以赛亚名下|出自被掳[^\n。]{0,8}先知门徒|标题可能为后期添加|不同时期被改编|是后人添上去的|纯虚构寓言说"), "禁止将否定先知默示与圣经历史性的伪托、后人增补或非历史假说列为并陈选项"),
    (re.compile(r"并非单纯的地理记录|蛇并非直接等同于撒但"), "禁止软化创世记 2-3 章真实历史性与古蛇撒但身份"),
    (re.compile(r"战争修辞|战争夸张|夸张用语|夸张的战争|并非字面全灭|未必是字面的全数"), "禁止以近东战争夸张修辞消解旧约历史审判经文的严肃性"),
    (re.compile(r"(?:娈童|亲男色)[^\n。]{0,40}学界有讨论"), "禁止以学界词义讨论松动圣经跨约性伦理界线"),
    (re.compile(r"平等派|平等观|地方性、暂时性|身体主权|角色分工是\s*B\s*级|保罗的禁令与当时教会中可能出现的混乱有关|妇女可能受到异教影响"), "禁止以文化相对化、二阶猜想或世俗身体主权术语消解圣经创世男女互补次序与婚姻盟约"),
    (re.compile(r"11:19\s*的[“「]我[”」]是复数对象"), "禁止捏造原文语法特征"),
    (re.compile(r"凡物本不洁净"), "罗 14:14 原文为「凡物本来没有不洁净的」，严禁漏掉否定词"),
    (re.compile(r"(?<!耶利米)哀歌\s*\d"), "请写全称「耶利米哀歌」，避免单字简称与雅歌碰撞"),
]

FORBIDDEN_REV12_RE = re.compile(r"①\s*马利亚|是马利亚、")
FORBIDDEN_LEADERNOTE_RE = re.compile(
    r"C\s*级|夫妻顺服[^\n。]{0,14}不定案|女人讲道[^\n。]{0,14}不定案|妻子顺服[^\n。]{0,18}不定案|妇女角色[^\n。]{0,14}不定案|才德妇人[^\n。]{0,18}不定案"
)

BAD_HEADING_WORDS = ("诸神", "愿景", "教法", "七位数", "给她讲故事")
BAD_HANT_REGEXES = [
    (re.compile(r"僕倒|前僕後繼"), "「仆倒」误转为奴僕的「僕」"),
    (re.compile(r"隻是|(?<![一二兩三四五六七八九十幾每單數])隻有|隻顧|隻能|隻要|隻因|隻見|隻管|隻怕|隻得|隻好"), "副词「只」误转为量词「隻」"),
    (re.compile(r"(?<![開源重從起迎帶出領抬低回轉])頭發(?![生出現動起言明])|白發"), "毛髮的「髮」漏转"),
    (re.compile(r"製度|控製|限製|克製|轄製|壓製|禁製|體製|專製|法製|節製"), "「制」误转为製造的「製」"),
    (re.compile(r"王後|皇後|(?<!提摩)太後(?!書)"), "王后/太后误转为前後的「後」"),
    (re.compile(r"哥林多后書|帖撒羅尼迦后書|提摩太后書|彼得后書"), "书卷名「後書」漏转为「后書」"),
    (re.compile(r"才乾|乾犯|相乾|何乾|無乾"), "才幹/干犯误转为乾燥的「乾」"),
    (re.compile(r"山穀|幽穀|欣嫩子穀|約沙法穀|流淚穀|亞割穀|以實各穀|基順穀"), "山谷/幽谷误转为稻穀的「穀」"),
    (re.compile(r"鬆樹|鬆木|香柏鬆"), "松树误转为輕鬆的「鬆」"),
    (re.compile(r"關繫|代錶|錶達|錶現|錶面"), "关系/代表误转"),
]


def walk_strings(obj, path=""):
    if isinstance(obj, str):
        yield path, obj
    elif isinstance(obj, list):
        for i, v in enumerate(obj):
            yield from walk_strings(v, f"{path}[{i}]")
    elif isinstance(obj, dict):
        for k, v in obj.items():
            yield from walk_strings(v, f"{path}.{k}" if path else k)


def main() -> int:
    errors: list[str] = []
    cuv = {u: SC.chapters(u) for u in SC.BOOKS}

    # 1. 全量 1,189 章课件结构、经文引用与红线扫描
    full_pat = "|".join(sorted((re.escape(k) for k in SC.FULL), key=len, reverse=True))
    full_ref_re = re.compile(
        rf"(?P<bk>{full_pat})\s*(?P<c1>\d{{1,3}})\s*[:：]\s*(?P<v1>\d{{1,3}})"
        rf"(?:\s*[-–—~至]\s*(?:(?P<c2>\d{{1,3}})\s*[:：]\s*)?(?P<v2>\d{{1,3}}))?"
    )

    lesson_count = 0
    for sd in sorted(glob.glob(os.path.join(ROOT, "series", "*"))):
        sp = os.path.join(sd, "json", "series.json")
        if not os.path.exists(sp):
            continue
        sdata = json.load(open(sp, encoding="utf-8"))
        for lf in sdata.get("lessons", []):
            lp = os.path.join(sd, "json", lf)
            tag = f"{os.path.basename(sd)}/{lf}"
            if not os.path.exists(lp):
                errors.append(f"[缺课件] {tag}")
                continue
            lesson_count += 1
            L = json.load(open(lp, encoding="utf-8"))
            u = SC.FULL.get(L.get("passage", {}).get("book", ""))
            if not u:
                errors.append(f"[未知书卷] {tag}")
                continue
            sc = L["passage"]["start"]["chapter"]
            ec = L["passage"]["end"]["chapter"]
            sv = L["passage"]["start"]["verse"]
            ev = L["passage"]["end"]["verse"]
            if not (1 <= sc <= len(cuv[u]) and 1 <= sv <= len(cuv[u][sc - 1])):
                errors.append(f"[起节越界] {tag}: {u} {sc}:{sv}")
            if not (1 <= ec <= len(cuv[u]) and 1 <= ev <= len(cuv[u][ec - 1])):
                errors.append(f"[终节越界] {tag}: {u} {ec}:{ev}")

            for step in L.get("flow", []):
                ln = step.get("leaderNote", "")
                if ln and FORBIDDEN_LEADERNOTE_RE.search(ln):
                    errors.append(f"[leaderNote红线] {tag}: 命中旧 C 级或互补论不定案残留 -> {ln[:60]}")
                for q in step.get("questions", []):
                    if "grade" in q:
                        errors.append(f"[遗留 grade 字段] {tag}: 请改用 certainty（直读/推论/并陈）")
                    if "certainty" in q and q["certainty"] not in VALID_CERTAINTY:
                        errors.append(f"[非法 certainty] {tag}: {q['certainty']}")
                    if q.get("level") not in VALID_LEVELS:
                        errors.append(f"[非法 level] {tag}: {q.get('level')}")
                    if "core" in q and not isinstance(q["core"], bool):
                        errors.append(f"[core 非布尔值] {tag}: {q['core']!r}")

            if os.path.basename(sd) == "启示录12":
                rev_txt = json.dumps(L, ensure_ascii=False)
                if FORBIDDEN_REV12_RE.search(rev_txt):
                    errors.append(f"[内容红线] {tag}: 禁止将启示录 12 章妇人解作马利亚")

            if os.path.basename(sd).startswith("以赛亚书") and sc >= 40:
                isa_txt = json.dumps(L, ensure_ascii=False)
                if re.search(r"写于[^\n。]{0,16}被掳[^\n。]{0,10}(?:之后|后期|归回)|以赛亚书第三部分|许多学者把\s*56-66\s*章放在被掳归回之后", isa_txt):
                    errors.append(f"[内容红线] {tag}: 禁止将《以赛亚书》40-66 章归因于被掳后或归回后成书")

            for fpath, sval in list(walk_strings(L)) + list(walk_strings(sdata, "series")):
                for pat, msg in FORBIDDEN_LESSON_PATTERNS:
                    if pat.search(sval):
                        errors.append(f"[内容红线] {tag} ({fpath}): {msg}")
                for m in full_ref_re.finditer(sval):
                    bu = SC.FULL[m.group("bk")]
                    c1, v1 = int(m.group("c1")), int(m.group("v1"))
                    c2 = int(m.group("c2")) if m.group("c2") else c1
                    v2 = int(m.group("v2")) if m.group("v2") else v1
                    for cc, vv in ((c1, v1), (c2, v2)):
                        if cc < 1 or cc > len(cuv[bu]) or vv < 1 or vv > len(cuv[bu][cc - 1]):
                            errors.append(f"[全称出处越界] {tag} ({fpath}): {m.group(0)}")
                            break

    if lesson_count != 1189:
        errors.append(f"[总课数异常] 期望 1189 课，实际扫描到 {lesson_count} 课")

    # 2. 经文链接器回归自测（防单字书名与动词/人名粘连）
    test_link = SC.linkify("能指出 27:3，参哀歌 3:22，保罗 26:29", default_book="EZK")
    if 'data-r="EXO.27.3"' in test_link or 'data-r="SNG.' in test_link or 'data-r="ROM.26.29"' in test_link:
        errors.append(f"[链接器粘连回归] scripture.py 单字简称误链：{test_link}")

    # 3. headings.json 机翻、英文残留与神学用语门禁
    h_path = os.path.join(ROOT, "ios/ChaDao/Resources/headings.json")
    headings = json.load(open(h_path, encoding="utf-8"))
    for bk, chs in headings.items():
        for ch, items in chs.items():
            for it in items:
                zh = it.get("zh", "")
                if re.search(r"[A-Za-z]{2,}", zh):
                    errors.append(f"[小标题未译英文] {bk} {ch}:{it.get('v')} -> {zh}")
                for bw in BAD_HEADING_WORDS:
                    if bw in zh:
                        errors.append(f"[小标题机翻禁用词] {bk} {ch}:{it.get('v')} -> {zh}（含 {bw}）")

    # 4. 繁体产物多音字与数量对齐门禁
    for sub_s, sub_t in (("lessons", "lessons-hant"), ("method", "method-hant")):
        s_files = sorted(glob.glob(os.path.join(ROOT, "ios/ChaDao/Resources", sub_s, "*.json")))
        t_files = sorted(glob.glob(os.path.join(ROOT, "ios/ChaDao/Resources", sub_t, "*.json")))
        if len(s_files) != len(t_files):
            errors.append(f"[简繁文件数不一致] {sub_s}={len(s_files)} vs {sub_t}={len(t_files)}")
        for tf in t_files:
            txt = open(tf, encoding="utf-8").read()
            for rx, desc in BAD_HANT_REGEXES:
                m = rx.search(txt)
                if m:
                    errors.append(f"[繁体错别字] {sub_t}/{os.path.basename(tf)}: 命中「{m.group(0)}」（{desc}）")

    # 5. 方法论、内核与 Worker 零 Emoji 及 MCP 红线门禁
    scan_paths = (
        glob.glob(os.path.join(ROOT, "docs/0*.md"))
        + glob.glob(os.path.join(ROOT, "kernel/src/**/*.ts"), recursive=True)
        + glob.glob(os.path.join(ROOT, "worker/src/**/*.ts"), recursive=True)
    )
    for sp in scan_paths:
        txt = open(sp, encoding="utf-8").read()
        if sp.endswith(".ts"):
            txt = re.sub(r"//[^\n]*", "", txt)
            txt = re.sub(r"/\*[\s\S]*?\*/", "", txt)
        m = EMOJI_RE.search(txt)
        if m:
            errors.append(f"[禁用 Emoji] {os.path.relpath(sp, ROOT)}: 命中 {m.group(0)!r}")

    webmcp_txt = open(os.path.join(ROOT, "kernel/src/agent/webmcp.ts"), encoding="utf-8").read()
    if "approveProposalById" in webmcp_txt:
        errors.append("[MCP红线] kernel/src/agent/webmcp.ts 严禁暴露 approveProposalById 绕过人工确认")

    mcp_data_txt = open(os.path.join(ROOT, "worker/src/mcp-data.ts"), encoding="utf-8").read()
    if "陪我整理一句祷告" in mcp_data_txt or "担任我的归纳法查经带领者" in mcp_data_txt or "苏格拉底式查经同伴/带领者" in mcp_data_txt:
        errors.append("[MCP红线] worker/src/mcp-data.ts 严禁提示 AI 充当查经带领者或代拟祷告词")

    draft_txt = open(os.path.join(ROOT, "scripts/draft_lesson.py"), encoding="utf-8").read()
    if "2026-09-25 去流程化" in draft_txt or '"kind": "神学综合", "cuttable": True' in draft_txt:
        errors.append("[起草脚本红线] scripts/draft_lesson.py 严禁向正文注入研发日期或把神学综合设为可删")

    speakers_cfg = json.load(open(os.path.join(ROOT, "scripts/tingdao-speakers.json"), encoding="utf-8"))
    enabled_speakers = {k for k, v in speakers_cfg.get("speakers", {}).items() if v.get("enabled") is True}
    td_idx = json.load(open(os.path.join(ROOT, "data/tingdao-index.json"), encoding="utf-8"))
    for bk, binfo in td_idx.get("books", {}).items():
        for ch, cinfo in binfo.get("chapters", {}).items():
            for it in cinfo.get("ls", []):
                if it.get("s") not in enabled_speakers:
                    errors.append(f"[讲员白名单] tingdao-index.json {bk}.{ch} 含未授权讲员：{it.get('s')}")
            for qn, qc in cinfo.get("qClips", {}).items():
                if qc.get("s") not in enabled_speakers:
                    errors.append(f"[讲员白名单] qClips {bk}.{ch}#{qn} 含未授权讲员：{qc.get('s')}")
                if not str(qc.get("u", "")).startswith("https://") or int(qc.get("sec", 0)) < 0:
                    errors.append(f"[qClips数据异常] {bk}.{ch}#{qn} 非法 URL 或负秒数")
        for it in binfo.get("bookLessons", []):
            if it.get("s") not in enabled_speakers:
                errors.append(f"[讲员白名单] tingdao-index.json {bk}.bookLessons 含未授权讲员：{it.get('s')}")

    if errors:
        print(f"[check-content-audit] FAIL: 发现 {len(errors)} 处问题：", file=sys.stderr)
        for e in errors[:40]:
            print(f"  - {e}", file=sys.stderr)
        return 1

    print(f"[check-content-audit] PASS: {lesson_count} 课神学/引文/繁简/小标题/MCP红线全部通过")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
