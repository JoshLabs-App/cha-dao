#!/usr/bin/env python3
"""把 AskBible 的经文库转成「查到」的版本目录，并生成繁体版内容。

AskBible 的每个译本是一个 SQLite：`verse(book_id, chapter, verse, text)`，
**book_id 和我们的完全一致**（GEN / 1CH / …），所以转换基本是直通的。

产出（都在 `ios/ChaDao/Resources/` 下，安卓由 sync-app-data.sh 同步）：

    bible/<版本号>/<BOOK>.json    {"chapters": [[第1节, 第2节, ...], ...]}
    bible/versions.json           版本清单：号、名字、语言、说明、有没有真人朗读

繁体（Josh 2026-09-23：「包括内容，我们要有自动转换为繁体」）：

    经文     用 AskBible 的 cuv-trad，**是真的繁体和合本，不是转出来的**
    课程     lessons-hant/    ← zhconv 从简体课件转（1189 份）
    方法论   method-hant/     ← 同上

    转换用 `zhconv` 的 zh-hant（不是 zh-tw）：只做字形转换，不换用词。
    「软件/軟體」这种台湾用语的替换会把查经术语也一起改掉，不值得冒这个险。

用法：
    python3 scripts/import_versions.py            # 全做
    python3 scripts/import_versions.py --hant     # 只重做繁体内容
"""
from __future__ import annotations

import json
import os
import sqlite3
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, "ios/ChaDao/Resources")
ASKBIBLE = os.path.expanduser("~/Desktop/APP/01AskBible/data/bible/sqlite")

# 收哪几个版本。**只收能确认版权的**：
#   和合本 1919 / KJV 1611 / ASV 1901 / WEB —— 都是公有领域。
#   AskBible 里那几个中文译本（cbs / swcb / otb）meta 表没有任何版权信息，查不出许可，先不收。
# `path` = 经文文件在 Resources 下的目录。
#
# ⚠️ **cuvs 和 web 指向 `cuv/` 和 `web/`，不是 `bible/cuvs/` 和 `bible/web/`**。
# 这两份内容**早就打进包里了**（`ios/project.yml` 里的 `Resources/cuv`、`Resources/web`），
# 2026-09-23 比对过：66 卷逐章逐节完全一致，只是老文件多了 `id`/`name` 两个键。
# 再导一份到 `bible/` 下就是**同样的经文在仓库和内容包里各躺两遍、白多 10MB**。
# 所以这两个版本 `export=False`，只登记不导出。
#
# cuvt / kjv 是新增的，`bible/` 下那份是唯一一份，走内容包下发（不进 IPA）。
VERSIONS = [
    # (版本号, sqlite 文件, 显示名, 语言, 说明, 有没有真人朗读, 目录, 要不要导出)
    ("cuvs", "cuv-simp.sqlite", "和合本（简体）", "zh-Hans", "1919 年官话和合本，公有领域",
     True, "cuv", False),
    ("cuvt", "cuv-trad.sqlite", "和合本（繁體）", "zh-Hant", "1919 年官話和合本繁體字形，公有領域",
     True, "bible/cuvt", True),
    ("kjv", "kjv.sqlite", "King James Version", "en", "1611 年钦定本，公有领域",
     False, "bible/kjv", True),
    ("web", "web-en.sqlite", "World English Bible", "en", "现代英文（Majority Text 底本），公有领域；极少数古卷异文节与和合本略有差异",
     False, "web", False),
]

# 版权译本：**只联网读，不落盘、不打进包里**。
# 经文从 worker/ 那个 Cloudflare Worker 代理取，key 在 Worker 的 secret 里，不进客户端。
# 两把 key 都是 AskBible 已在用的正规渠道（NIV = YouVersion Platform API，
# ESV = Crossway 官方 API），详见 docs/DECISIONS.md「NIV 更正」那一节。
#
# `notice` 必须随经文一起显示，不能由界面自行决定显不显示——这是授权条件。
ONLINE = [
    # (版本号, 显示名, 语言, 说明, 署名)
    ("niv", "New International Version", "en", "NIV，联网读取，需要网络",
     "Scripture quotations taken from The Holy Bible, New International Version® NIV®. "
     "Copyright © 1973, 1978, 1984, 2011 by Biblica, Inc.™ Used by permission. "
     "All rights reserved worldwide."),
    ("esv", "English Standard Version", "en", "ESV，联网读取，需要网络",
     "Scripture quotations are from the ESV® Bible (The Holy Bible, English Standard Version®), "
     "© 2001 Crossway."),
    # 当代译本 / 中文标准译本（Josh 2026-09-24「1 要」）。
    # 这四个走的是和 NIV 同一把 key 的官方 API，实测都能取到。
    ("ccbs", "当代译本（简体）", "zh-Hans", "CCB，联网读取，需要网络",
     "《圣经·当代译本》Chinese Contemporary Bible. Copyright © 1979, 2005, 2007, 2011, 2022 "
     "by Biblica, Inc.® Used by permission. All rights reserved worldwide."),
    ("ccbt", "當代譯本（繁體）", "zh-Hant", "CCB，聯網讀取，需要網絡",
     "《聖經·當代譯本》Chinese Contemporary Bible. Copyright © 1979, 2005, 2007, 2011, 2023 "
     "by Biblica, Inc.® Used by permission. All rights reserved worldwide."),
    ("csbs", "中文标准译本（简体）", "zh-Hans", "CSB，联网读取，需要网络",
     "《中文标准译本》Chinese Standard Bible® © 2011 Global Bible Initiative. 蒙允许使用。"),
    ("csbt", "中文標準譯本（繁體）", "zh-Hant", "CSB，聯網讀取，需要網絡",
     "《中文標準譯本》Chinese Standard Bible® © 2011 Global Bible Initiative. 蒙允許使用。"),
    # 和合本修订版（RCUV，2010）。Josh 2026-09-24：「我需要新版合和本 增加」。
    # ⚠️ 它**不在我们那把 YVP key 的授权目录里**（139/140 打过去 404），
    # Worker 里是转给 AskBible 取的，详见 worker/src/index.ts 的 rcuvs/rcuvt 注释。
    ("rcuvs", "和合本修订版（简体）", "zh-Hans", "RCUV 2010，联网读取，需要网络",
     "《和合本修订版》© 2006, 2010, 2017 香港圣经公会 Hong Kong Bible Society. 蒙允许使用。"),
    ("rcuvt", "和合本修訂版（繁體）", "zh-Hant", "RCUV 2010，聯網讀取，需要網絡",
     "《和合本修訂版》© 2006, 2010, 2017 香港聖經公會 Hong Kong Bible Society. 蒙允許使用。"),
]

