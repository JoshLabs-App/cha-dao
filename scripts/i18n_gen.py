#!/usr/bin/env python3
"""从 `data/i18n.json` 生成两端的字符串表。

    python3 scripts/i18n_gen.py

产出（**不要手改，改了下次生成就没了**）：
    android/app/src/main/java/app/joshlabs/chadao/I18nTable.kt
    ios/ChaDao/Sources/StringsTable.swift

键是中文原文，值是英文。值留空 = 还没译，运行时自动退回中文。
"""
from __future__ import annotations

import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "data/i18n.json")
KT = os.path.join(ROOT, "android/app/src/main/java/app/joshlabs/chadao/I18nTable.kt")
SW = os.path.join(ROOT, "ios/ChaDao/Sources/StringsTable.swift")

HEAD = "// 由 scripts/i18n_gen.py 从 data/i18n.json 生成，不要手改。\n// 键 = 中文原文，值 = 英文；没译的条目不进表，运行时退回中文。\n"


def esc(s: str) -> str:
    return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("$", "\\$")


def esc_swift(s: str) -> str:
    return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def main() -> int:
    raw = json.load(open(SRC, encoding="utf-8"))
    raw.pop("_unused", None)                       # 退役条目不进包
    abbr = {k: v for k, v in raw.pop("_abbr", {}).items() if v}
    table = {k: v for k, v in raw.pop("_data", {}).items() if v}
    table.update({k: v for k, v in raw.items() if v})
    rows = sorted(table.items())

    # Kotlin 的 mapOf 是可变参数，一口气塞 500 多对会超方法字节码上限；
    # 分批建再合并，稳妥且可读。
    with open(KT, "w", encoding="utf-8") as f:
        f.write("package app.joshlabs.chadao\n\n" + HEAD + "\nobject I18nTable {\n")
        chunks = [rows[i:i + 80] for i in range(0, len(rows), 80)] or [[]]
        for n, chunk in enumerate(chunks):
            f.write(f"    private fun part{n}(): Map<String, String> = mapOf(\n")
            for k, v in chunk:
                f.write(f'        "{esc(k)}" to "{esc(v)}",\n')
            f.write("    )\n\n")
        f.write("    val en: Map<String, String> by lazy {\n        buildMap {\n")
        for n in range(len(chunks)):
            f.write(f"            putAll(part{n}())\n")
        f.write("        }\n    }\n\n")
        f.write("    /** 紧凑位置用的英文缩写（日历格、底栏这种一格放不下全名的地方）。 */\n")
        f.write("    val short: Map<String, String> = mapOf(\n")
        for k, v in sorted(abbr.items()):
            f.write(f'        "{esc(k)}" to "{esc(v)}",\n')
        f.write("    )\n}\n")

    with open(SW, "w", encoding="utf-8") as f:
        f.write(HEAD + "\nenum StringsTable {\n    static let en: [String: String] = [\n")
        for k, v in rows:
            f.write(f'        "{esc_swift(k)}": "{esc_swift(v)}",\n')
        f.write(("        :\n" if not rows else "") + "    ]\n\n")
        f.write("    /// 紧凑位置用的英文缩写（日历格、底栏这种一格放不下全名的地方）。\n")
        f.write("    static let short: [String: String] = [\n")
        for k, v in sorted(abbr.items()):
            f.write(f'        "{esc_swift(k)}": "{esc_swift(v)}",\n')
        f.write(("        :\n" if not abbr else "") + "    ]\n}\n")

    total = len(raw) + len(table) - len([1 for k in raw if raw[k]])
    print(f"生成两端字符串表：{len(rows)} 条已译 / 共 {total} 条")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
