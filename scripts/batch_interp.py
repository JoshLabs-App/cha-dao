#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""batch_interp.py —— 批量为已有 candidates.json 补充解释题候选。

    python3 scripts/batch_interp.py GEN:1-50 JHN:1-21

· 已有 interpretations 字段的章跳过，中断后重跑同一条命令即可续上。
· 每章开跑前检查内存，避免与其它进程竞争（同 batch_draft.py 逻辑）。
· 结果追加到 draft/batch_interp.log。
"""
import sys, os, re, json, time, subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
LOG = os.path.join(ROOT, "draft", "batch_interp.log")
MODEL = "qwen3.8:27b"
NEED_COLD = 24   # GB：模型未加载时需要的空闲内存
NEED_WARM = 6    # GB：模型已加载时需要的空闲内存


def avail_gb():
    out = subprocess.run(["vm_stat"], capture_output=True, text=True).stdout
    ps = int(re.search(r"page size of (\d+)", out).group(1))
    pages = sum(int(re.search(rf"{k}:\s+(\d+)", out).group(1))
                for k in ("Pages free", "Pages inactive", "Pages speculative"))
    return pages * ps / 2**30


def model_loaded():
    try:
        import urllib.request
        raw = urllib.request.urlopen("http://localhost:11434/api/tags", timeout=3).read()
        models = json.loads(raw).get("models", [])
        return any(MODEL in m.get("name", "") for m in models)
    except Exception:
        return False


def parse_ranges(specs):
    chapters = []
    for spec in specs:
        m = re.match(r"([A-Za-z]+):(\d+)-(\d+)", spec)
        if m:
            book = m.group(1).upper()
            for ch in range(int(m.group(2)), int(m.group(3)) + 1):
                chapters.append((book, ch))
    return chapters


def already_done(book, ch):
    path = os.path.join(ROOT, "draft", f"{book}{ch:02d}", "candidates.json")
    if not os.path.exists(path):
        return False
    try:
        c = json.load(open(path, encoding="utf-8"))
        return bool(c.get("interpretations"))
    except Exception:
        return False


def run_one(book, ch):
    cmd = [sys.executable, os.path.join(HERE, "draft.py"),
           book, str(ch), "--interp-only", "--model", MODEL]
    result = subprocess.run(cmd, capture_output=True, text=True, timeout=1800)
    out = (result.stdout + result.stderr).strip()
    return result.returncode, out


def wait_memory(need):
    while True:
        free = avail_gb()
        if free >= need:
            return
        print(f"  等内存（当前 {free:.1f} GB 可用，需要 {need} GB）…")
        time.sleep(60)


def main():
    chapters = parse_ranges(sys.argv[1:])
    if not chapters:
        print("用法：python3 scripts/batch_interp.py GEN:1-50 JHN:1-21"); return

    total = len(chapters)
    done = sum(1 for b, c in chapters if already_done(b, c))
    print(f"开始补解释题候选：共 {total} 章，已完成 {done} 章，待跑 {total-done} 章")

    with open(LOG, "a", encoding="utf-8") as log:
        log.write(f"\n开始：{time.strftime('%Y-%m-%d %H:%M')}  解释题批量\n")

    for i, (book, ch) in enumerate(chapters, 1):
        if already_done(book, ch):
            continue

        need = NEED_COLD if not model_loaded() else NEED_WARM
        wait_memory(need)

        print(f"[{i}/{total}] {book} {ch}…", end=" ", flush=True)
        t0 = time.time()
        rc, out = run_one(book, ch)
        elapsed = round(time.time() - t0)
        status = "✓" if rc == 0 else "✗"
        msg = f"{status} {book}{ch:02d}  {elapsed}s  {out[:80]}"
        print(msg)
        with open(LOG, "a", encoding="utf-8") as log:
            log.write(msg + "\n")

    print(f"\n结束：{time.strftime('%Y-%m-%d %H:%M')}  日志 → draft/batch_interp.log")
    with open(LOG, "a", encoding="utf-8") as log:
        log.write(f"结束：{time.strftime('%Y-%m-%d %H:%M')}\n")


if __name__ == "__main__":
    main()