# 代理地址。一次最多取 40 节——NIV 那边一节一个上游请求，
# Workers 免费档单次最多 50 个子请求，整章（诗篇 119 有 176 节）会爆，所以按区间取。
PROXY = "https://chadao-bible.joshlabs.app"
MAX_SPAN = 40


def export_version(out_dir: str, db: str) -> int:
    src = os.path.join(ASKBIBLE, db)
    if not os.path.exists(src):
        print(f"  跳过 {out_dir}：找不到 {src}")
        return 0
    con = sqlite3.connect(f"file:{src}?mode=ro", uri=True)
    rows = con.execute(
        "select book_id, chapter, verse, text from verse order by book_id, chapter, verse"
    ).fetchall()
    books: dict[str, list[list[str]]] = {}
    for book, ch, _v, text in rows:
        chapters = books.setdefault(book, [])
        while len(chapters) < ch:
            chapters.append([])
        chapters[ch - 1].append(text)
    out = os.path.join(RES, out_dir)
    os.makedirs(out, exist_ok=True)
    for book, chapters in books.items():
        with open(os.path.join(out, f"{book}.json"), "w", encoding="utf-8") as f:
            json.dump({"chapters": chapters}, f, ensure_ascii=False, separators=(",", ":"))
    print(f"  {out_dir:12} {len(books):3} 卷 {len(rows):6} 节")
    return len(books)


HANT_POLYPHONE_FIXES = [
    ("僕倒", "仆倒"),
    ("前僕後繼", "前仆後繼"),
    ("隻是", "只是"),
    ("隻有", "只有"),
    ("隻顧", "只顧"),
    ("隻能", "只能"),
    ("隻要", "只要"),
    ("隻因", "只因"),
    ("隻見", "只見"),
    ("隻管", "只管"),
    ("隻怕", "只怕"),
    ("隻得", "只得"),
    ("隻好", "只好"),
    ("頭發", "頭髮"),
    ("白發", "白髮"),
    ("製度", "制度"),
    ("控製", "控制"),
    ("限製", "限制"),
    ("克製", "克制"),
    ("轄製", "轄制"),
    ("壓製", "壓制"),
    ("禁製", "禁制"),
    ("體製", "體制"),
    ("專製", "專制"),
    ("法製", "法制"),
    ("節製", "節制"),
    ("王後", "王后"),
    ("皇後", "皇后"),
    ("才乾", "才幹"),
    ("乾犯", "干犯"),
    ("相乾", "相干"),
    ("何乾", "何干"),
    ("無乾", "無干"),
    ("山穀", "山谷"),
    ("幽穀", "幽谷"),
    ("欣嫩子穀", "欣嫩子谷"),
    ("約沙法穀", "約沙法谷"),
    ("流淚穀", "流淚谷"),
    ("亞割穀", "亞割谷"),
    ("以實各穀", "以實各谷"),
    ("基順穀", "基順谷"),
    ("鬆樹", "松樹"),
    ("鬆木", "松木"),
    ("香柏鬆", "香柏松"),
    ("關繫", "關係"),
    ("錶面", "表面"),
    ("錶達", "表達"),
    ("錶現", "表現"),
    ("代錶", "代表"),
    ("哥林多后書", "哥林多後書"),
    ("帖撒羅尼迦后書", "帖撒羅尼迦後書"),
    ("提摩太后書", "提摩太後書"),
    ("彼得后書", "彼得後書"),
    ("林后", "林後"),
    ("帖后", "帖後"),
    ("提后", "提後"),
    ("彼后", "彼後"),
]


