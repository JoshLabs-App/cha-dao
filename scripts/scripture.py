#!/usr/bin/env python3
"""经文出处：识别正文里的「约 6:35」「创 34:1–35:15」，取和合本经文，做成可点的链接。

数据来自 data/cuv/（scripts/fetch-cuv.py 抓一次就够，之后完全离线）。
"""
import json, re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CUV = ROOT / "data" / "cuv"

_books = json.loads((CUV / "_books.json").read_text(encoding="utf-8"))["books"]
BOOKS = {b["id"]: b for b in _books}
ORDER = [b["id"] for b in _books]

# 单字简称粘在中文词尾时的假阳性：「大约 6:30」不是约翰福音，「指出 27:3」不是出埃及记
NOT_REF = {"大约", "隐约", "简约", "节约", "制约", "契约", "盟约", "立约", "守约", "毁约",
           "条约", "合约", "预约", "婚约", "新约", "旧约", "和约", "邀约", "特约", "违约",
           "续约", "不太", "犹太", "太太", "亚太", "原来", "本来", "以来", "从来", "向来",
           "后来", "将来", "未来", "外来", "带来", "引来", "醒来", "起来", "出来", "回来",
           "下来", "上来", "进来", "过来", "生来", "往来", "再来", "重来", "许多", "很多",
           "更多", "大多", "过多", "增加", "附加", "读书", "看书", "全书", "本书", "该书",
           "成书", "文书", "家书", "休书", "人民", "国民", "居民", "博士", "战士", "护士",
           "指出", "说出", "找出", "列出", "圈出", "引出", "看出", "标出", "读出", "补出",
           "带出", "显出", "露出", "生出", "活出", "走出", "救出", "逃出", "逐出", "认出",
           "发出", "呼出", "倒出", "拿出", "提出", "给出", "写出", "留出", "超出", "多出",
           "突出", "冒出", "交出", "献出", "派出", "选出", "伸出", "吐出", "分出", "背出",
           "抽出", "画出", "数出", "开出", "点出", "总结", "约伯", "撒但", "以利", "摩西",
           "保罗", "撒拉", "赛亚"}

# 单字书名紧跟在汉字后面时，只允许这些明确引介单字（如「参罗 8:28」「与诗 23:1」「看诗 110:1」）
ALLOWED_SINGLE_PREFIX = set("参见读引如与和同及或即在从自按据照对向由把将比连于到归回看应的是用")

# 简称 → USFM 代号。单字简称（如「可」「来」「多」）风险大，只在写成 6:35 的形式时才认。
ABBR = {
 "创":"GEN","出":"EXO","利":"LEV","民":"NUM","申":"DEU","书":"JOS","士":"JDG","得":"RUT",
 "撒上":"1SA","撒下":"2SA","王上":"1KI","王下":"2KI","代上":"1CH","代下":"2CH",
 "拉":"EZR","尼":"NEH","斯":"EST","伯":"JOB","诗":"PSA","箴":"PRO","传":"ECC","歌":"SNG",
 "赛":"ISA","耶":"JER","哀":"LAM","结":"EZK","但":"DAN","何":"HOS","珥":"JOL","摩":"AMO",
 "俄":"OBA","拿":"JON","弥":"MIC","鸿":"NAM","哈":"HAB","番":"ZEP","该":"HAG","亚":"ZEC","玛":"MAL",
 "太":"MAT","可":"MRK","路":"LUK","约":"JHN","徒":"ACT","罗":"ROM",
 "林前":"1CO","林后":"2CO","加":"GAL","弗":"EPH","腓":"PHP","西":"COL",
 "帖前":"1TH","帖后":"2TH","提前":"1TI","提后":"2TI","多":"TIT","门":"PHM",
 "来":"HEB","雅":"JAS","彼前":"1PE","彼后":"2PE",
 "约壹":"1JN","约贰":"2JN","约叁":"3JN","约一":"1JN","约二":"2JN","约三":"3JN",
 "犹":"JUD","启":"REV",
}
# 每卷的标准简称：光写「33:11」时，页面上补成「创 33:11」
SHORT = {}
FULL = {b["name"]: b["id"] for b in _books}
FULL.update({
    "创世纪": "GEN", "诗篇": "PSA", "雅歌": "SNG", "哀歌": "LAM",
    "约翰一书": "1JN", "约翰二书": "2JN", "约翰三书": "3JN",
    "马太": "MAT", "马可": "MRK", "路加": "LUK", "罗马": "ROM",
    "希伯来": "HEB",
})
MULTI = {k: v for k, v in ABBR.items() if len(k) > 1}          # 撒上、林前……可以只写章
NAMES = dict(FULL); NAMES.update(ABBR)

