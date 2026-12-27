#!/usr/bin/env python3
"""把和合本（简体，1919，公有领域）从 askbible.me 取下来，存成本地 JSON。
只需跑一次；跑完 data/cuv/ 就是离线的唯一数据源，网页生成不再联网。"""
import json, os, sys, time, urllib.request, urllib.error

API = "https://askbible.me/api/read/chapter?translationId=cuv-simp&bookId={b}&chapter={c}"
OUT = os.path.join(os.path.dirname(__file__), "..", "data", "cuv")

# 66 卷：USFM 代号、中文名、章数、分组
BOOKS = [
 ("GEN","创世记",50,"摩西五经"),("EXO","出埃及记",40,"摩西五经"),("LEV","利未记",27,"摩西五经"),
 ("NUM","民数记",36,"摩西五经"),("DEU","申命记",34,"摩西五经"),
 ("JOS","约书亚记",24,"历史书"),("JDG","士师记",21,"历史书"),("RUT","路得记",4,"历史书"),
 ("1SA","撒母耳记上",31,"历史书"),("2SA","撒母耳记下",24,"历史书"),("1KI","列王纪上",22,"历史书"),
 ("2KI","列王纪下",25,"历史书"),("1CH","历代志上",29,"历史书"),("2CH","历代志下",36,"历史书"),
 ("EZR","以斯拉记",10,"历史书"),("NEH","尼希米记",13,"历史书"),("EST","以斯帖记",10,"历史书"),
 ("JOB","约伯记",42,"诗歌智慧"),("PSA","诗篇",150,"诗歌智慧"),("PRO","箴言",31,"诗歌智慧"),
 ("ECC","传道书",12,"诗歌智慧"),("SNG","雅歌",8,"诗歌智慧"),
 ("ISA","以赛亚书",66,"大先知书"),("JER","耶利米书",52,"大先知书"),("LAM","耶利米哀歌",5,"大先知书"),
 ("EZK","以西结书",48,"大先知书"),("DAN","但以理书",12,"大先知书"),
 ("HOS","何西阿书",14,"小先知书"),("JOL","约珥书",3,"小先知书"),("AMO","阿摩司书",9,"小先知书"),
 ("OBA","俄巴底亚书",1,"小先知书"),("JON","约拿书",4,"小先知书"),("MIC","弥迦书",7,"小先知书"),
 ("NAM","那鸿书",3,"小先知书"),("HAB","哈巴谷书",3,"小先知书"),("ZEP","西番雅书",3,"小先知书"),
 ("HAG","哈该书",2,"小先知书"),("ZEC","撒迦利亚书",14,"小先知书"),("MAL","玛拉基书",4,"小先知书"),
 ("MAT","马太福音",28,"四福音"),("MRK","马可福音",16,"四福音"),("LUK","路加福音",24,"四福音"),
 ("JHN","约翰福音",21,"四福音"),("ACT","使徒行传",28,"历史"),
 ("ROM","罗马书",16,"保罗书信"),("1CO","哥林多前书",16,"保罗书信"),("2CO","哥林多后书",13,"保罗书信"),
 ("GAL","加拉太书",6,"保罗书信"),("EPH","以弗所书",6,"保罗书信"),("PHP","腓立比书",4,"保罗书信"),
 ("COL","歌罗西书",4,"保罗书信"),("1TH","帖撒罗尼迦前书",5,"保罗书信"),("2TH","帖撒罗尼迦后书",3,"保罗书信"),
 ("1TI","提摩太前书",6,"保罗书信"),("2TI","提摩太后书",4,"保罗书信"),("TIT","提多书",3,"保罗书信"),
 ("PHM","腓利门书",1,"保罗书信"),
 ("HEB","希伯来书",13,"普通书信"),("JAS","雅各书",5,"普通书信"),("1PE","彼得前书",5,"普通书信"),
 ("2PE","彼得后书",3,"普通书信"),("1JN","约翰一书",5,"普通书信"),("2JN","约翰二书",1,"普通书信"),
 ("3JN","约翰三书",1,"普通书信"),("JUD","犹大书",1,"普通书信"),("REV","启示录",22,"预言书"),
]
OT = 39

def get(url, tries=4):
    for i in range(tries):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 (bible-study offline cache)"})
            with urllib.request.urlopen(req, timeout=25) as r:
                return json.loads(r.read().decode("utf-8"))
        except Exception as e:
            if i == tries - 1: raise
            time.sleep(1.5 * (i + 1))

def main():
    os.makedirs(OUT, exist_ok=True)
    only = sys.argv[1:] or None
    meta = {"translation": "和合本（简体）", "source": "askbible.me /api/read/chapter (cuv-simp)",
            "books": [{"id": b, "name": n, "chapters": c, "group": g,
                       "testament": "旧约" if i < OT else "新约"}
                      for i, (b, n, c, g) in enumerate(BOOKS)]}
    json.dump(meta, open(os.path.join(OUT, "_books.json"), "w", encoding="utf-8"),
              ensure_ascii=False, indent=1)
    for bid, name, nch, _ in BOOKS:
        if only and bid not in only: continue
        path = os.path.join(OUT, bid + ".json")
        if os.path.exists(path):
            d = json.load(open(path, encoding="utf-8"))
            if len(d.get("chapters", [])) == nch:
                print(f"  {bid} {name} 已有，跳过"); continue
        chs = []
        for c in range(1, nch + 1):
            d = get(API.format(b=bid, c=c))
            if not d.get("ok"): raise SystemExit(f"{bid} {c} 失败: {d}")
            v = d["data"]["verses"]
            if d["data"]["bookName"] != name:
                print(f"  ! {bid} 书名对不上: 本地「{name}」远端「{d['data']['bookName']}」")
            chs.append([x["text"] for x in v])
            time.sleep(0.12)
        json.dump({"id": bid, "name": name, "chapters": chs},
                  open(path, "w", encoding="utf-8"), ensure_ascii=False, separators=(",", ":"))
        print(f"  {bid} {name} {nch} 章 / {sum(len(x) for x in chs)} 节")

if __name__ == "__main__":
    main()
