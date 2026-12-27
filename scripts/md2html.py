#!/usr/bin/env python3
"""把本项目的 Markdown 合并成一份可打印的 HTML（供 textutil→docx / cupsfilter→pdf 使用）。

只支持本项目实际用到的 Markdown 子集：ATX 标题、表格、有序/无序列表、
任务列表、引用块、围栏代码块、水平线、行内 **粗体** `代码` [链接](x)。
"""
import html
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

FILES = [
    ("README.md", "小组查经方法论框架"),
    ("docs/00-设计原则.md", None),
    ("docs/01-带领手册.md", None),
    ("docs/02-备课流程.md", None),
    ("docs/03-提问库.md", None),
    ("docs/04-文体解经指南.md", None),
    ("docs/05-常见偏差与纠正.md", None),
    ("docs/06-评估与成长.md", None),
    ("templates/备课工作表.md", None),
    ("templates/查经讲义模板.md", None),
    ("templates/组员预习卡.md", None),
    ("series/约翰福音05/00-分段计划.md", None),
    ("series/约翰福音05/01-约5.1-18-备课讲义.md", None),
    ("series/约翰福音05/02-约5.19-30-备课讲义.md", None),
    ("series/约翰福音05/03-约5.31-47-备课讲义.md", None),
    ("series/约翰福音05/handouts/01-组员讲义.md", None),
    ("series/约翰福音05/handouts/02-组员讲义.md", None),
    ("series/约翰福音05/handouts/03-组员讲义.md", None),
]

CSS = """
@page { size: A4; margin: 20mm 18mm; }
body { font-family: "PingFang SC", "STHeiti", "Songti SC", "Hiragino Sans GB", sans-serif;
       font-size: 10.5pt; line-height: 1.75; color: #1a1a1a; max-width: 46em; margin: 0 auto; }
h1 { font-size: 19pt; border-bottom: 2px solid #333; padding-bottom: 6px; margin-top: 2.2em; page-break-before: always; }
h1:first-of-type { page-break-before: avoid; margin-top: 0; }
h2 { font-size: 14.5pt; margin-top: 1.8em; border-left: 4px solid #555; padding-left: 10px; }
h3 { font-size: 12pt; margin-top: 1.5em; color: #222; }
h4 { font-size: 11pt; margin-top: 1.2em; color: #444; }
p { margin: 0.7em 0; }
table { border-collapse: collapse; width: 100%; margin: 1em 0; font-size: 9.5pt; page-break-inside: avoid; }
th, td { border: 1px solid #999; padding: 6px 9px; text-align: left; vertical-align: top; }
th { background: #ececec; font-weight: bold; }
blockquote { border-left: 3px solid #888; margin: 1em 0; padding: 0.4em 0 0.4em 14px;
             background: #f6f6f6; color: #333; }
blockquote p { margin: 0.35em 0; }
pre { background: #f2f2f2; border: 1px solid #ddd; padding: 10px 12px; font-size: 9pt;
      font-family: "SF Mono", Menlo, monospace; line-height: 1.5; overflow-x: auto;
      page-break-inside: avoid; white-space: pre-wrap; }
code { background: #f0f0f0; padding: 1px 4px; font-family: "SF Mono", Menlo, monospace; font-size: 0.92em; }
pre code { background: none; padding: 0; }
ul, ol { margin: 0.6em 0; padding-left: 1.6em; }
li { margin: 0.3em 0; }
hr { border: none; border-top: 1px solid #ccc; margin: 1.8em 0; }
a { color: #1a1a1a; text-decoration: none; }
strong { font-weight: 700; }
.toc { background: #f7f7f7; border: 1px solid #ddd; padding: 12px 20px; margin: 1.5em 0; }
"""

INLINE = [
    (re.compile(r"`([^`]+)`"), lambda m: f"<code>{html.escape(m.group(1))}</code>"),
    (re.compile(r"\*\*([^*]+)\*\*"), lambda m: f"<strong>{m.group(1)}</strong>"),
    (re.compile(r"\[([^\]]+)\]\(([^)]+)\)"), lambda m: f"<a href=\"{html.escape(m.group(2))}\">{m.group(1)}</a>"),
]