for _k, _v in ABBR.items():
    SHORT.setdefault(_v, _k)

_alt = "|".join(sorted((re.escape(k) for k in NAMES), key=len, reverse=True))
_num = r"\d{1,3}"
_span = rf"{_num}\s*[:：]\s*{_num}(?:\s*[-–—~]\s*(?:{_num}\s*[:：]\s*)?{_num})?"
_chap = rf"{_num}(?:\s*[-–—~]\s*{_num})?\s*章"
REF = re.compile(rf"(?P<bk>{_alt})\s*(?P<body>{_span}|{_chap}|{_num}(?=\s*[，。、；：)）」』\s]|$))")
BARE = re.compile(rf"(?<![\d:：.-])(?P<body>{_span})")

_cache = {}
def chapters(bid):
    if bid not in _cache:
        p = CUV / f"{bid}.json"
        _cache[bid] = json.loads(p.read_text(encoding="utf-8"))["chapters"] if p.exists() else []
    return _cache[bid]


def _parse(bid, body):
    """把 '6:35-40' / '34:1–35:15' / '6' / '34 章' 变成 (c1,v1,c2,v2)，v 为 0 表示整章。"""
    body = re.sub(r"\\s+", "", body).replace("：", ":").replace("章", "")
    seg = re.split(r"[-\u2013\u2014~]", body, maxsplit=1)
    a, b = seg[0], (seg[1] if len(seg) > 1 else "")
    def cv(s):
        if ":" in s:
            c, v = s.split(":", 1); return int(c), int(v)
        return int(s), 0
    c1, v1 = cv(a)
    if not b: return c1, v1, c1, v1
    if ":" in b: c2, v2 = cv(b)
    elif v1:     c2, v2 = c1, int(b)          # 6:35-40
    else:        c2, v2 = int(b), 0           # 34-35 章
    return c1, v1, c2, v2


def key(bid, c1, v1, c2, v2):
    if (c1, v1) == (c2, v2):
        return f"{bid}.{c1}" + (f".{v1}" if v1 else "")
    if not v1 and not v2:
        return f"{bid}.{c1}-{c2}"
    return f"{bid}.{c1}.{v1}-" + (f"{c2}.{v2}" if c2 != c1 else str(v2))


MERGED_VERSE_RE = re.compile(r"^[\s]*(?:[并並併][于於]上[节節][。.]?|[（(][见見]上[节節][）)][。.]?)[\s]*$")


def verses(bid, c1, v1, c2, v2, cap=16):
    """返回 [(章, 节标, 经文), ...]；自动折叠「并于上节」并向前回溯；truncated 表示还有更多。"""
    ch = chapters(bid)
    if not ch: return [], False
    items = []
    for c in range(c1, min(c2, len(ch)) + 1):
        vs = ch[c - 1]
        lo = v1 if (c == c1 and v1) else 1
        hi = v2 if (c == c2 and v2) else len(vs)
        lo, hi = max(lo, 1), min(hi, len(vs))
        while lo > 1 and MERGED_VERSE_RE.match(vs[lo - 1]):
            lo -= 1
        for v in range(lo, hi + 1):
            txt = vs[v - 1]
            if MERGED_VERSE_RE.match(txt) and items and items[-1]["c"] == c:
                items[-1]["end"] = v
                continue
            items.append({"c": c, "start": v, "end": v, "text": txt})
            if len(items) > cap:
                out = [(it["c"], f"{it['start']}-{it['end']}" if it["end"] > it["start"] else it["start"], it["text"]) for it in items[:cap]]
                return out, True
        if items and items[-1]["c"] == c:
            nxt = hi + 1
            while nxt <= len(vs) and MERGED_VERSE_RE.match(vs[nxt - 1]):
                items[-1]["end"] = nxt
                nxt += 1
    out = [(it["c"], f"{it['start']}-{it['end']}" if it["end"] > it["start"] else it["start"], it["text"]) for it in items]
    return out, False


