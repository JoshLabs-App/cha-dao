#!/usr/bin/env python3
"""从 01AskBible 取两样东西进「查到」App 的资源目录：

1. **英文 WEB 译本**（World English Bible，公共领域）→ `ios/ChaDao/Resources/web/<BOOK>.json`
   格式和现有的和合本一致（`{id, name, chapters: [[节...]]}`），App 侧同一套解码器。
2. **分段小标题**（USFM 的 `\\s` 标记，中英双语）→ `ios/ChaDao/Resources/headings.json`
   形如 `{"GEN": {"32": [{"v": 1, "zh": "雅各准备见以扫", "en": "..."}]}}`。

源数据在 AskBible 里，别再去网上下：
  - `data/bible/sqlite/web-en.sqlite`（表 verse: book_id, chapter, verse, text）
  - `data/bible/open-usfm-chapter-segments.zh.json`（heading 段带 title / titleZh）

重跑安全：整个输出目录先清后写。
"""
import json
import os
import sqlite3
import sys

ASK = '/Users/you/Desktop/APP/01AskBible/data/bible'
RES = '/Users/you/Desktop/APP/01查经/ios/ChaDao/Resources'
BOOKS = os.path.join(RES, 'cuv', '_books.json')


def main() -> int:
    books = json.load(open(BOOKS))['books']
    by_id = {b['id']: b for b in books}

    # ---------- 1. 英文 WEB ----------
    db = os.path.join(ASK, 'sqlite', 'web-en.sqlite')
    if not os.path.exists(db):
        print(f'找不到 {db}', file=sys.stderr)
        return 1
    con = sqlite3.connect(db)
    out_dir = os.path.join(RES, 'web')
    os.makedirs(out_dir, exist_ok=True)

    missing, written = [], 0
    for bid, b in by_id.items():
        rows = con.execute(
            'select chapter, verse, text from verse where book_id=? order by chapter, verse', (bid,)
        ).fetchall()
        if not rows:
            missing.append(bid)
            continue
        chapters: list[list[str]] = []
        for ch, v, t in rows:
            while len(chapters) < ch:
                chapters.append([])
            col = chapters[ch - 1]
            while len(col) < v:
                col.append('')
            col[v - 1] = t
        json.dump({'id': bid, 'name': b['name'], 'chapters': chapters},
                  open(os.path.join(out_dir, f'{bid}.json'), 'w'), ensure_ascii=False)
        written += 1
    con.close()
    print(f'英文 WEB：写了 {written} 卷' + (f'，缺 {missing}' if missing else ''))

    # ---------- 2. 分段小标题（WEB 优先，story t1 补齐）----------
    seg = json.load(open(os.path.join(ASK, 'open-usfm-chapter-segments.zh.json')))['books']
    story = json.load(open(os.path.join(ASK, 'open-usfm-chapter-segments.story.t1.zh.json')))['books']

    def pick(blocks, with_en):
        hs = []
        for blk in blocks:
            if blk.get('type') != 'heading':
                continue
            zh = (blk.get('titleZh') or '').strip()
            en = (blk.get('title') or '').strip() if with_en else ''
            if not zh and not en:
                continue
            hs.append({'v': blk.get('verseStart') or 1, 'zh': zh or en, 'en': en})
        return hs

    headings: dict[str, dict[str, list]] = {}
    total = web_ch = story_ch = 0
    for bid, b in by_id.items():
        for ch in range(1, b['chapters'] + 1):
            key = str(ch)
            hs = pick(seg.get(bid, {}).get(key, []), with_en=True)
            if hs:
                web_ch += 1
            else:
                hs = pick(story.get(bid, {}).get(key, []), with_en=False)
                if hs:
                    story_ch += 1
            if hs:
                headings.setdefault(bid, {})[key] = hs
                total += len(hs)
    json.dump(headings, open(os.path.join(RES, 'headings.json'), 'w'), ensure_ascii=False)
    print(f'分段小标题：{total} 条；WEB 覆盖 {web_ch} 章，story 补 {story_ch} 章，合计 {web_ch + story_ch} 章')

    # ---------- 3. 段落边界 ----------
    paras: dict[str, dict[str, list]] = {}
    pch = 0
    for bid, chapters in seg.items():
        if bid not in by_id:
            continue
        for ch, blocks in chapters.items():
            out = []
            for blk in blocks:
                if blk.get('type') in ('heading', 'break'):
                    continue
                v = blk.get('verseStart')
                if v is None:
                    continue           # 同一段的后续行，不另起段
                k = (blk.get('marker') or 'p')
                if out and out[-1]['v'] == v:
                    continue           # 同一节重复起段（标题后紧跟段落）只留一条
                out.append({'v': v, 'k': k})
            if out:
                paras.setdefault(bid, {})[str(ch)] = out
                pch += 1
    json.dump(paras, open(os.path.join(RES, 'paragraphs.json'), 'w'), ensure_ascii=False)
    print(f'段落边界：覆盖 {pch} 章')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
