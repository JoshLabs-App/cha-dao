#!/usr/bin/env python3
"""把 01AskBible 的和合本整章朗读逐节时间轴导进 App。

来源：`01AskBible/public/verse-timings/cuv-v20/<BOOK>-<章>.json`
（和 FHL 闫大卫 `media.fhl.net/unvdavid` 的录音对齐，1189 章全有）

输出：`ios/ChaDao/Resources/timings.json`
      {"MRK-1": [4.88, 9.8, 19.58, ..., 结束秒]}   ← n 节就是 n+1 个数

只存每节的起点 + 整章末尾，靠的是「上一节的 end 就是下一节的 start」——
导入时会验证这一点，不成立的章会打出来。重跑安全。
"""
import json
import os

SRC = '/Users/you/Desktop/APP/01AskBible/public/verse-timings/cuv-v20'
OUT = '/Users/you/Desktop/APP/01查经/ios/ChaDao/Resources/timings.json'


def main() -> int:
    out: dict[str, list[float]] = {}
    gaps = 0
    for name in sorted(os.listdir(SRC)):
        if not name.endswith('.json'):
            continue
        rows = json.load(open(os.path.join(SRC, name)))
        rows = [r for r in rows if isinstance(r.get('verse'), int)]
        rows.sort(key=lambda r: r['verse'])
        if not rows:
            continue
        # 节号必须是 1..n 连续的，否则按下标取节会错位
        if [r['verse'] for r in rows] != list(range(1, len(rows) + 1)):
            print(f'跳过 {name}：节号不连续')
            continue
        for a, b in zip(rows, rows[1:]):
            if abs(float(a['end']) - float(b['start'])) > 0.35:
                gaps += 1
                break
        out[name[:-5]] = [round(float(r['start']), 2) for r in rows] + [round(float(rows[-1]['end']), 2)]

    json.dump(out, open(OUT, 'w'), ensure_ascii=False, separators=(',', ':'))
    size = os.path.getsize(OUT) / 1024
    print(f'{len(out)} 章 → {OUT}（{size:.0f} KB）；节与节之间有空隙的章：{gaps}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
