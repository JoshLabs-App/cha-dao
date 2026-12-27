#!/usr/bin/env python3
"""一条命令把一课（或全部）出齐。

    python3 scripts/build.py series/约翰福音06   # 出这一课的三个版式，并更新目录、圣经
    python3 scripts/build.py                     # 全部重出
    python3 scripts/build.py --check             # 只校验，不生成

三个版式共用同一份 JSON：
    文档版 <系列>.html        备课／打印
    现场版 <系列>-现场版.html  带组，手机
    并排版 <系列>-并排版.html  宽屏，左圣经 / 中组长 / 右组员
"""
import importlib.util as _u, json, re, sys
from pathlib import Path

# 书卷代码 → (中文全名, 短名)
_BOOK = {
    "GEN": ("创世记", "创"), "EXO": ("出埃及记", "出"), "LEV": ("利未记", "利"),
    "NUM": ("民数记", "民"), "DEU": ("申命记", "申"), "JOS": ("约书亚记", "书"),
    "JDG": ("士师记", "士"), "RUT": ("路得记", "得"), "1SA": ("撒母耳记上", "撒上"),
    "2SA": ("撒母耳记下", "撒下"), "1KI": ("列王纪上", "王上"), "2KI": ("列王纪下", "王下"),
    "1CH": ("历代志上", "代上"), "2CH": ("历代志下", "代下"), "EZR": ("以斯拉记", "拉"),
    "NEH": ("尼希米记", "尼"), "EST": ("以斯帖记", "斯"), "JOB": ("约伯记", "伯"),
    "PSA": ("诗篇", "诗"), "PRO": ("箴言", "箴"), "ECC": ("传道书", "传"),
    "SNG": ("雅歌", "歌"), "ISA": ("以赛亚书", "赛"), "JER": ("耶利米书", "耶"),
    "LAM": ("耶利米哀歌", "哀"), "EZK": ("以西结书", "结"), "DAN": ("但以理书", "但"),
    "HOS": ("何西阿书", "何"), "JOL": ("约珥书", "珥"), "AMO": ("阿摩司书", "摩"),
    "OBA": ("俄巴底亚书", "俄"), "JON": ("约拿书", "拿"), "MIC": ("弥迦书", "弥"),
    "NAH": ("那鸿书", "鸿"), "HAB": ("哈巴谷书", "哈"), "ZEP": ("西番雅书", "番"),
    "HAG": ("哈该书", "该"), "ZEC": ("撒迦利亚书", "亚"), "MAL": ("玛拉基书", "玛"),
    "MAT": ("马太福音", "太"), "MRK": ("马可福音", "可"), "LUK": ("路加福音", "路"),
    "JHN": ("约翰福音", "约"), "ACT": ("使徒行传", "徒"), "ROM": ("罗马书", "罗"),
    "1CO": ("哥林多前书", "林前"), "2CO": ("哥林多后书", "林后"), "GAL": ("加拉太书", "加"),
    "EPH": ("以弗所书", "弗"), "PHP": ("腓立比书", "腓"), "COL": ("歌罗西书", "西"),
    "1TH": ("帖撒罗尼迦前书", "帖前"), "2TH": ("帖撒罗尼迦后书", "帖后"),
    "1TI": ("提摩太前书", "提前"), "2TI": ("提摩太后书", "提后"), "TIT": ("提多书", "多"),
    "PHM": ("腓利门书", "门"), "HEB": ("希伯来书", "来"), "JAS": ("雅各书", "雅"),
    "1PE": ("彼得前书", "彼前"), "2PE": ("彼得后书", "彼后"), "1JN": ("约翰一书", "约一"),
    "2JN": ("约翰二书", "约二"), "3JN": ("约翰三书", "约三"), "JUD": ("犹大书", "犹"),
    "REV": ("启示录", "启"),
}


def _augment_catalog(cat, root):
    """把已生成 HTML 但未登记在 catalog.json 里的章追加到目录。"""
    # 收集已登记的 series 名
    registered = {it.get("series") for g in cat["groups"] for it in g["items"] if it.get("series")}

    # 收集所有有 HTML 产出且未登记的章，按书卷分组
    auto: dict[str, list] = {}
    for sd in sorted((root / "series").iterdir()):
        if not (sd / "json" / "series.json").exists():
            continue
        if sd.name in registered:
            continue
        html = root / "web" / f"{sd.name}.html"
        if not html.exists():
            continue
        # 从目录名推断书卷代码和章号，例如 "创世记01" 或 "约翰福音07"
        m = re.match(r"([A-Za-z一-鿿]+?)(\d+)$", sd.name)
        if not m:
            continue
        # 找书卷代码
        book_cn, ch_str = m.group(1), m.group(2)
        book_code = next((k for k, v in _BOOK.items() if v[0] == book_cn), None)
        if not book_code:
            continue
        short = _BOOK[book_code][1]
        ch = int(ch_str)

        S = json.loads((sd / "json" / "series.json").read_text(encoding="utf-8"))
        n = len(S["lessons"])
        item = {
            "ref": f"{short} {ch}",
            "title": S.get("title", sd.name),
            "sub": S.get("subtitle") or S.get("bigIdea", "")[:50],
            "lessons": n,
            "doc": f"{sd.name}.html",
            "app": f"{sd.name}-现场版.html",
            "split": f"{sd.name}-并排版.html",
            "series": sd.name,
        }
        auto.setdefault(book_cn, []).append((ch, item))

    # 追加分组（按章号排序）
    cat = dict(cat)
    cat["groups"] = list(cat["groups"])
    for book_cn, entries in auto.items():
        entries.sort(key=lambda x: x[0])
        cat["groups"].append({"name": book_cn, "items": [e[1] for e in entries]})
    return cat

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))


