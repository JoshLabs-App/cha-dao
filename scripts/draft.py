#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""draft.py —— 本地模型起草，代码验证，全部落盘。

    python3 scripts/draft.py GEN 34
    python3 scripts/draft.py JHN 5 --n 16 --model qwen3.8:27b
    python3 scripts/draft.py GEN 34 --interp-only   # 只补解释题，不调观察题/出处

设计约束（这是它存在的理由）：
  · 整章经文必须进上下文——模型凭记忆答就会编。
  · 模型只出候选，不出成品：定级、神学综合的落点、牧养判断不交给它。
  · 所有产物写进 draft/<书><章>/，标准输出只回一行。
    草稿走文件不走对话，几千字的草稿才不会被后面每一轮重读一遍。
"""
import sys, os, re, json, time, argparse, urllib.request, urllib.error

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import scripture as SC

ROOT = os.path.dirname(HERE)
OLLAMA = os.environ.get("OLLAMA_URL", "http://localhost:11434/api/generate")

# ── 观察题的判准：答案必须能用手指在本章指出来 ───────────────────────────
# 出现这些词，多半已经是解释层，不是观察层。
INTERP = ["心意", "意味", "象征", "预表", "表明", "显出", "显明", "说明了",
          "为什么", "反映", "暗示", "代表", "寓意", "教导我们", "提醒我们"]

# 议题若标 B/C 却撞上这些词，一律打回人工——A 级不能当次要议题放掉。
A_LEVEL = ["称义", "因信", "唯独恩典", "三位一体", "神性", "人性", "代死",
           "复活", "圣经权威", "默示", "终局审判", "再来", "得救的必要条件"]

PUNCT = re.compile(r"[，。；：、「」『』（）〔〕？！…—\s·,.;:?!\"'()\[\]]")


def ask(model, prompt, ctx=12288, temp=0.2, timeout=1800):
    body = json.dumps({"model": model, "prompt": prompt, "stream": False,
                       "think": False, "format": "json",
                       "options": {"temperature": temp, "num_ctx": ctx}}).encode()
    req = urllib.request.Request(OLLAMA, data=body,
                                 headers={"Content-Type": "application/json"})
    raw = urllib.request.urlopen(req, timeout=timeout).read()
    return json.loads(json.loads(raw)["response"])


def lcs(a, b):
    """最长公共子串长度。答案很短，朴素 DP 足够。"""
    if not a or not b:
        return 0
    prev = [0] * (len(b) + 1)
    best = 0
    for ca in a:
        cur = [0] * (len(b) + 1)
        for j, cb in enumerate(b, 1):
            if ca == cb:
                cur[j] = prev[j - 1] + 1
                if cur[j] > best:
                    best = cur[j]
        prev = cur
    return best


def parse_basis(bid, ch, s):
    """把「34:5」「5-7」「第 5 节」一类写法解析成本章的节号列表。"""
    ns = set()
    for m in re.finditer(r"(\d+)\s*[:：]\s*(\d+)(?:\s*[-–—]\s*(\d+))?", s or ""):
        c = int(m.group(1))
        if c != ch:
            continue
        a, b = int(m.group(2)), int(m.group(3) or m.group(2))
        ns.update(range(a, b + 1))
    if not ns:
        for m in re.finditer(r"(?<![\d:：])(\d+)(?:\s*[-–—]\s*(\d+))?\s*节?", s or ""):
            a, b = int(m.group(1)), int(m.group(2) or m.group(1))
            if 0 < a <= b:
                ns.update(range(a, b + 1))
    total = len(SC.chapters(bid)[ch - 1])
    return sorted(n for n in ns if 1 <= n <= total)


def check_obs(bid, ch, items):
    """逐条验证观察题候选，不改内容，只贴标签。"""
    vs = SC.chapters(bid)[ch - 1]
    out = []
    for it in items:
        q = (it.get("text") or "").strip()
        ans = (it.get("expectedAnswer") or "").strip()
        basis = (it.get("textualBasis") or "").strip()
        ns = parse_basis(bid, ch, basis)
        src = "".join(vs[n - 1] for n in ns)
        clean = PUNCT.sub("", ans)
        src_clean = PUNCT.sub("", src)
        run = lcs(clean, src_clean)
        # 多段答案（逗号分隔）逐段验；单段短答案整串在即通过；长答案看 4 字重合。
        parts = [PUNCT.sub("", p.strip()) for p in re.split(r'[，,、；;]', ans) if p.strip()]
        if not parts:
            parts = [clean]
        found = bool(clean) and all(
            p and (p in src_clean or lcs(p, src_clean) >= min(len(p), 4))
            for p in parts
        )
        flags = []
        if not q or not ans:
            flags.append("空缺")
        if not ns:
            flags.append("依据无法解析到本章节号")
        elif not found:
            flags.append(f"答案在所引节里指不出来（最长重合 {run} 字）")
        # INTERP 词只在答案找不到时才有意义——答案能在经文里指出来，问题就是观察层
        if not found:
            q_for_interp = re.sub(r'称[^，。？！为]{0,10}为什么', '', q)
            hit = [w for w in INTERP if w in q_for_interp or w in ans]
            if hit:
                flags.append("像解释题不像观察题：" + "、".join(hit))
        a_hit = [w for w in A_LEVEL if w in ans]
        if a_hit:
            flags.append("触及 A 级教义，需人工定级：" + "、".join(a_hit))
        out.append({"text": q, "level": "观察", "expectedAnswer": ans,
                    "textualBasis": basis, "verses": ns,
                    "overlap": run, "ok": not flags,
                    "needsReview": bool(flags), "flags": flags})
    return out


def check_refs(items):
    """候选出处：只验证真实存在，不判断适不适用——那一步是人的。"""
    out = []
    for it in items:
        ref = (it.get("ref") or "").strip()
        seen = {}
        SC.linkify(ref, None, seen)
        payload = SC.payload(seen, cap=4)
        ok = bool(payload)
        text = ""
        if ok:
            v = next(iter(payload.values()))
            text = v.get("text") or v.get("html") or ""
            if isinstance(text, list):
                text = "".join(text)
        out.append({"ref": ref, "why": (it.get("why") or "").strip(),
                    "exists": ok, "text": re.sub("<[^>]+>", "", str(text))[:160],
                    "needsReview": True,
                    "note": "" if ok else "这个出处在和合本里找不到，模型可能编了节号"})
    return out


def write(d, bid, name, ch, model, secs, O, R, I=None):
    good = [x for x in O if x["ok"]]
    payload = {"book": bid, "chapter": ch, "model": model,
               "seconds": secs, "observations": O, "crossRefs": R}
    if I is not None:
        payload["interpretations"] = I
    json.dump(payload, open(os.path.join(d, "candidates.json"), "w"),
              ensure_ascii=False, indent=2)

    with open(os.path.join(d, "report.txt"), "w") as f:
        f.write(f"{name} {ch}　{model}　{secs}s\n")
        f.write(f"观察题候选 {len(O)}，通过字面检查 {len(good)}\n\n")
        for i, x in enumerate(O, 1):
            f.write(f"[{i:2}] {'✓' if x['ok'] else '×'} {x['text']}\n")
            f.write(f"     答：{x['expectedAnswer']}\n     依据：{x['textualBasis']}\n")
            for fl in x["flags"]:
                f.write(f"     ⚠ {fl}\n")
            f.write("\n")
        f.write("候选出处（存在性已验，适用性未判——这一步留给人）\n")
        for x in R:
            f.write(f"  {'✓' if x['exists'] else '×'} {x['ref']}　{x['why']}\n")
            if x["text"]:
                f.write(f"      {x['text']}\n")
            if x["note"]:
                f.write(f"      ⚠ {x['note']}\n")
        if I:
            f.write(f"\n解释题候选（共 {len(I)} 条，结论和分级留 Josh）\n")
            for i, x in enumerate(I, 1):
                f.write(f"  [{i}] {x['text']}\n")
                f.write(f"       依据：{x.get('textualBasis','')}　→ {x.get('hint','')}\n")

    bad = len(O) - len(good)
    dead = sum(1 for x in R if not x["exists"])
    interp_note = f"，解释题 {len(I)} 条" if I else ""
    print(f"{name} {ch}：观察题 {len(good)}/{len(O)} 通过，出处 {len(R)-dead}/{len(R)} 存在{interp_note}"
          f"　→ {os.path.relpath(d, ROOT)}/report.txt"
          + (f"　（{bad} 条待改，{dead} 条出处可疑）" if bad or dead else ""))


P_OBS = """你是归纳法查经的备课助手。以下是和合本《{book}》第 {ch} 章全文，节号在前。