def inline(text):
    # 先转义，再还原受支持的行内标记
    out = html.escape(text)
    out = out.replace("&quot;", '"')
    for pat, repl in INLINE:
        out = pat.sub(repl, out)
    return out


def convert(md):
    lines = md.split("\n")
    out, i, n = [], 0, len(lines)
    list_stack = []  # 'ul' / 'ol'

    def close_lists():
        while list_stack:
            out.append(f"</{list_stack.pop()}>")

    while i < n:
        line = lines[i]

        # 围栏代码块
        if line.startswith("```"):
            close_lists()
            i += 1
            buf = []
            while i < n and not lines[i].startswith("```"):
                buf.append(html.escape(lines[i]))
                i += 1
            i += 1
            out.append("<pre><code>" + "\n".join(buf) + "</code></pre>")
            continue

        # 表格：当前行含 | 且下一行是分隔行
        if "|" in line and i + 1 < n and re.match(r"^\s*\|?[\s:|-]+\|[\s:|-]*$", lines[i + 1]):
            close_lists()
            def cells(row):
                return [c.strip() for c in row.strip().strip("|").split("|")]
            head = cells(line)
            i += 2
            out.append("<table><thead><tr>" + "".join(f"<th>{inline(c)}</th>" for c in head) + "</tr></thead><tbody>")
            while i < n and "|" in lines[i] and lines[i].strip():
                out.append("<tr>" + "".join(f"<td>{inline(c)}</td>" for c in cells(lines[i])) + "</tr>")
                i += 1
            out.append("</tbody></table>")
            continue

        # 标题
        m = re.match(r"^(#{1,6})\s+(.*)$", line)
        if m:
            close_lists()
            lvl = len(m.group(1))
            out.append(f"<h{lvl}>{inline(m.group(2))}</h{lvl}>")
            i += 1
            continue

        # 水平线
        if re.match(r"^\s*(-{3,}|\*{3,})\s*$", line):
            close_lists()
            out.append("<hr>")
            i += 1
            continue

        # 引用块
        if line.startswith(">"):
            close_lists()
            buf = []
            while i < n and lines[i].startswith(">"):
                buf.append(lines[i].lstrip(">").strip())
                i += 1
            paras = "".join(f"<p>{inline(b)}</p>" for b in buf if b)
            out.append(f"<blockquote>{paras}</blockquote>")
            continue

        # 列表（含任务列表）
        m = re.match(r"^(\s*)([-*]|\d+\.)\s+(.*)$", line)
        if m:
            indent, marker, body = m.group(1), m.group(2), m.group(3)
            kind = "ol" if marker[0].isdigit() else "ul"
            body = re.sub(r"^\[ \]\s*", "☐ ", body)
            body = re.sub(r"^\[[xX]\]\s*", "☑ ", body)
            if not list_stack:
                list_stack.append(kind)
                out.append(f"<{kind}>")
            elif list_stack[-1] != kind and len(indent) == 0:
                close_lists()
                list_stack.append(kind)
                out.append(f"<{kind}>")
            out.append(f"<li>{inline(body)}</li>")
            i += 1
            continue

        # 空行
        if not line.strip():
            close_lists()
            i += 1
            continue

        close_lists()
        out.append(f"<p>{inline(line)}</p>")
        i += 1

    close_lists()
    return "\n".join(out)


def main():
    dest = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "build" / "小组查经方法论框架.html"
    parts = []
    for rel, _ in FILES:
        path = ROOT / rel
        if not path.exists():
            print(f"跳过（不存在）: {rel}", file=sys.stderr)
            continue
        parts.append(convert(path.read_text(encoding="utf-8")))
    body = "\n<hr>\n".join(parts)
    doc = (f"<!doctype html>\n<html lang=\"zh\"><head><meta charset=\"utf-8\">"
           f"<title>小组查经方法论框架</title><style>{CSS}</style></head><body>\n{body}\n</body></html>")
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text(doc, encoding="utf-8")
    print(f"已生成 {dest}  ({len(doc):,} 字节)")


if __name__ == "__main__":
    main()
