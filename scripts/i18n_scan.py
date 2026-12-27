#!/usr/bin/env python3
"""扫出两端源码里所有「含汉字的字符串字面量」。

界面中英文的第一步。为什么用汉字当键、而不另起一套 key：
改动面小到只有「加一层 t()」，漏译自动退回中文，不会出现 `home.title` 这种裸键漏在界面上。

跳过注释（`//` `/* */`）和文档注释——那里面汉字最多，但一个字也不上屏。
"""
from __future__ import annotations

import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
KT = os.path.join(ROOT, "android/app/src/main/java/app/joshlabs/chadao")
SW = os.path.join(ROOT, "ios/ChaDao/Sources")

CJK = re.compile(r"[一-鿿　-〿＀-￯]")


def strip_and_scan(src: str, swift: bool):
    """一次扫过整个文件，同时认注释和字符串——正则做不到，得手写状态机。

    产出 (起, 止, 内容, 是不是三引号)，位置是字面量**内容**的区间，不含引号。
    """
    out = []
    i, n = 0, len(src)
    while i < n:
        c = src[i]
        if c == "/" and i + 1 < n and src[i + 1] == "/":
            j = src.find("\n", i)
            i = n if j < 0 else j + 1
            continue
        if c == "/" and i + 1 < n and src[i + 1] == "*":
            depth, i = 1, i + 2      # Kotlin/Swift 的块注释都能嵌套
            while i < n and depth:
                if src.startswith("/*", i): depth, i = depth + 1, i + 2
                elif src.startswith("*/", i): depth, i = depth - 1, i + 2
                else: i += 1
            continue
        if src.startswith('"""', i):
            j = src.find('"""', i + 3)
            if j < 0: break
            out.append((i + 3, j, src[i + 3:j], True))
            i = j + 3
            continue
        if c == '"':
            j, buf = i + 1, []
            while j < n:
                # Swift 的 \(…) 里可以再塞字符串（三目、?? 兜底都常见），
                # 一看到引号就收尾会把字面量截断——所以插值要配对括号整块吞掉。
                if not swift and src.startswith("${", j):
                    k, depth = j + 2, 1
                    while k < n and depth:
                        if src[k] == '"':
                            k += 1
                            while k < n and src[k] != '"':
                                k += 2 if src[k] == "\\" else 1
                            k += 1
                            continue
                        if src[k] == "{": depth += 1
                        elif src[k] == "}": depth -= 1
                        k += 1
                    buf.append(src[j:k]); j = k; continue
                if swift and src.startswith("\\(", j):
                    k, depth = j + 2, 1
                    while k < n and depth:
                        if src[k] == '"':
                            k += 1
                            while k < n and src[k] != '"':
                                k += 2 if src[k] == "\\" else 1
                            k += 1
                            continue
                        if src[k] == "(": depth += 1
                        elif src[k] == ")": depth -= 1
                        k += 1
                    buf.append(src[j:k]); j = k; continue
                if src[j] == "\\": buf.append(src[j:j + 2]); j += 2; continue
                if src[j] == '"' or src[j] == "\n": break
                buf.append(src[j]); j += 1
            if j < n and src[j] == '"':
                out.append((i + 1, j, "".join(buf), False))
                i = j + 1
            else:
                i += 1
            continue
        if c == "'" and not swift:       # Kotlin 的字符字面量
            j = i + 1
            while j < n and src[j] != "'":
                j += 2 if src[j] == "\\" else 1
            i = j + 1
            continue
        i += 1
    return out


def interp(s: str, swift: bool) -> bool:
    return ("\\(" in s) if swift else bool(re.search(r"\$\{|\$[A-Za-z_]", s))


def main() -> int:
    rows = []
    for d, ext, swift in ((KT, ".kt", False), (SW, ".swift", True)):
        for name in sorted(os.listdir(d)):
            if not name.endswith(ext):
                continue
            with open(os.path.join(d, name), encoding="utf-8") as f:
                src = f.read()
            for a, b, text, triple in strip_and_scan(src, swift):
                if not CJK.search(text):
                    continue
                rows.append({
                    "file": name, "start": a, "end": b, "text": text,
                    "triple": triple, "interp": interp(text, swift),
                    "line": src.count("\n", 0, a) + 1,
                })
    plain = sorted({r["text"] for r in rows if not r["interp"] and not r["triple"]})
    fancy = sorted({r["text"] for r in rows if r["interp"] or r["triple"]})
    print(f"含汉字的字面量 {len(rows)} 处：")
    print(f"  直白的   去重 {len(plain)} 条")
    print(f"  带插值/三引号 去重 {len(fancy)} 条")
    if "--dump" in sys.argv:
        with open(os.path.join(ROOT, "scripts/.i18n-scan.json"), "w", encoding="utf-8") as f:
            json.dump({"rows": rows, "plain": plain, "fancy": fancy}, f, ensure_ascii=False, indent=1)
        print("  → scripts/.i18n-scan.json")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
