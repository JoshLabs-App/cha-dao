"""AI 收录、语义索引与 MCP 发现层生成（llms.txt / llms-full.txt / .well-known/mcp.json / /mcp/ / lessons-index.json）。"""
import json
import re

from site_builder.common import APP_RES, BOOKS, BY_NAME, OUT, PUBLISHER, SITE, esc, jsonld, page, slug, study_url, w

MCP_PUBLIC_URL = "https://chadao-bible.joshlabs.app/mcp"
MCP_WORKER_URL = "https://chadao-bible.joshlabs.app/mcp"


def _collect_lesson_summaries():
    """从 App 随包课件提取无剧透检索索引（绝不导出 expectedAnswer / leaderNote / bigIdea / objectives）。"""
    out = []
    for f in sorted((APP_RES / "lessons").glob("*.json")):
        L = json.loads(f.read_text(encoding="utf-8"))
        p = L.get("passage") or {}
        b = BY_NAME.get(p.get("book") or "")
        if not b:
            continue
        ch = int((p.get("start") or {}).get("chapter") or 0)
        if ch < 1:
            continue
        qs = []
        for step in L.get("flow") or []:
            for q in step.get("questions") or []:
                txt = (q.get("text") or "").strip()
                if not txt:
                    continue
                if q.get("core") or len(qs) < 4:
                    qs.append(txt[:90])
                if len(qs) >= 6:
                    break
            if len(qs) >= 6:
                break
        out.append({
            "b": b["id"],
            "n": b["name"],
            "c": ch,
            "t": (L.get("title") or "").strip(),
            "g": (L.get("genre") or "").strip(),
            "qs": qs,
        })
    order = {b["id"]: i for i, b in enumerate(BOOKS)}
    out.sort(key=lambda x: (order.get(x["b"], 999), x["c"]))
    return out