def linkify(fragment, default_book=None, seen=None, only_chapters=None):
    """在一段纯文本里把出处包成 <a class="rf" data-r="...">。fragment 必须已转义。"""
    def emit(m, bid, body, label):
        try: c1, v1, c2, v2 = _parse(bid, body)
        except Exception: return label
        ch = chapters(bid)
        # 章节必须真的存在，否则不认——这一条挡掉「但 34:30」里当连词用的「但」
        if not ch or not (1 <= c1 <= len(ch) and 1 <= c2 <= len(ch)): return label
        if v1 and v1 > len(ch[c1 - 1]): return label
        if v2 and v2 > len(ch[c2 - 1]): return label
        k = key(bid, c1, v1, c2, v2)
        if seen is not None: seen[k] = (bid, c1, v1, c2, v2)
        return f'<a class="rf" href="#" data-r="{k}">{label}</a>'

    def r1(m):
        bk, body = m.group("bk"), m.group("body")
        if len(bk) == 1 and m.start() > 0:
            prev = fragment[m.start() - 1]
            if prev + bk in NOT_REF:
                return m.group(0)
            if "\u4e00" <= prev <= "\u9fff" and prev not in ALLOWED_SINGLE_PREFIX:
                return m.group(0)
        bid = NAMES[bk]
        # 单字简称只认「6:35」这种带冒号的，免得把「可 3 人一组」当成马可福音
        if len(bk) == 1 and bk not in FULL and not re.search(r"[:：]|章", body):
            return m.group(0)
        return emit(m, bid, body, m.group(0))

    out = REF.sub(r1, fragment)
    if default_book:
        def r2(m):
            body = m.group("body")
            # 光写「6:26」只在本课经文所在的章里认，免得把「出 16:4、16:20」的后一半算成约翰福音
            if only_chapters is not None:
                try: c1 = int(re.split(r"[:：]", body.strip())[0])
                except Exception: return m.group(0)
                if c1 not in only_chapters: return m.group(0)
            # 出处一律写全：33:11 显示成「创 33:11」
            lab = (SHORT.get(default_book, "") + " " + m.group(0)).strip()
            return emit(m, default_book, body, lab)
        # 已经变成链接的部分不要再动
        parts = re.split(r"(<a class=\"rf\".*?</a>)", out)
        for i in range(0, len(parts), 2):
            parts[i] = BARE.sub(r2, parts[i])
        out = "".join(parts)
    return out


SKIP = re.compile(r"<(script|style)\b.*?</\1>", re.S | re.I)

def linkify_html(doc, default_book=None, seen=None, only_chapters=None):
    """只处理标签之间的文字，属性和脚本不碰。"""
    def walk(s):
        parts = re.split(r"(<[^>]*>)", s)
        inside = 0          # 已经是出处链接的部分不再处理，免得套娃
        for i, part in enumerate(parts):
            if i % 2:
                if re.match(r'<a\b[^>]*class="rf"', part): inside += 1
                elif inside and part.startswith("</a"): inside -= 1
            elif part and not inside:
                parts[i] = linkify(part, default_book, seen, only_chapters)
        return "".join(parts)
    out, last = [], 0
    for m in SKIP.finditer(doc):
        out.append(walk(doc[last:m.start()])); out.append(m.group(0)); last = m.end()
    out.append(walk(doc[last:]))
    return "".join(out)


def span_chapters(passage):
    """本课经文覆盖的章号，给「光写节号」的出处用。"""
    return set(range(passage["start"]["chapter"], passage["end"]["chapter"] + 1))


def payload(seen, cap=16):
    """seen → {key: {"t": "约翰福音 6:35", "v": [[章,节,经文],...], "m": 是否截断}}"""
    d = {}
    for k, (bid, c1, v1, c2, v2) in seen.items():
        vs, more = verses(bid, c1, v1, c2, v2, cap)
        if not vs: continue
        name = BOOKS[bid]["name"]
        if not v1 and not v2:
            t = f"{name} {c1}" + (f"–{c2}" if c2 != c1 else "") + " 章"
        else:
            t = f"{name} {c1}:{v1}"
            if (c1, v1) != (c2, v2):
                t += "–" + (f"{c2}:{v2}" if c2 != c1 else str(v2))
        d[k] = {"t": t, "v": [[c, v, x] for c, v, x in vs], "m": more}
    return d
