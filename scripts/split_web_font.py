#!/usr/bin/env python3
"""将 NotoSerifSC-Bold.ttf 拆分为首屏核心包与按需扩展包（WOFF2 + unicode-range）。"""
from __future__ import annotations

import json
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC_TTF = ROOT / "ios" / "ChaDao" / "Resources" / "Fonts" / "NotoSerifSC-Bold.ttf"
BOOKS_JSON = ROOT / "data" / "cuv" / "_books.json"
KERNEL_STYLES = ROOT / "kernel" / "src" / "styles"
SCRIPTS_APP = ROOT / "scripts" / "app"
FONTENV_DIR = Path(os.environ.get("TMPDIR", "/tmp")) / "chadao-font" / "fontenv"

UI_CORE_TEXT = (
    "查到小组查经书目日程我的今天接着查圣经讲义目录理念与方法观察解释神学综合应用"
    "定盘经文继续上次开始三条判准带组现场工具只做参考免费公开网页版下载安卓苹果"
    "返回搜索收藏笔记画笔朗读更多设置账号关于更新版本第章篇课卷旧新约"
    "观察阶段读经大意问题参考思路背景速查指向基督此刻圣灵光照了什么停在两件事上"
    "登录退出同步常用书卷全部离线已安装内容库热更检查无感安静点开全屏使用"
    "一二三四五六七八九十百千万零两每页共有没有还只可看主对照两栏现场模式"
    "路加约翰福音创世出埃及马太彼得保罗使徒行传启示录诗篇箴言以赛亚罗马书"
    "·—…、。，．；：？！「」『』（）《》〈〉•・"
)


def ensure_fonttools() -> Path:
    py = FONTENV_DIR / "bin" / "python"
    if py.exists():
        res = subprocess.run([str(py), "-c", "import fontTools, brotli"], capture_output=True)
        if res.returncode == 0:
            return py
    FONTENV_DIR.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run([sys.executable, "-m", "venv", str(FONTENV_DIR)], check=True)
    pip = FONTENV_DIR / "bin" / "pip"
    subprocess.run([str(pip), "install", "--quiet", "fonttools", "brotli"], check=True)
    return py


def build_core_chars() -> set[str]:
    chars = set(chr(c) for c in range(0x20, 0x7F))
    chars.update(UI_CORE_TEXT)
    if BOOKS_JSON.exists():
        data = json.loads(BOOKS_JSON.read_text(encoding="utf-8"))
        for b in data.get("books", []):
            for k in ("name", "short", "testament", "group"):
                val = b.get(k)
                if isinstance(val, str):
                    chars.update(val)
    return chars


def format_unicode_range(codepoints: list[int]) -> str:
    if not codepoints:
        return ""
    cps = sorted(set(codepoints))
    ranges: list[str] = []
    start = prev = cps[0]
    for cp in cps[1:]:
        if cp == prev + 1:
            prev = cp
        else:
            ranges.append(f"U+{start:04X}" if start == prev else f"U+{start:04X}-{prev:04X}")
            start = prev = cp
    ranges.append(f"U+{start:04X}" if start == prev else f"U+{start:04X}-{prev:04X}")
    return ",".join(ranges)


def run_split(py_bin: Path) -> None:
    if not SRC_TTF.exists():
        raise FileNotFoundError(f"找不到源字体: {SRC_TTF}")

    core_chars = sorted(build_core_chars())
    work_dir = FONTENV_DIR.parent
    core_txt = work_dir / "core-chars.txt"
    ext_txt = work_dir / "ext-chars.txt"
    ranges_json = SCRIPTS_APP / "font-ranges.json"

    helper = """
import json, sys
from fontTools.ttLib import TTFont
from fontTools.subset import Subsetter, Options, load_font, save_font

src_ttf, core_txt, ext_txt, out_core, out_ext, out_ranges = sys.argv[1:]
ttf = TTFont(src_ttf)
all_cps = sorted(ttf.getBestCmap().keys())
wanted_core = set(ord(ch) for ch in open(core_txt, encoding="utf-8").read())
core_cps = [cp for cp in all_cps if cp in wanted_core]
ext_cps = [cp for cp in all_cps if cp not in wanted_core]
open(ext_txt, "w", encoding="utf-8").write("".join(chr(cp) for cp in ext_cps))

def make_woff2(unicodes, out_path):
    opts = Options()
    opts.flavor = "woff2"
    opts.layout_features = ["ccmp", "locl", "kern"]
    opts.hinting = False
    opts.desubroutinize = True
    opts.drop_tables += ["DSIG", "LTSH", "VDMX", "hdmx"]
    font = load_font(src_ttf, opts)
    subsetter = Subsetter(opts)
    subsetter.populate(unicodes=unicodes)
    subsetter.subset(font)
    save_font(font, out_path, opts)

make_woff2(core_cps, out_core)
make_woff2(ext_cps, out_ext)

def fmt(cps):
    cps = sorted(set(cps))
    if not cps: return ""
    res = []
    s = p = cps[0]
    for c in cps[1:]:
        if c == p + 1: p = c
        else:
            res.append(f"U+{s:04X}" if s == p else f"U+{s:04X}-{p:04X}")
            s = p = c
    res.append(f"U+{s:04X}" if s == p else f"U+{s:04X}-{p:04X}")
    return ",".join(res)

payload = {
    "coreCount": len(core_cps),
    "extCount": len(ext_cps),
    "coreRange": fmt(core_cps),
    "extRange": fmt(ext_cps),
}
open(out_ranges, "w", encoding="utf-8").write(json.dumps(payload, ensure_ascii=False, indent=2) + "\\n")
"""
    core_txt.write_text("".join(core_chars), encoding="utf-8")
    out_core = KERNEL_STYLES / "NotoSerifSC-Bold-core.woff2"
    out_ext = KERNEL_STYLES / "NotoSerifSC-Bold-ext.woff2"
    subprocess.run(
        [str(py_bin), "-c", helper, str(SRC_TTF), str(core_txt), str(ext_txt), str(out_core), str(out_ext), str(ranges_json)],
        check=True,
    )
    SCRIPTS_APP.mkdir(parents=True, exist_ok=True)
    for name in ("NotoSerifSC-Bold-core.woff2", "NotoSerifSC-Bold-ext.woff2"):
        (SCRIPTS_APP / name).write_bytes((KERNEL_STYLES / name).read_bytes())

    old_kernel_woff2 = KERNEL_STYLES / "NotoSerifSC-Bold.woff2"
    if old_kernel_woff2.exists():
        old_kernel_woff2.unlink()

    meta = json.loads(ranges_json.read_text(encoding="utf-8"))
    print(
        f"[split_web_font] core={meta['coreCount']}字 ({out_core.stat().st_size/1024:.1f}KB), "
        f"ext={meta['extCount']}字 ({out_ext.stat().st_size/1024:.1f}KB)"
    )


def main() -> None:
    py_bin = ensure_fonttools()
    run_split(py_bin)


if __name__ == "__main__":
    main()
