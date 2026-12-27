#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""从 03听到/讲道语料库/corpus.sqlite（6,818 篇经检验讲道冷库）按经节召回一手解经，生成查到定锚核对报告。

用法：
  python3 scripts/anchor_from_corpus.py JHN --chapter 1
  python3 scripts/anchor_from_corpus.py JHN ROM EPH --out docs/anchors/core-books-anchor-audit.md
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sqlite3
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import scripture as SC  # noqa: E402

CORPUS_ROOT = os.path.abspath(os.path.join(ROOT, "..", "..", "03听到", "讲道语料库"))
CORPUS_DB = os.path.join(CORPUS_ROOT, "corpus.sqlite")
CORPUS_CFG = os.path.join(CORPUS_ROOT, "corpus-config.json")
CN_BOOK_BY_ID = {k: v["name"] for k, v in SC.BOOKS.items()}


def load_enabled_corpus_speakers() -> set[str]:
    if not os.path.exists(CORPUS_CFG):
        return {"macarthur", "piper", "gaolu"}
    cfg = json.load(open(CORPUS_CFG, encoding="utf-8"))
    return {k for k, v in cfg.get("speakers", {}).items() if v.get("enabled", True)}


def parse_verse_span(basis: str, book_cn: str, chapter: int) -> tuple[int, int]:
    vs: list[int] = []
    for seg in re.split(r"[;；]", basis or ""):
        s = seg.strip()
        if not s:
            continue
        if any(info["name"] != book_cn and info["name"] in s for info in SC.BOOKS.values()):
            continue
        for m in re.finditer(r"(\d{1,3})\s*[:：]\s*(\d{1,3})(?:\s*[-–—~至]\s*(?:(\d{1,3})\s*[:：]\s*)?(\d{1,3}))?", s):
            c1, v1 = int(m.group(1)), int(m.group(2))
            c2 = int(m.group(3)) if m.group(3) else c1
            v2 = int(m.group(4)) if m.group(4) else v1
            if c1 == chapter:
                vs.append(v1)
                if c2 == chapter:
                    vs.append(v2)
    return (min(vs), max(vs)) if vs else (1, 200)


def query_sermons(cur: sqlite3.Cursor, enabled: set[str], book_id: str, ch: int, v1: int, v2: int, limit: int = 4):
    ph = ",".join("?" for _ in enabled)
    sql = f"""
        SELECT DISTINCT s.id, s.speaker_zh, s.tier, s.title_zh, s.title_en, s.scripture_raw,
               s.has_audio, s.tingdao_short,
               substr(COALESCE(NULLIF(s.text_zh,''), s.text_en, ''), 1, 220) AS snippet,
               (CASE WHEN sv.start_ch = sv.end_ch THEN (sv.end_v - sv.start_v + 1) ELSE 60 END) AS span_len
        FROM sermon_verses sv
        JOIN sermons s ON s.id = sv.sermon_id
        WHERE sv.book_code = ?
          AND s.speaker IN ({ph})
          AND (sv.start_ch < ? OR (sv.start_ch = ? AND sv.start_v <= ?))
          AND (sv.end_ch > ? OR (sv.end_ch = ? AND sv.end_v >= ?))
        ORDER BY s.tier ASC, span_len ASC, s.has_audio DESC
        LIMIT ?
    """
    params = [book_id, *sorted(enabled), ch, ch, v2, ch, ch, v1, limit]
    return cur.execute(sql, params).fetchall()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("books", nargs="+", help="书卷代号，如 JHN ROM EPH")
    ap.add_argument("--chapter", type=int, default=0, help="只看单章")
    ap.add_argument("--out", default="", help="输出 Markdown 报告路径")
    args = ap.parse_args()

    if not os.path.exists(CORPUS_DB):
        print(f"ERROR: 找不到冷库 {CORPUS_DB}", file=sys.stderr)
        return 1

    enabled = load_enabled_corpus_speakers()
    con = sqlite3.connect(CORPUS_DB)
    con.row_factory = sqlite3.Row
    cur = con.cursor()

    lines = [
        "# 查到 × 听到冷库定锚校对报告",
        "",
        f"> 冷库来源：`03听到/讲道语料库/corpus.sqlite` · 授权讲员池：{', '.join(sorted(enabled))}",
        "",
    ]

    total_qs = 0
    anchored_qs = 0

    for raw_b in args.books:
        bid = raw_b.upper()
        meta = SC.BOOKS.get(bid)
        if not meta:
            continue
        cn_book = meta["name"]
        ch_total = len(SC.chapters(bid))
        chs = [args.chapter] if args.chapter > 0 else list(range(1, ch_total + 1))

        book_qs = 0
        book_hit = 0
        ch_blocks = []

        for ch in chs:
            lp = os.path.join(ROOT, "series", f"{cn_book}{ch:02d}", "json", f"01-{bid.lower()}-{ch:02d}.json")
            if not os.path.exists(lp):
                continue
            L = json.load(open(lp, encoding="utf-8"))
            flow = [s for s in L.get("flow", []) if (s.get("stage") or s.get("kind")) != "承诺"]
            q_num = 0
            q_lines = []
            for sec in flow:
                kind = sec.get("stage") or sec.get("kind") or ""
                for q in sec.get("questions", []):
                    q_num += 1
                    lv = q.get("level") or kind
                    if lv not in ("解释", "神学", "神学综合"):
                        continue
                    total_qs += 1
                    book_qs += 1
                    v1, v2 = parse_verse_span(q.get("textualBasis", ""), cn_book, ch)
                    hits = query_sermons(cur, enabled, bid, ch, v1, v2, limit=3)
                    if hits:
                        anchored_qs += 1
                        book_hit += 1
                        refs_str = "；".join(
                            f"{h['speaker_zh']}《{h['title_zh'] or h['title_en']}》({h['scripture_raw']})"
                            for h in hits
                        )
                        q_lines.append(f"- **Q{q_num} [{lv}]** `{q.get('textualBasis','')}` → 召回 {len(hits)} 篇：{refs_str}")
                    else:
                        q_lines.append(f"- **Q{q_num} [{lv}]** `{q.get('textualBasis','')}` → 暂无窄范围经节命中（需按整卷上下文复核）")
            if q_lines:
                ch_blocks.append(f"### {cn_book} 第 {ch} 章\n\n" + "\n".join(q_lines) + "\n")

        lines.append(f"## {cn_book}（{bid}）：定锚召回 {book_hit}/{book_qs} 题")
        lines.append("")
        lines.extend(ch_blocks)

    con.close()
    lines.insert(3, f"> 汇总：共核对 {total_qs} 道解释/神学综合题，冷库一手经节召回命中 **{anchored_qs} 道（{round(100*anchored_qs/max(1,total_qs),1)}%）**。")
    lines.insert(4, "")

    report = "\n".join(lines)
    if args.out:
        out_abs = args.out if os.path.isabs(args.out) else os.path.join(ROOT, args.out)
        os.makedirs(os.path.dirname(out_abs), exist_ok=True)
        with open(out_abs, "w", encoding="utf-8") as f:
            f.write(report)
        print(f"[anchor] 已生成定锚报告 -> {os.path.relpath(out_abs, ROOT)} ({anchored_qs}/{total_qs} 题命中)")
    else:
        print(report)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
