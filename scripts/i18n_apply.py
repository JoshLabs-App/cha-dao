#!/usr/bin/env python3
"""把源码里的中文界面字面量套上 tr()，并抽出 `data/i18n.json` 的键。

只跑一次就够了（之后新写的字符串自己记得套 tr）。再跑一遍也安全：
已经被 tr( 包住的会认出来跳过。

**字符串模板改成 {0} 占位**：`"${n} 条"` → `t("{0} 条", n)`。
模板在编译期就拼好了，查不了表，所以必须把插值拆成参数。

不碰的地方（这几处的中文是**键**不是界面文字，翻了就对不上）：
  Data.kt / Models.swift   环节时长的 when/switch、书卷简称解析表
  Theme.kt / Views.swift   分组色表、环节图标表
  AccountOAuth.swift       错误信息里认「谷歌 / 苹果」两个词
  Home.swift               hint(_:) 按标题分支
另外 const val / static let / 三引号那几处需要改成计算属性（否则换语言不重算），手工处理，脚本跳过。
"""
from __future__ import annotations

import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from i18n_scan import KT, SW, ROOT, strip_and_scan, CJK  # noqa: E402

SKIP_RANGES = {
    "Data.kt": [(54, 62), (300, 320)],
    "Theme.kt": [(78, 84), (89, 103), (105, 110)],
    "Models.swift": [(32, 45), (295, 310)],
    "Views.swift": [(34, 41), (883, 897)],
    "AccountOAuth.swift": [(14, 24), (148, 165)],
    "Home.swift": [(688, 695)],
    "Plan.swift": [(190, 196), (239, 243)],
    "Verse.kt": [(20, 30), (68, 82)],
    "Verse.swift": [(13, 22), (64, 80)],
}
SKIP_FILES = {"I18n.kt", "I18nTable.kt", "Strings.swift", "StringsTable.swift", "DebugShots.swift"}


def split_interp(text: str, swift: bool):
    """把字面量拆成「带 {0} 的键」和「参数表达式列表」。"""
    out, args, i, n = [], [], 0, len(text)
    while i < n:
        if swift and text.startswith("\\(", i):
            k, depth = i + 2, 1
            while k < n and depth:
                if text[k] == '"':
                    k += 1
                    while k < n and text[k] != '"':
                        k += 2 if text[k] == "\\" else 1
                    k += 1
                    continue
                if text[k] == "(": depth += 1
                elif text[k] == ")": depth -= 1
                k += 1
            out.append("{%d}" % len(args)); args.append(text[i + 2:k - 1]); i = k
            continue
        if not swift and text.startswith("${", i):
            k, depth = i + 2, 1
            while k < n and depth:
                if text[k] == '"':
                    k += 1
                    while k < n and text[k] != '"':
                        k += 2 if text[k] == "\\" else 1
                    k += 1
                    continue
                if text[k] == "{": depth += 1
                elif text[k] == "}": depth -= 1
                k += 1
            out.append("{%d}" % len(args)); args.append(text[i + 2:k - 1]); i = k
            continue
        if not swift and text[i] == "$":
            m = re.match(r"\$([A-Za-z_][A-Za-z0-9_]*)", text[i:])
            if m:
                out.append("{%d}" % len(args)); args.append(m.group(1)); i += m.end()
                continue
        out.append(text[i]); i += 1
    return "".join(out), args


def main() -> int:
    dry = "--dry" in sys.argv
    keys, touched, skipped = set(), 0, []
    for d, ext, swift in ((KT, ".kt", False), (SW, ".swift", True)):
        for name in sorted(os.listdir(d)):
            if not name.endswith(ext) or name in SKIP_FILES:
                continue
            path = os.path.join(d, name)
            src = open(path, encoding="utf-8").read()
            lits = [x for x in strip_and_scan(src, swift) if CJK.search(x[2])]
            edits = []
            for a, b, text, triple in lits:
                line = src.count("\n", 0, a) + 1
                if triple:
                    skipped.append((name, line, "三引号", text[:20])); continue
                if any(lo <= line <= hi for lo, hi in SKIP_RANGES.get(name, [])):
                    skipped.append((name, line, "键位", text[:20])); continue
                # 已经包过了就跳。注意 `Text(` 的结尾也是 `t(`，
                # 所以要确认 t 前面不是标识符字符，否则整个 Text(...) 都会被漏掉。
                if re.search(r"(?<![A-Za-z0-9_.])tr\($", src[:a - 1]):
                    continue
                key, args = split_interp(text, swift)
                if not CJK.search(key):
                    continue                                  # 插值吃掉后没剩汉字
                keys.add(key)
                call = 'tr("%s"%s)' % (key, "".join(", " + x for x in args))
                edits.append((a - 1, b + 1, call))
            for lo, hi, rep in sorted(edits, reverse=True):
                src = src[:lo] + rep + src[hi:]
            touched += len(edits)
            if edits and not dry:
                open(path, "w", encoding="utf-8").write(src)
    print(f"套上 tr() 的 {touched} 处，去重键 {len(keys)} 条，跳过 {len(skipped)} 处")
    for row in skipped[:10]:
        print("   跳过", row)
    out = os.path.join(ROOT, "data/i18n.json")
    old = json.load(open(out, encoding="utf-8")) if os.path.exists(out) else {}
    merged = {k: old.get(k, "") for k in sorted(keys)}
    for k, v in old.items():
        merged.setdefault(k, v)
    if not dry:
        with open(out, "w", encoding="utf-8") as f:
            json.dump(merged, f, ensure_ascii=False, indent=1)
        print(f"  键写入 data/i18n.json（未翻译 {sum(1 for v in merged.values() if not v)} 条）")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
