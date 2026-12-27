#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""batch_lesson.py —— 批量自动出备课 JSON。

    python3 scripts/batch_lesson.py GEN:1-50 JHN:1-21
    python3 scripts/batch_lesson.py JHN:1-5              # 只跑前五章
    python3 scripts/batch_lesson.py JHN:1-21 --force     # 全部重出

· 已存在讲义文件的章跳过，中断后重跑同一命令续上
· 章与章之间检查内存，避免与其他进程竞争
· 日志写入 draft/batch_lesson.log
"""
import sys, os, re, json, time, subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
LOG = os.path.join(ROOT, "draft", "batch_lesson.log")
MODEL = "qwen3.8:27b"
NEED_COLD = 24   # GB：模型未加载时需要的空闲内存
NEED_WARM = 6    # GB：模型已加载时需要的空闲内存


def avail_gb():
    out = subprocess.run(["vm_stat"], capture_output=True, text=True).stdout
    ps = int(re.search(r"page size of (\d+)", out).group(1))
    pages = sum(
        int(re.search(rf"{k}:\s+(\d+)", out).group(1))
        for k in ("Pages free", "Pages inactive", "Pages speculative")
    )
    return pages * ps / 2**30


def model_loaded():
    try:
        import urllib.request
        raw = urllib.request.urlopen(
            "http://localhost:11434/api/tags", timeout=3).read()
        models = json.loads(raw).get("models", [])
        return any(MODEL in m.get("name", "") for m in models)
    except Exception:
        return False


def wait_memory(need):
    while True:
        free = avail_gb()
        if free >= need:
            return
        print(f"  等内存（当前 {free:.1f} GB，需要 {need} GB）…", flush=True)
        time.sleep(60)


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
    import scripture as SC
    sys.path.insert(0, HERE)
    try:
        cn = SC.BOOKS[book]["name"] if book in SC.BOOKS else book
    except Exception:
        cn = book
    path = os.path.join(
        ROOT, "series", f"{cn}{ch:02d}", "json", f"01-{book.lower()}-{ch:02d}.json")
    return os.path.exists(path)


def run_one(book, ch, force=False):
    cmd = [sys.executable, os.path.join(HERE, "draft_lesson.py"),
           book, str(ch), "--model", MODEL]
    if force:
        cmd.append("--force")
    result = subprocess.run(cmd, capture_output=True, text=True, timeout=3600)
    out = (result.stdout + result.stderr).strip()
    return result.returncode, out


def main():
    args = sys.argv[1:]
    force = "--force" in args
    args = [a for a in args if a != "--force"]

    chapters = parse_ranges(args)
    if not chapters:
        print("用法：python3 scripts/batch_lesson.py GEN:1-50 JHN:1-21")
        return

    total = len(chapters)
    done = sum(1 for b, c in chapters if already_done(b, c))
    print(f"备课批量：共 {total} 章，已完成 {done} 章，待跑 {total - done} 章")
    if force:
        print("  --force：已完成的章也会重跑")

    with open(LOG, "a", encoding="utf-8") as log:
        log.write(f"\n开始：{time.strftime('%Y-%m-%d %H:%M')}  备课批量\n")

    for i, (book, ch) in enumerate(chapters, 1):
        if not force and already_done(book, ch):
            continue

        need = NEED_COLD if not model_loaded() else NEED_WARM
        wait_memory(need)

        print(f"[{i}/{total}] {book} {ch}…", end=" ", flush=True)
        t0 = time.time()
        rc, out = run_one(book, ch, force)
        elapsed = round(time.time() - t0)
        status = "✓" if rc == 0 else "✗"
        msg = f"{status} {book}{ch:02d}  {elapsed}s  {out[:100]}"
        print(msg)
        with open(LOG, "a", encoding="utf-8") as log:
            log.write(msg + "\n")

    print(f"\n结束：{time.strftime('%Y-%m-%d %H:%M')}  日志 → draft/batch_lesson.log")
    with open(LOG, "a", encoding="utf-8") as log:
        log.write(f"结束：{time.strftime('%Y-%m-%d %H:%M')}\n")


if __name__ == "__main__":
    main()
