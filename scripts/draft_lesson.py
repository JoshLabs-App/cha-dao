#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""draft_lesson.py —— 自动从候选材料出完整的备课 series JSON。

    python3 scripts/draft_lesson.py JHN 1
    python3 scripts/draft_lesson.py GEN 1 --model qwen3.8:27b
    python3 scripts/draft_lesson.py JHN 1 --force   # 覆盖已存在的文件

两次模型调用：
  1. P_STRUCTURE  → title / bigIdea / objectives / structure
  2. P_QUESTIONS  → 观察题筛选 / 解释题补写 / 神学综合 / 应用
输出到 series/<书名><章>/json/
"""
import sys, os, re, json, time, argparse, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import scripture as SC

ROOT = os.path.dirname(HERE)
OLLAMA = os.environ.get("OLLAMA_URL", "http://localhost:11434/api/generate")


# ── 书卷体裁默认值 ────────────────────────────────────────────────────────────
GENRE_MAP = {
    "GEN": "叙事", "EXO": "叙事-律法", "LEV": "律法", "NUM": "叙事-律法",
    "DEU": "讲道-律法", "JOS": "叙事", "JDG": "叙事", "RUT": "叙事",
    "1SA": "叙事", "2SA": "叙事", "1KI": "叙事", "2KI": "叙事",
    "JHN": "叙事", "MAT": "叙事", "MRK": "叙事", "LUK": "叙事",
    "ACT": "叙事", "ROM": "书信", "1CO": "书信", "2CO": "书信",
    "GAL": "书信", "EPH": "书信", "PHP": "书信", "COL": "书信",
    "PSA": "诗歌", "PRO": "智慧", "JOB": "智慧",
}


def book_cn(bid):
    books = SC.BOOKS
    if bid in books:
        return books[bid]["name"]
    return bid


def ask(model, prompt, ctx=16384, temp=0.3, timeout=1800):
    body = json.dumps({
        "model": model, "prompt": prompt, "stream": False,
        "think": False, "format": "json",
        "options": {"temperature": temp, "num_ctx": ctx},
    }).encode()
    req = urllib.request.Request(OLLAMA, data=body,
                                 headers={"Content-Type": "application/json"})
    raw = urllib.request.urlopen(req, timeout=timeout).read()
    return json.loads(json.loads(raw)["response"])


def chapter_text(bid, ch):
    chs = SC.chapters(bid)
    if ch < 1 or ch > len(chs):
        raise ValueError(f"{bid} 没有第 {ch} 章")
    verses = chs[ch - 1]
    return "\n".join(f"{ch}:{i+1} {v}" for i, v in enumerate(verses))


def format_obs_list(obs):
    parts = []
    for i, q in enumerate(obs):
        parts.append(
            f"[{i}] 题：{q['text']}\n"
            f"    答：{q.get('expectedAnswer', '')}"
            f"（依据：{q.get('textualBasis', '')}）"
        )
    return "\n".join(parts)


def format_interp_list(interps):
    parts = []
    for i, q in enumerate(interps):
        parts.append(
            f"[{i}] 题：{q['text']}\n"
            f"    依据：{q.get('textualBasis', '')}　提示：{q.get('hint', '')}"
        )
    return "\n".join(parts)


# ── 提示词 ────────────────────────────────────────────────────────────────────

P_STRUCTURE = """\
你是归纳法查经的备课助手。以下是和合本《{book}》第 {ch} 章全文，节号在前。

{text}

请为这章查经备课提供以下内容，只输出 JSON（不输出任何其他文字）：

{{"title":"这课的标题——一个短句，抓住这章最尖锐的张力或核心事件，不超过20字","bigIdea":"主旨句，说清这章的张力和核心命题，不是内容摘要，要有具体张力，50-100字","objectives":{{"head":"头脑目标：查完能说出的一件具体事","heart":"心志目标：查完应有的内心反应，写出一个具体的挑战或不安","hands":"行动目标：本周可做的一件具体事，指定时间方式"}},"structure":[{{"label":"段落名称2-4字","verses":"起节-终节","summary":"这段发生了什么，一句话","rationale":"这段在全章叙事或论证中的功能，不要重复summary"}}]}}