def _load(name, file):
    sp = _u.spec_from_file_location(name, str(ROOT / "scripts" / file))
    m = _u.module_from_spec(sp); sp.loader.exec_module(m); return m


def check(sd):
    """出之前先自查——只查「站不站得住」，不查「够不够长、有几条」。

    时长是参考不是配额，解释题的条数由经文决定：有的章说得多，就让它长出来；
    有的章本来就短，不要硬凑。所以这里不比对分钟数，也不规定题数。
    """
    jd = Path(sd) / "json"
    S = json.loads((jd / "series.json").read_text(encoding="utf-8"))
    bad = []
    for f in S["lessons"]:
        L = json.loads((jd / f).read_text(encoding="utf-8"))
        tag = f'{Path(sd).name}/{f}'
        for k in ("id", "passage", "bigIdea", "objectives", "flow"):
            if not L.get(k): bad.append(f"{tag}: 缺 {k}")
        if not L["passage"].get("boundaryChecked"):
            bad.append(f"{tag}: passage.boundaryChecked 未确认")
        for s in L["flow"]:
            for q in s.get("questions", []):
                if q["level"] == "解释" and not q.get("textualBasis"):
                    bad.append(f"{tag}: 解释题没有依据——「{q['text'][:24]}…」")
                # 参考思路要能拿经文核对（2026-09-25 Josh：资料可能有错，要自己对照圣经）。
                # 应用题落在自己身上，不强求一节经文。旧的 48 条已补齐，从此拦构建。
                if (s["kind"] in ("观察", "神学综合") and q.get("expectedAnswer")
                        and not q.get("textualBasis")):
                    bad.append(f"{tag}: {s['kind']}题的参考思路没有出处——「{q['text'][:24]}…」")
        for fc in L.get("factChecks", []):
            if not fc.get("evidence"):
                bad.append(f"{tag}: 核查项没有证据——「{fc['claim'][:24]}…」")
        for k in ("观察", "解释", "神学综合", "应用"):
            if not any(s["kind"] == k and s.get("questions") for s in L["flow"]):
                bad.append(f"{tag}: 没有{k}题——归纳法四层缺一层")
    return S, bad


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    only_check = "--check" in sys.argv
    dirs = [ROOT / a for a in args] if args else sorted(
        p for p in (ROOT / "series").iterdir() if (p / "json" / "series.json").exists())

    BW, BF, BS = (_load("bw", "build-web.py"), _load("bf", "build-flow.py"),
                  _load("bs", "build-split.py"))
    BI, BB = _load("bi", "build-index.py"), _load("bb", "build-bible.py")
    BD = _load("bd", "build-bundle.py")

    fail = 0
    for sd in dirs:
        S, bad = check(sd)
        n = len(S["lessons"])
        if bad:
            fail += 1
            print(f"✗ {sd.name}"); [print("   " + b) for b in bad]
            continue
        info = []
        for f in S["lessons"]:
            L = json.loads((Path(sd) / "json" / f).read_text(encoding="utf-8"))
            cnt = {k: sum(len(s.get("questions", [])) for s in L["flow"] if s["kind"] == k)
                   for k in ("观察", "解释", "神学综合", "应用")}
            info.append("".join(f"{k}{v} " for k, v in cnt.items()).strip())
        tail = "；".join(info)
        if only_check:
            print(f"✓ {sd.name}（{n} 课）  {tail}"); continue
        w = ROOT / "web"
        BW.build(sd, w / f"{sd.name}.html")
        BF.build(sd, w / f"{sd.name}-现场版.html")
        BS.build(sd, w / f"{sd.name}-并排版.html")
        print(f"✓ {sd.name}（{n} 课）三个版式已出  {tail}")

    if only_check:
        return sys.exit(1 if fail else 0)
    cat = json.loads((ROOT / "catalog.json").read_text(encoding="utf-8"))
    cat = _augment_catalog(cat, ROOT)
    # 把增强后的 catalog 注入到其他模块，让圣经页和并排版也能看到全部 71 章
    BB.CAT = BS.CAT = cat
    BI.build(cat, ROOT / "web" / "目录.html")
    BB.main()
    BD.build(ROOT / "web" / "离线本.html")   # 单文件母版：改样式只发这一个
    if fail: sys.exit(1)


if __name__ == "__main__":
    main()
