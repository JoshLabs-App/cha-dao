#!/usr/bin/env python3
"""把源码里所有 `tr("…")` 的键收进 `data/i18n.json`，保留已有译文。

日常维护跑这个（`i18n_apply.py` 是一次性的改造，跑过就不用再跑）：

    python3 scripts/i18n_keys.py      # 新写的界面文字自动进表
    python3 scripts/i18n_gen.py       # 再生成两端的字符串表

源码里删掉的键会被搬到 `_unused` 里而不是直接丢，免得改一版文案就把译文弄没了。
"""
from __future__ import annotations

import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from i18n_scan import KT, SW, ROOT, strip_and_scan, CJK  # noqa: E402

OUT = os.path.join(ROOT, "data/i18n.json")


def main() -> int:
    live = set()
    for d, ext, swift in ((KT, ".kt", False), (SW, ".swift", True)):
        for name in sorted(os.listdir(d)):
            if not name.endswith(ext):
                continue
            src = open(os.path.join(d, name), encoding="utf-8").read()
            for a, b, text, triple in strip_and_scan(src, swift):
                if not CJK.search(text) or triple:
                    continue
                if re.search(r"(?<![A-Za-z0-9_.])tr\($", src[:a - 1]):
                    live.add(text)
    old = json.load(open(OUT, encoding="utf-8")) if os.path.exists(OUT) else {}
    unused = old.pop("_unused", {})
    # `_data` 是数据里的中文（书卷名、分组名、环节名、版本名），源码里搜不到 tr("…")，
    # 所以不能按「没出现就退役」处理——原样留着。
    data = old.pop("_data", {})
    out = {k: old.get(k, unused.get(k, "")) for k in sorted(live)}
    gone = {k: v for k, v in list(old.items()) + list(unused.items()) if v and k not in live}
    if data:
        out["_data"] = data
    if gone:
        out["_unused"] = dict(sorted(gone.items()))
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, indent=1)
    todo = sum(1 for k, v in out.items() if k not in ("_unused", "_data") and not v)
    print(f"在用的键 {len(live)} 条，还没译 {todo} 条，退役 {len(gone)} 条")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