{text}

请出 {n} 条**观察题**。观察题的唯一判准：答案必须能用手指在本章字面上指出来。
凡是要推测动机、意义、象征、原因的，都不是观察题，不要出。

只输出 JSON：{{"items":[{{"text":"问题","expectedAnswer":"答案，尽量用经文原话","textualBasis":"{ch}:节号"}}]}}
每条的 expectedAnswer 必须能在 textualBasis 所指的那几节里逐字找到依据。"""

P_REF = """以下是和合本《{book}》第 {ch} 章全文，节号在前。

{text}

请列出 6 条与本章相关的圣经他处经文作为候选参照，每条写明关系（如主题平行、后文回顾、律法背景、新约引用）。
不要下结论，只给线索。只输出 JSON：{{"items":[{{"ref":"书卷 章:节","why":"关系"}}]}}"""

P_INTERP = """你是归纳法查经的备课助手。以下是和合本《{book}》第 {ch} 章全文，节号在前。

{text}

请出 {n} 条**解释题**候选，供带查者从中挑选，再自己写预期答案。

解释题判准（严格遵守）：
1. 必须扎根本章具体经文，注明依据节号；不要出泛泛的神学题
2. 问「这里说的是什么意思」「经文为什么这样写」「这个细节说明了什么」
3. 不要把答案塞进题目里；不要出「你认为」「你觉得」之类的应用题
4. 同一道题最好只问一件事；不要一题三问
5. 答案应可从经文推导——不是开放性的观点题