结构要求：
- 分 4-7 段，按叙事转折或论证层次划分，不要平均切
- Rationale 说明「这段为什么在这里」，是功能而非内容
- title 不要写成章名，要写成带张力的短句
- 严守正统释经护栏：肯定圣经无误与历史真实性，不引入高等批判猜想（如第二以赛亚、后期增补）或世俗心理学术语
"""

P_QUESTIONS = """\
你是归纳法查经的备课助手。以下是和合本《{book}》第 {ch} 章全文，节号在前。

{text}

【观察题候选】共 {n_obs} 条，序号从 0 起：
{obs_list}

【解释题候选】共 {n_interp} 条，序号从 0 起：
{interp_list}

请完成题目筛选和补写，只输出 JSON（不输出任何其他文字）：

{{"selectedObsIndices":[从候选中选5-8条最好的序号，按带查顺序排列],"selectedInterp":[{{"index":候选序号,"expectedAnswer":"从经文推导的预期答案，不是开放性观点","certainty":"直读或推论或并陈"}}],"synth":[{{"text":"神学综合题题目","expectedAnswer":"预期答案"}}],"app":[{{"text":"应用题题目","expectedAnswer":"示范性答案"}}],"leaderNoteObs":"观察段的带查备注一句话","leaderNoteInterp":"解释段的带查备注一句话"}}

选题规则：
- 观察题：优先「看见了有后续」的细节，删重复，保叙事转折点的题，选5-8条
- 解释题：选2-4条，选经文说得最清楚的，不选答案过于开放的
- 神学综合：1-2题，从本章内容得出跨越时代的命题，不直接问应用
- 应用题：1-2题，必须指定具体行动（时间/方式/对象），不能泛问「你如何活出」
- leaderNote：一句话说明这段的带查重点或注意事项