def fix_hant_polyphones(s: str) -> str:
    import re
    # 先保护量词「兩隻有/一隻有」不被当成副词「只有」改回「只」
    s = re.sub(r'([一二兩三四五六七八九十幾每單數])隻有', r'\1__ZHI_MEASURE__有', s)
    s = re.sub(r'(開|源|重|從|起|迎|帶|出|領|抬|低|回|轉)頭發(生|出|現|動|起|言|明)', r'\1__TOU_FA__\2', s)
    for bad, good in HANT_POLYPHONE_FIXES:
        s = s.replace(bad, good)
    s = s.replace("__ZHI_MEASURE__", "隻").replace("__TOU_FA__", "頭髮" if False else "頭發")
    # 在上述「開頭發生」复合词中，「發」是發現/發生的「發」（非毛髮的「髮」）：
    s = re.sub(r'(開|源|重|從|起|迎|帶|出|領|抬|低|回|轉)頭發(生|出|現|動|起|言|明)', r'\1頭發\2', s)
    # 「太後」除「提摩太後書」外皆为国母「太后」
    s = re.sub(r'(?<!提摩)太後(?!書)', '太后', s)
    return s


def convert_hant() -> None:
    """课程和方法论转繁体。只转字形（zh-hant），修正多音字，不换台湾用语。"""
    import subprocess
    zhconv_mod = None
    try:
        import zhconv as _zc
        zhconv_mod = _zc
    except ImportError:
        pass

    for src_name, dst_name in (("lessons", "lessons-hant"), ("method", "method-hant")):
        src, dst = os.path.join(RES, src_name), os.path.join(RES, dst_name)
        if not os.path.isdir(src):
            continue
        os.makedirs(dst, exist_ok=True)
        if zhconv_mod is not None:
            n = 0
            for name in sorted(os.listdir(src)):
                if not name.endswith(".json"):
                    continue
                with open(os.path.join(src, name), encoding="utf-8") as f:
                    text = f.read()
                out_txt = fix_hant_polyphones(zhconv_mod.convert(text, "zh-hant"))
                with open(os.path.join(dst, name), "w", encoding="utf-8") as f:
                    f.write(out_txt)
                n += 1
            print(f"  {dst_name:14} {n} 份 (zhconv)")
        else:
            # macOS 原生 ICU StringTransform("Hans-Hant") 零外部依赖批量转换 + 多音字精修
            swift_code = (
                'import Foundation\n'
                'let fm = FileManager.default\n'
                'let src = URL(fileURLWithPath: CommandLine.arguments[1])\n'
                'let dst = URL(fileURLWithPath: CommandLine.arguments[2])\n'
                'for f in (try fm.contentsOfDirectory(atPath: src.path)).sorted() where f.hasSuffix(".json") {\n'
                '  let s = try String(contentsOf: src.appendingPathComponent(f), encoding: .utf8)\n'
                '  let t = s.applyingTransform(StringTransform("Hans-Hant"), reverse: false) ?? s\n'
                '  try t.write(to: dst.appendingPathComponent(f), atomically: true, encoding: .utf8)\n'
                '}\n'
            )
            subprocess.run(["swift", "-e", swift_code, src, dst], check=True)
            n = 0
            for name in sorted(os.listdir(dst)):
                if not name.endswith(".json"):
                    continue
                fp = os.path.join(dst, name)
                with open(fp, encoding="utf-8") as f:
                    text = f.read()
                with open(fp, "w", encoding="utf-8") as f:
                    f.write(fix_hant_polyphones(text))
                n += 1
            print(f"  {dst_name:14} {n} 份 (macOS ICU Hans-Hant)")


def main() -> int:
    only_hant = "--hant" in sys.argv
    if not only_hant:
        print("经文版本：")
        for vid, db, _n, _l, _d, _a, path, export in VERSIONS:
            if not export:
                print(f"  {vid:6} 跳过导出（已打包在 {path}/，内容一致）")
                continue
            export_version(path, db)
        meta = [
            {"id": vid, "name": name, "lang": lang, "detail": detail,
             "audio": audio, "online": False, "path": path}
            for vid, _db, name, lang, detail, audio, path, _e in VERSIONS
        ] + [
            {"id": vid, "name": name, "lang": lang, "detail": detail,
             "audio": False, "online": True, "notice": notice}
            for vid, name, lang, detail, notice in ONLINE
        ]
        # ⚠️ 清单放在 Resources 根下，**不是 `bible/` 里**。
        # `bible/` 下是 cuvt / kjv 那 7.5M 经文，只走内容包、不进 IPA；
        # 而 Xcode 加单个文件会拍平到 bundle 根目录，留不住 `bible/` 这层路径。
        # 所以清单单独放根下，随包走；经文目录照旧只在内容包里。
        with open(os.path.join(RES, "versions.json"), "w", encoding="utf-8") as f:
            json.dump({"versions": meta, "proxy": PROXY, "maxSpan": MAX_SPAN},
                      f, ensure_ascii=False, indent=1)
        print(f"  清单 → versions.json（{len(meta)} 个版本）")
    print("繁体内容：")
    convert_hant()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