每条附一句简短的「带查方向」（hint），不是完整答案，是提示带查者关注的方向。

只输出 JSON：{{"items":[{{"text":"问题","textualBasis":"{ch}:节号","hint":"一句方向提示"}}]}}"""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("book"); ap.add_argument("chapter", type=int)
    ap.add_argument("--model", default="qwen3.8:27b")
    ap.add_argument("--n", type=int, default=12)
    ap.add_argument("--ni", type=int, default=6, help="解释题候选数量（默认 6）")
    ap.add_argument("--out", default=None)
    ap.add_argument("--recheck", action="store_true", help="不调模型，按当前判准重验已有草稿")
    ap.add_argument("--interp-only", action="store_true",
                    help="只补解释题候选到已有 candidates.json，不重跑观察题/出处")
    a = ap.parse_args()

    bid = SC.ABBR.get(a.book, a.book.upper())
    try:
        vs = SC.chapters(bid)[a.chapter - 1]
    except (KeyError, IndexError):
        print(f"✗ 没有 {a.book} {a.chapter} 这一章"); return 1
    name = SC.SHORT.get(bid, bid)
    text = "\n".join(f"{i+1} {t}" for i, t in enumerate(vs))

    d = a.out or os.path.join(ROOT, "draft", f"{bid}{a.chapter:02d}")
    os.makedirs(d, exist_ok=True)

    cpath = os.path.join(d, "candidates.json")

    if a.recheck:
        # 不调模型，只拿已有 candidates.json 按当前判准重验、重写报告。
        c = json.load(open(cpath))
        O = check_obs(bid, a.chapter, c["observations"])
        R = check_refs(c["crossRefs"])
        write(d, bid, name, a.chapter, c.get("model", a.model), c.get("seconds", 0), O, R,
              c.get("interpretations"))
        return 0

    if a.interp_only:
        # 只补解释题，读现有 candidates.json，追加 interpretations 字段后写回。
        if not os.path.exists(cpath):
            print(f"✗ 找不到 {cpath}，先跑完整草稿再用 --interp-only"); return 1
        c = json.load(open(cpath))
        if c.get("interpretations"):
            print(f"  跳过 {name} {a.chapter}（已有解释题候选）"); return 0
        t0 = time.time()
        try:
            raw = ask(a.model, P_INTERP.format(book=name, ch=a.chapter, text=text, n=a.ni))
        except urllib.error.URLError as e:
            print(f"✗ 连不上本地模型（{OLLAMA}）：{e.reason}"); return 1
        except Exception as e:
            print(f"✗ 本地模型返回的不是合法 JSON：{e}"); return 1
        I = [{"text": x.get("text","").strip(),
              "textualBasis": x.get("textualBasis",""),
              "hint": x.get("hint","").strip(),
              "needsReview": True}
             for x in raw.get("items", []) if x.get("text","").strip()]
        c["interpretations"] = I
        json.dump(c, open(cpath, "w"), ensure_ascii=False, indent=2)
        # 重写 report.txt 追加解释题部分
        O = c["observations"]; R = c["crossRefs"]
        write(d, bid, name, a.chapter, c.get("model", a.model),
              c.get("seconds", 0), O, R, I)
        secs = round(time.time() - t0)
        print(f"{name} {a.chapter}：解释题候选 {len(I)} 条　{secs}s　→ {os.path.relpath(d, ROOT)}/")
        return 0

    t0 = time.time()
    try:
        obs = ask(a.model, P_OBS.format(book=name, ch=a.chapter, text=text, n=a.n))
        refs = ask(a.model, P_REF.format(book=name, ch=a.chapter, text=text))
    except urllib.error.URLError as e:
        print(f"✗ 连不上本地模型（{OLLAMA}）：{e.reason}。先启动 ollama。"); return 1
    except Exception as e:
        print(f"✗ 本地模型返回的不是合法 JSON：{e}"); return 1

    O = check_obs(bid, a.chapter, obs.get("items", []))
    R = check_refs(refs.get("items", []))
    write(d, bid, name, a.chapter, a.model, round(time.time() - t0), O, R)
    return 0


if __name__ == "__main__":
    sys.exit(main())