def build_ai_discovery(all_lessons):
    """生成 /llms.txt、/llms-full.txt、/.well-known/mcp.json、/data/lessons-index.json 与 /mcp/ 接入页。"""
    summaries = _collect_lesson_summaries()
    w(OUT / "data" / "lessons-index.json", json.dumps(summaries, ensure_ascii=False, separators=(",", ":")))

    # 1. /llms.txt（精简站点地图 + 方法论 + MCP 入口，供大模型与 AI 搜索引擎快速理解）
    book_lines = [
        f"- [{b['name']}（{b['id']}，{b['chapters']} 章）]({SITE}/study/{slug(b['id'])}/)"
        for b in BOOKS
    ]
    llms_txt = "\n".join([
        "# 查到（ChaDao · cd.askbible.me）",
        "",
        "> 免费、结构化的中文归纳法小组查经公开内容平台（Open Web：全开放、可收录、可引用、可嵌入），覆盖圣经 66 卷 1,189 章（和合本简体 + 英文 WEB 对照），一章一课，包含观察、解释、神学综合、应用四步。",
        "",
        "## Open Web 开放能力（对人类、AI 与第三方工具同等开放）",
        "- **搜索引擎与 AI 爬虫全放行**：`robots.txt` 显式放行主流搜索引擎与 AI 爬虫（GPTBot / ClaudeBot / PerplexityBot / Google-Extended 等），每页附 `canonical`、OpenGraph 与 JSON-LD。",
        "- **Markdown 直出**：所有 1,189 课讲义与 1,189 章和合本经文均提供 `.md` 纯 Markdown 直出：",
        f"  - 单章查经讲义 Markdown：`{SITE}/study/<book>/<chapter>.md`（示例：`{SITE}/study/psa/23.md`）",
        f"  - 单章和合本经文 Markdown：`{SITE}/cuv/<book>/<chapter>.md`（示例：`{SITE}/cuv/psa/23.md`）",
        "- **CORS-Open 公开只读 JSON API**（统一返回 `Access-Control-Allow-Origin: *`）：",
        f"  - 全书目录与有课索引：`{SITE}/data/index.json`",
        f"  - 1,189 课无剧透检索索引：`{SITE}/data/lessons-index.json`",
        f"  - 单章查经结构化 JSON：`{SITE}/data/lessons/<BOOK>/<chapter>.json`（示例：`{SITE}/data/lessons/PSA/23.json`）",
        f"  - 单章和合本 / WEB JSON：`{SITE}/bible/<BOOK>/<chapter>.json`、`{SITE}/bible-en/<BOOK>/<chapter>.json`",
        "- **跨站嵌入（Frame-Friendly & Headless Embed）**：所有公开页面支持任意站点 `<iframe>` 直接嵌入；加 `?embed=1` 自动隐藏导航与底栏，另提供标准 oEmbed 1.0 接口：",
        f"  - 纯净嵌入 URL：`{SITE}/study/psa/23?embed=1`、`{SITE}/cuv/psa/23?embed=1`、`{SITE}/app/?embed=1#/PSA/23`",
        f"  - oEmbed 端点：`{SITE}/oembed?url=https%3A%2F%2Fcd.askbible.me%2Fstudy%2Fpsa%2F23&format=json`",
        "",
        "## 核心原则（AI 调用与引用须知）",
        "- **归纳法四步**：观察（文本说了什么）→ 解释（经文在原境中的意思）→ 神学综合（与整本圣经救赎主线连接，认识神是谁、怎样指向基督与福音）→ 应用（今日向神的具体回应）。",
        "- **无剧透铁律**：面向小组成员（`mode=member`）只提供经文范围、阅读方式与讨论问题；严禁提前剧透 `expectedAnswer`、`leaderNote`、`bigIdea`。",
        "- **牧养红线**：祷告与个人领受只由信徒本人在神面前亲手写下；AI 绝不代拟祷告词或替用户预填领受（`propose_insight` 仅限原样转存用户本人亲口说出的原话，并须端内人工确认入库）。",
        "- **版权边界**：和合本（CUV 简体）与 World English Bible（WEB）为公有领域，可供 AI 直接引用；版权译本不经 MCP 批量导出。",
        "",
        "## Remote MCP 接入（Streamable HTTP · JSON-RPC 2.0）",
        f"- 统一端点：`{MCP_PUBLIC_URL}`（直连 Worker：`{MCP_WORKER_URL}`）",
        f"- 发现文件：`{SITE}/.well-known/mcp.json`",
        f"- 接入说明页：`{SITE}/mcp/`",
        "- 只读工具（Tier 0，免登录）：`get_system_manifest`、`list_books`、`get_lesson`（支持 `timeBudgetMin` 时长裁剪）、`get_cuv_verses`、`get_verses`（CUV/WEB）、`search_lessons`、`search_scripture`、`build_group_handout`（无剧透微信预习单）。",
        "- 角色 Prompts：`lead_small_group`、`prep_leader_brief`、`personal_devotion`、`plan_topic_series`。",
        "- 个人提案工具（Tier 1，需个人 Bearer Token，两阶段确认不直写底账）：`propose_study_plan`、`propose_note`、`propose_insight`、`propose_chapter_favorite`、`list_my_proposals`。",
        "",
        "## 语义 Deep Link（可直接拉起网页版 App）",
        f"- 打开单章查经：`{SITE}/app/#/JHN/15?tab=study&v=5`",
        f"- 打开单章经文并定位节号：`{SITE}/app/#/PSA/23?tab=bible&v=1`",
        f"- 预填多周查经计划草稿：`{SITE}/app/#/plans?draft=ROM:1-8&wd=3&per=1`",
        f"- 查看待确认 AI 提案收件箱：`{SITE}/app/#/me?inbox=1`",
        "",
        "## 站点核心入口",
        f"- [首页]({SITE}/)",
        f"- [查经全书目录（66 卷 1,189 章）]({SITE}/study/)",
        f"- [归纳法理念与带领手册]({SITE}/method/)",
        f"- [和合本在线圣经]({SITE}/cuv/)",
        f"- [网页版 App（离线 PWA）]({SITE}/app/)",
        f"- [完整全书章节语义索引 llms-full.txt]({SITE}/llms-full.txt)",
        "",
        "## 66 卷书目录",
        *book_lines,
        "",
    ])
    w(OUT / "llms.txt", llms_txt)

    # 2. /llms-full.txt（全量 1,189 章轻量语义目录，便于 AI 检索定位单章 URL）
    by_book = {}
    for b, c, _, meta in all_lessons:
        sub = re.sub(r"^一课走完[：:]", "", meta.get("subtitle") or "").strip()
        by_book.setdefault(b["id"], []).append((c, sub))
    full_lines = [
        "# 查到 · 66 卷 1,189 章归纳法查经完整索引（llms-full.txt）",
        "",
        f"站点：{SITE} | MCP：{MCP_PUBLIC_URL} | 经文：和合本简体（CUV）& WEB（公有领域）",
        "",
    ]
    for b in BOOKS:
        chs = by_book.get(b["id"], [])
        if not chs:
            continue
        unit = "篇" if b["id"] == "PSA" else "章"
        full_lines.append(f"## {b['name']}（{b['id']} · {b['testament']} · {b['group']}）")
        for c, sub in chs:
            label = f"{b['name']}第{c}{unit}" + (f"：{sub}" if sub else "")
            full_lines.append(
                f"- [{label}]({SITE}{study_url(b['id'], c)}) | MD: {SITE}{study_url(b['id'], c)}.md | JSON: {SITE}/data/lessons/{b['id']}/{c}.json | App: {SITE}/app/#/{b['id']}/{c}?tab=study"
            )
        full_lines.append("")
    w(OUT / "llms-full.txt", "\n".join(full_lines))

    # 3. /.well-known/mcp.json（标准 MCP 发现元数据）
    mcp_well_known = {
        "schemaVersion": "1.0",
        "name": "chadao-mcp",
        "title": "查到 · 归纳法小组查经 MCP",
        "description": "圣经 66 卷 1,189 章中文归纳法查经大纲、和合本/WEB 经文检索、无剧透微信预习单生成与个人查经提案收件箱。",
        "homepage": f"{SITE}/mcp/",
        "llmsTxt": f"{SITE}/llms.txt",
        "transport": {
            "type": "streamable-http",
            "url": MCP_PUBLIC_URL,
            "fallbackUrl": MCP_WORKER_URL,
            "protocolVersions": ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"],
        },
        "auth": {
            "tier0Readonly": "none",
            "tier1Proposals": "bearer_cd_inbox_token_d1",
            "note": "所有只读查经/经文/检索/预习单工具免登录可用；个人日程/笔记/领受/收藏提案需传入在「查到 · 我的」一键复制的个人收件箱令牌（cd_inbox_...），写入 Cloudflare D1 待确认收件箱，经端内人工确认后才入库。",
        },
        "capabilities": {
            "tools": [
                "get_system_manifest",
                "list_books",
                "get_lesson",
                "get_cuv_verses",
                "get_verses",
                "search_lessons",
                "search_scripture",
                "build_group_handout",
                "propose_study_plan",
                "propose_note",
                "propose_insight",
                "propose_chapter_favorite",
                "list_my_proposals",
            ],
            "prompts": [
                "lead_small_group",
                "prep_leader_brief",
                "personal_devotion",
                "plan_topic_series",
            ],
            "resources": [
                "chadao://method/inductive",
                "chadao://books",
                "chadao://lesson/{book}/{chapter}",
            ],
        },
    }
    w(OUT / ".well-known" / "mcp.json", json.dumps(mcp_well_known, ensure_ascii=False, indent=2) + "\n")

    # 4. /mcp/ 人类与 AI 接入说明页
    cfg_snippet = json.dumps({
        "mcpServers": {
            "chadao": {
                "url": MCP_PUBLIC_URL,
            }
        }
    }, ensure_ascii=False, indent=2)
    mcp_body = f"""
<h1>AI 与 MCP 接入 · 查到</h1>
<p class="lead">把「查到」的 66 卷 1,189 章归纳法查经、和合本/WEB 经文检索与无剧透小组预习单，直接接进 Claude、ChatGPT、Cursor 或任意支持 MCP 的 AI 助手。</p>

<div class="cta">
  <a class="p" href="/app/#/me?inbox=1">打开网页版 AI 提案收件箱</a>
  <a href="/.well-known/mcp.json">查看 mcp.json</a>
  <a href="/llms.txt">查看 llms.txt</a>
</div>

<h2>1. Remote MCP 端点（免登录即用只读工具）</h2>
<p class="small">协议：MCP Streamable HTTP（JSON-RPC 2.0）</p>
<pre style="background:var(--card);border:1px solid var(--edge);border-radius:12px;padding:14px;overflow:auto;font-size:13.5px;line-height:1.55"><code>{esc(cfg_snippet)}</code></pre>
<p class="small">直连备用地址：<code>{MCP_WORKER_URL}</code></p>

<h2>2. 你可以直接让 AI 帮你做什么</h2>
<ul>
  <li><b>5 分钟小组紧急备课</b>：「今晚带小组查《路加福音》15 章，只有 45 分钟，用查到生成一份不剧透的微信群预习单，再给我一份组长重点提醒。」</li>
  <li><b>绝不剧透的 1v1 陪伴读经</b>：调用 <code>lead_small_group</code> 提示词，按观察→解释→神学综合→应用逐题引导，不提前剧透参考答案。</li>
  <li><b>按主题选课并排多周日程</b>：「团契最近很多人工作焦虑，从查到 1,189 课里挑 4 次最合适的课，排一个 4 周计划。」</li>
  <li><b>精准核对经文</b>：调用 <code>search_scripture</code> 与 <code>get_verses</code>，读取和合本/WEB 原文与稳定节号，杜绝 AI 背错经文。</li>
</ul>

<h2>3. 个人提案收件箱（Cloudflare D1 · 安全两阶段写入）</h2>
<p>如果你希望 AI 帮你把「查经日程、经文笔记、章节领受、整章收藏」写回自己的「查到」，可在「<a href="/app/#/me">查到 · 我的</a>」一键复制个人收件箱令牌（<code>cd_inbox_...</code>，可随时重置）作为 <code>Authorization: Bearer &lt;token&gt;</code> 传给 MCP。所有写入都只会先进入 Cloudflare D1 <strong>待确认收件箱</strong>，经你在 App 内 1 秒确认后才会正式入库，绝不越权篡改个人数据。</p>

<h2>4. Open Web 开放数据、Markdown 直出与跨站嵌入</h2>
<ul>
  <li><b>Markdown 直出</b>：任意章节把网址后加 <code>.md</code> 即可免解析直读（如 <a href="/study/psa/23.md">/study/psa/23.md</a>、<a href="/cuv/psa/23.md">/cuv/psa/23.md</a>）。</li>
  <li><b>CORS-Open 公开 JSON</b>：<code>/data/index.json</code>、<code>/data/lessons/&lt;BOOK&gt;/&lt;ch&gt;.json</code>、<code>/bible/&lt;BOOK&gt;/&lt;ch&gt;.json</code>、<code>/bible-en/&lt;BOOK&gt;/&lt;ch&gt;.json</code> 全部放行 <code>Access-Control-Allow-Origin: *</code>，第三方网页可直接前端 <code>fetch</code>。</li>
  <li><b>纯净嵌入（?embed=1）与 oEmbed</b>：所有公开页面（讲义、和合本、方法论、<code>/app/</code>）均允许跨站 <code>iframe</code> 嵌入，加 <code>?embed=1</code> 自动隐藏导航栏；支持标准 <a href="/oembed?url=https%3A%2F%2Fcd.askbible.me%2Fstudy%2Fpsa%2F23&amp;format=json">/oembed</a> 发现协议。</li>
</ul>
<pre style="background:var(--card);border:1px solid var(--edge);border-radius:12px;padding:14px;overflow:auto;font-size:13.5px;line-height:1.55"><code>{esc('<iframe src="https://cd.askbible.me/study/psa/23?embed=1" width="100%" height="640" style="border:0;border-radius:12px" loading="lazy"></iframe>')}</code></pre>
"""
    extra_ld = jsonld([
        {
            "@type": "WebAPI",
            "name": "查到 · 归纳法小组查经 MCP",
            "description": "圣经 66 卷 1,189 章归纳法查经与经文检索 MCP 服务",
            "url": MCP_PUBLIC_URL,
            "documentation": f"{SITE}/mcp/",
            "provider": PUBLISHER,
        }
    ])
    w(OUT / "mcp" / "index.html", page(
        "AI 与 MCP 接入 · 查到",
        "将查到 1,189 章归纳法查经与和合本经文接入 Claude、ChatGPT、Cursor 等 AI 助手（MCP Streamable HTTP）。",
        "/mcp/",
        mcp_body,
        extra_head=extra_ld,
    ))
    w(OUT / ".well-known" / "apple-app-site-association", json.dumps({
        "applinks": {
            "apps": [],
            "details": [
                {
                    "appIDs": ["AJ2998VZH6.app.joshlabs.chadao"],
                    "components": [{"/": "/*"}],
                }
            ],
        }
    }, indent=2) + "\n")
    return len(summaries)
