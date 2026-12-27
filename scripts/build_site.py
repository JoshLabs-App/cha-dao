#!/usr/bin/env python3
"""把 web/ 里 build.py 出的查经页加工成网站 cd.askbible.me，写进 cd-site/public/。

    python3 scripts/build_site.py          # 出站
    cd cd-site && npx wrangler pages deploy public --project-name chadao --branch main

出什么（决定见 docs/DECISIONS.md「查经内容网页版上 cd.askbible.me」）：
  /                     首页：66 卷目录入口 + 下载 App + 理念方法
  /study/               66 卷目录
  /study/jhn/           约翰福音各章
  /study/jhn/5          主版（讲义）    ← web/约翰福音05.html
  /study/jhn/5/live     现场版          ← web/约翰福音05-现场版.html
  /study/jhn/5/split    并排版          ← web/约翰福音05-并排版.html（不再内嵌整卷经文）
  /bible/               和合本阅读页（#JHN.5.3 定位），经文按章取 /bible/JHN/5.json
  /app/                 网页版外壳（照 iPad App 排版，hash 路由 #/JHN/5），首页 iPad 外框里跑的就是它
  /account              登录（可选，和 App 同账号；收藏、最近看过双向同步）
  /sitemap.xml /robots.txt /404.html /_routes.json /assets/site.js

web/ 原样不动；页内指向 claude.ai artifact 的链接一律换成站内地址。
内部子模块位于 scripts/site_builder/（common / lessons_patch / index_and_cuv / app_and_meta）。
"""
import json
import shutil
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

from site_builder.ai_discovery import build_ai_discovery
from site_builder.app_and_meta import build_account_page, build_app, build_meta, build_share_page
from site_builder.common import OUT, artifact_map, lessons
from site_builder.index_and_cuv import build_bible, build_bible_page, build_cuv_pages, build_index_pages
from site_builder.lessons_patch import build_lessons
from site_builder.markdown_export import build_cuv_markdown, build_study_markdown


def main():
    # 发布前边界门禁（依赖方向 + 单文件≤800 行，见 docs/OWNERSHIP.md）
    subprocess.run(["node", str(Path(__file__).with_name("check-boundaries.mjs"))], check=True)
    for d in ("study", "bible", "bible-en", "assets", "app", "web", "data", "cuv", "share", "mcp", ".well-known"):
        shutil.rmtree(OUT / d, ignore_errors=True)
    (OUT / "assets").mkdir(parents=True, exist_ok=True)
    amap = artifact_map()
    L = lessons()
    if not L:
        sys.exit("web/ 里没有课")
    size = build_lessons(L, amap)
    nb = build_bible()
    build_index_pages(L)
    build_bible_page(L)
    cuv_urls = build_cuv_pages(L)
    nmd_s = build_study_markdown(L)
    nmd_c = build_cuv_markdown(L)
    build_account_page(L)
    build_share_page()
    build_app()
    nai = build_ai_discovery(L)
    nu = build_meta(L, cuv_urls)
    # 构建标识（2026-12-15 沿用 AskBible release-verify 门禁）：发布后核对线上确为本次提交。
    # Cloudflare 构建环境是 git checkout，rev-parse HEAD 即触发发布的那个提交；git 不可用时留空，发布核对会明确报错。
    commit = subprocess.run(["git", "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip()
    (OUT / "build-info.json").write_text(
        json.dumps({"commit": commit, "builtAt": datetime.now(timezone.utc).isoformat(timespec="seconds")}, ensure_ascii=False) + "\n",
        encoding="utf-8",
    )
    files = sum(1 for p in OUT.rglob("*") if p.is_file())
    total = sum(p.stat().st_size for p in OUT.rglob("*") if p.is_file())
    print(f"{len(L)} 课 · 课页 {size / 1e6:.1f}MB · 经文 {nb} 章 · MD {nmd_s}+{nmd_c} · AI索引 {nai} 课 · sitemap {nu} 条 · 共 {files} 个文件 {total / 1e6:.1f}MB → {OUT}")


if __name__ == "__main__":
    main()