文本确定度标准（certainty，切勿写成 A/B/C 级以免与 docs/05 教义分级混淆）：
- 直读：答案在经文里直接读得到，不需推断
- 推论：需一步推断，但推断所需前提都在本章经文
- 并陈：需神学传统、历史背景或跨章节对照，多种正统读法并陈（基要真理、唯独圣经、创造互补次序与圣经一贯道德律不得降为并陈不定案；禁将启 12 解作马利亚）
"""


def build_flow(r2, obs_cands, interp_cands, cn_book, ch):
    """把模型输出组装成 flow 数组。"""
    flow = []

    # ── 固定开头 ──────────────────────────────────────────────────────────────
    flow.append({
        "kind": "开场",
        "cuttable": False,
        "leaderNote": "先一起祷告，开场由带领者用自己的话展开。整章一课，宁可少问一题，也不要囫囵带过。",
    })
    flow.append({
        "kind": "朗读",
        "readingMode": f"一人通读 {cn_book} {ch} 章",
        "cuttable": False,
        "leaderNote": "一人通读。人多可以分段接力，中间不要停下来讨论。",
    })
    flow.append({
        "kind": "初印象",
        "cuttable": False,
        "leaderNote": "「最扎你的是哪一句？」只收不论——让全章先在屋里落一遍。",
    })

    # ── 观察 ──────────────────────────────────────────────────────────────────
    indices = r2.get("selectedObsIndices", list(range(min(7, len(obs_cands)))))
    indices = [i for i in indices if isinstance(i, int) and 0 <= i < len(obs_cands)]
    obs_qs = []
    for i, idx in enumerate(indices):
        q = obs_cands[idx]
        obs_qs.append({
            "text": q["text"],
            "level": "观察",
            "core": i < 5,  # 前5题标核心
            "depth": 0,
            "textualBasis": f"{cn_book} {q.get('textualBasis', '')}",
            "expectedAnswer": q.get("expectedAnswer", ""),
        })
    flow.append({
        "kind": "观察",
        "cuttable": False,
        "leaderNote": r2.get("leaderNoteObs", "按经文顺序走。题目比时间多是故意的——现场挑着问，标了「核心」的先问。"),
        "questions": obs_qs,
    })

    # ── 解释 ──────────────────────────────────────────────────────────────────
    raw_interp = r2.get("selectedInterp", [])
    interp_qs = []
    for item in raw_interp:
        idx = item.get("index", -1)
        if not isinstance(idx, int) or idx < 0 or idx >= len(interp_cands):
            continue
        orig = interp_cands[idx]
        iq = {
            "text": orig["text"],
            "level": "解释",
            "core": len(interp_qs) < 2,
            "depth": 0,
            "textualBasis": f"{cn_book} {orig.get('textualBasis', '')}",
            "expectedAnswer": item.get("expectedAnswer", ""),
        }
        cert = item.get("certainty", "")
        if cert in ("直读", "推论", "并陈"):
            iq["certainty"] = cert
        interp_qs.append(iq)

    if not interp_qs:
        interp_qs = [{
            "text": "（待填写解释题）",
            "level": "解释",
            "core": True,
            "depth": 0,
            "textualBasis": "",
            "expectedAnswer": "",
        }]

    flow.append({
        "kind": "解释",
        "cuttable": False,
        "leaderNote": r2.get("leaderNoteInterp", "从经文推导，不要预设答案，让组员先说。"),
        "questions": interp_qs,
    })

    # ── 神学综合 ──────────────────────────────────────────────────────────────
    synth_raw = r2.get("synth", [])
    synth_qs = []
    for q in synth_raw:
        if isinstance(q, dict) and q.get("text"):
            synth_qs.append({
                "text": q["text"],
                "level": "神学综合",
                "core": True,
                "depth": 0,
                "expectedAnswer": q.get("expectedAnswer", ""),
            })
    if not synth_qs:
        synth_qs = [{"text": "（待填写神学综合题）", "level": "神学综合",
                     "core": True, "depth": 0, "expectedAnswer": ""}]
    flow.append({"kind": "神学综合", "cuttable": False, "questions": synth_qs})

    # ── 应用 ──────────────────────────────────────────────────────────────────
    app_raw = r2.get("app", [])
    app_qs = []
    for q in app_raw:
        if isinstance(q, dict) and q.get("text"):
            app_qs.append({
                "text": q["text"],
                "level": "应用",
                "core": True,
                "depth": 0,
                "expectedAnswer": q.get("expectedAnswer", ""),
            })
    if not app_qs:
        app_qs = [{"text": "（待填写应用题）", "level": "应用",
                   "core": True, "depth": 0, "expectedAnswer": ""}]
    flow.append({"kind": "应用", "cuttable": False, "questions": app_qs})
    # 固定收尾：回应与代祷（2026-09-25 取消「承诺 + 回访」）
    flow.append({"kind": "回应与代祷", "cuttable": False,
                 "leaderNote": "留几分钟安静，各人在神面前回应：这段经文对我说了什么，我要怎样回应祂。愿意说的就说，不点名、不写下来，下次也不汇报。然后彼此代祷——有人说了具体的事，就为那件事具体地祷告。"})

    return flow


def run(bid, ch, model, force=False):
    cn = book_cn(bid)

    # Paths
    draft_path = os.path.join(ROOT, "draft", f"{bid}{ch:02d}", "candidates.json")
    series_dir  = os.path.join(ROOT, "series", f"{cn}{ch:02d}")
    json_dir    = os.path.join(series_dir, "json")
    lesson_file = f"01-{bid.lower()}-{ch:02d}.json"
    lesson_path = os.path.join(json_dir, lesson_file)
    series_path = os.path.join(json_dir, "series.json")

    if os.path.exists(lesson_path) and not force:
        print(f"已完成（跳过）：{os.path.relpath(lesson_path, ROOT)}")
        return True

    if not os.path.exists(draft_path):
        print(f"ERROR 找不到候选材料：{draft_path}", file=sys.stderr)
        return False

    with open(draft_path, encoding="utf-8") as f:
        cands = json.load(f)

    obs     = cands.get("observations", [])
    interps = cands.get("interpretations", [])
    cross   = cands.get("crossRefs", [])

    try:
        text = chapter_text(bid, ch)
    except Exception as e:
        print(f"ERROR 读取经文：{e}", file=sys.stderr)
        return False

    t0 = time.time()

    # ── Call 1：结构 / 主旨 ────────────────────────────────────────────────────
    p1 = P_STRUCTURE.format(book=cn, ch=ch, text=text)
    try:
        r1 = ask(model, p1)
    except Exception as e:
        print(f"ERROR 模型调用1：{e}", file=sys.stderr)
        return False

    # ── Call 2：题目 ──────────────────────────────────────────────────────────
    p2 = P_QUESTIONS.format(
        book=cn, ch=ch, text=text,
        n_obs=len(obs), obs_list=format_obs_list(obs),
        n_interp=len(interps), interp_list=format_interp_list(interps),
    )
    try:
        r2 = ask(model, p2)
    except Exception as e:
        print(f"ERROR 模型调用2：{e}", file=sys.stderr)
        return False

    elapsed = round(time.time() - t0)

    # ── 组装 ──────────────────────────────────────────────────────────────────
    verses = SC.chapters(bid)[ch - 1]
    flow = build_flow(r2, obs, interps, cn, ch)

    lesson = {
        "id": f"{bid.lower()}-{ch:02d}",
        "version": "1.0.0",
        "title": r1.get("title", f"{cn} {ch} 章"),
        "seriesId": f"{bid.lower()}-{ch:02d}",
        "orderInSeries": 1,
        "passage": {
            "book": cn,
            "start": {"chapter": ch, "verse": 1},
            "end":   {"chapter": ch, "verse": len(verses)},
            "translation": "和合本",
            "boundaryChecked": True,
        },
        "genre":    GENRE_MAP.get(bid, "叙事"),
        "audience": "混合组",
        "bigIdea":  r1.get("bigIdea", ""),
        "objectives": r1.get("objectives", {"head": "", "heart": "", "hands": ""}),
        "structure":  r1.get("structure", []),
        "flow": flow,
        "crossReferences": [{"ref": c["ref"], "why": c["why"]} for c in cross],
    }

    os.makedirs(json_dir, exist_ok=True)
    with open(lesson_path, "w", encoding="utf-8") as f:
        json.dump(lesson, f, ensure_ascii=False, indent=1)

    if not os.path.exists(series_path):
        series_json = {
            "id": f"{bid.lower()}-{ch:02d}",
            "title": f"{cn} {ch} 章",
            "bigIdea": r1.get("bigIdea", ""),
            "lessons": [lesson_file],
        }
        with open(series_path, "w", encoding="utf-8") as f:
            json.dump(series_json, f, ensure_ascii=False, indent=1)

    rel = os.path.relpath(lesson_path, ROOT)
    print(f"✓ {bid}{ch:02d}  {elapsed}s → {rel}")
    return True


def main():
    ap = argparse.ArgumentParser(
        description="从 candidates.json 自动起草完整备课 JSON")
    ap.add_argument("book", help="书卷代号，如 JHN 或 GEN")
    ap.add_argument("chapter", type=int)
    ap.add_argument("--model", default="qwen3.8:27b")
    ap.add_argument("--force", action="store_true", help="覆盖已存在的讲义文件")
    args = ap.parse_args()
    ok = run(args.book.upper(), args.chapter, args.model, args.force)
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
