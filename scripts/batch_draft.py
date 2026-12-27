#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""batch_draft.py —— 逐章调 draft.py，给别的线程（本地 TTS 等）让内存。

    python3 scripts/batch_draft.py GEN:1-50 JHN:1-21

· 一次只跑一章，模型只常驻一份。
· 每章开跑前看可用内存：模型没加载时要留出 NEED_COLD，已加载时留 NEED_WARM，
  不够就每分钟重看一次，等别的进程让出来。
· 已有 candidates.json 的章跳过，中断后重跑同一条命令即可续上。
· 每章一行结果追加到 draft/batch.log；全部跑完卸载模型，把内存还回去。
"""
import sys, os, re, json, time, subprocess, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
LOG = os.path.join(ROOT, "draft", "batch.log")
MODEL = "qwen3.8:27b"
NEED_COLD = 24   # GB：模型约 18 GB + 给 TTS 波动和系统留余量
NEED_WARM = 6    # GB：模型已在内存里，只需余量


def avail_gb():
    out = subprocess.run(["vm_stat"], capture_output=True, text=True).stdout
    ps = int(re.search(r"page size of (\d+)", out).group(1))
    pages = sum(int(re.search(rf"{k}:\s+(\d+)", out).group(1))
                for k in ("Pages free", "Pages inactive", "Pages speculative"))
    return pages * ps / 2**30


def model_loaded():
    try:
        r = json.load(urllib.request.urlopen("http://localhost:11434/api/ps", timeout=5))
        return any(m.get("name", "").startswith(MODEL) for m in r.get("models", []))
    except Exception:
        return False


def log(line):
    stamp = time.strftime("%m-%d %H:%M")
    with open(LOG, "a") as f:
        f.write(f"{stamp}  {line}\n")


def unload():
    body = json.dumps({"model": MODEL, "keep_alive": 0}).encode()
    try:
        urllib.request.urlopen(urllib.request.Request(
            "http://localhost:11434/api/generate", data=body,
            headers={"Content-Type": "application/json"}), timeout=30).read()
    except Exception:
        pass


def main():
    jobs = []
    for spec in sys.argv[1:]:
        book, rng = spec.split(":")
        a, b = (int(x) for x in rng.split("-"))
        jobs += [(book, c) for c in range(a, b + 1)]
    log(f"开始：{' '.join(sys.argv[1:])}，共 {len(jobs)} 章")
    done = 0
    for book, ch in jobs:
        d = os.path.join(ROOT, "draft", f"{book}{ch:02d}")
        if os.path.exists(os.path.join(d, "candidates.json")):
            continue
        waited = False
        while True:
            need = NEED_WARM if model_loaded() else NEED_COLD
            if avail_gb() >= need:
                break
            if not waited:
                log(f"{book} {ch} 等内存：可用 {avail_gb():.1f} GB，需要 {need} GB")
                waited = True
            time.sleep(60)
        r = subprocess.run([sys.executable, os.path.join(HERE, "draft.py"), book, str(ch)],
                           capture_output=True, text=True)
        log((r.stdout.strip() or r.stderr.strip().splitlines()[-1:] and r.stderr.strip().splitlines()[-1]
             or f"{book} {ch} 无输出，退出码 {r.returncode}"))
        done += 1
    unload()
    log(f"结束：本次跑了 {done} 章，模型已卸载")


if __name__ == "__main__":
    main()
