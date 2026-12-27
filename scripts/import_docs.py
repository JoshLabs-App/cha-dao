#!/usr/bin/env python3
"""把 `docs/` 里的方法论文档编译成 App 能读的结构，供 App 内「方法」页显示。

输出：`ios/ChaDao/Resources/method/index.json` + 每篇一个 `<id>.json`。
每篇是一串块（block），App 侧一一对应地画：

    h1 h2 h3  标题（t + text）
    p         段落（t + text，行内的 **粗体** `代码` 交给 App 的 AttributedString 解析）
    li        无序列表项（text + level 缩进级）
    ol        有序列表项（text + num）
    quote     引用
    code      代码块（text 原样）
    table     表格（head: [列], rows: [[格]]）
    hr        分隔线

只收方法论那几篇（00–09），DECISIONS / HANDOFF / OPEN-ITEMS 这类开发文档不进 App。
重跑安全：输出目录先清后写。
"""
import json
import os
import re
import shutil

DOCS = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'docs')
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'ios/ChaDao/Resources/method')
# 只收这些：编号 00–09 的方法论正文
PICK = re.compile(r'^(0\d)-(.+)\.md$')


def parse(md: str) -> list[dict]:
    blocks: list[dict] = []
    lines = md.split('\n')
    i = 0
    para: list[str] = []

    def flush():
        nonlocal para
        if para:
            blocks.append({'t': 'p', 'text': ' '.join(x.strip() for x in para).strip()})
            para = []

    while i < len(lines):
        ln = lines[i]
        s = ln.strip()

        if not s:
            flush(); i += 1; continue

        if s.startswith('```'):
            flush()
            i += 1
            buf = []
            while i < len(lines) and not lines[i].strip().startswith('```'):
                buf.append(lines[i]); i += 1
            i += 1
            blocks.append({'t': 'code', 'text': '\n'.join(buf)})
            continue

        if re.fullmatch(r'-{3,}|\*{3,}|_{3,}', s):
            flush(); blocks.append({'t': 'hr'}); i += 1; continue

        m = re.match(r'^(#{1,6})\s+(.*)$', s)
        if m:
            flush()
            level = min(len(m.group(1)), 3)
            blocks.append({'t': f'h{level}', 'text': m.group(2).strip()})
            i += 1
            continue

        if s.startswith('|') and i + 1 < len(lines) and re.match(r'^\|[\s:|-]+\|$', lines[i + 1].strip()):
            flush()
            def cells(row: str) -> list[str]:
                return [c.strip() for c in row.strip().strip('|').split('|')]
            head = cells(s)
            i += 2
            rows = []
            while i < len(lines) and lines[i].strip().startswith('|'):
                rows.append(cells(lines[i])); i += 1
            blocks.append({'t': 'table', 'head': head, 'rows': rows})
            continue

        if s.startswith('>'):
            flush()
            buf = []
            while i < len(lines) and lines[i].strip().startswith('>'):
                buf.append(lines[i].strip().lstrip('>').strip()); i += 1
            blocks.append({'t': 'quote', 'text': ' '.join(buf)})
            continue

        m = re.match(r'^(\s*)[-*+]\s+(.*)$', ln)
        if m:
            flush()
            blocks.append({'t': 'li', 'text': m.group(2).strip(), 'level': len(m.group(1)) // 2})
            i += 1
            continue

        m = re.match(r'^(\s*)(\d+)[.)]\s+(.*)$', ln)
        if m:
            flush()
            blocks.append({'t': 'ol', 'text': m.group(3).strip(), 'num': int(m.group(2))})
            i += 1
            continue

        para.append(s)
        i += 1

    flush()
    return blocks


def main() -> int:
    shutil.rmtree(OUT, ignore_errors=True)
    os.makedirs(OUT, exist_ok=True)

    index = []
    for name in sorted(os.listdir(DOCS)):
        m = PICK.match(name)
        if not m:
            continue
        md = open(os.path.join(DOCS, name)).read()
        blocks = parse(md)
        # 第一个 h1 当标题，第一段当摘要
        title = next((b['text'] for b in blocks if b['t'] == 'h1'), m.group(2))
        summary = next((b['text'] for b in blocks if b['t'] == 'p'), '')
        doc_id = m.group(1)
        json.dump({'id': doc_id, 'title': title, 'summary': summary[:120], 'blocks': blocks},
                  open(os.path.join(OUT, f'{doc_id}.json'), 'w'), ensure_ascii=False)
        index.append({'id': doc_id, 'title': title, 'summary': summary[:120], 'blocks': len(blocks)})
        print(f'{doc_id}  {title}  {len(blocks)} 块')

    json.dump({'docs': index}, open(os.path.join(OUT, 'index.json'), 'w'), ensure_ascii=False)
    print(f'共 {len(index)} 篇 → {OUT}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
