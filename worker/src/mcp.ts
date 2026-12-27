// 「查到」开放式 Remote MCP 端点（Streamable HTTP JSON-RPC 2.0）
// - Tier 0（免登录只读）：manifest / books / lesson(含时长裁剪) / verses(CUV+WEB) / search / handout / prompts / resources
// - Tier 1（需个人 Bearer Token）：两阶段确认提案收件箱（严禁直写 chadao_sync_documents，未鉴权或非法写方法一律 MCP_CALLER_FORBIDDEN）

import {
  buildGroupHandout,
  buildPromptMessages,
  chapterUrls,
  DATA_ORIGIN,
  fetchCachedJson,
  INDUCTIVE_METHOD_MD,
  MCP_PROMPTS,
  MCP_RESOURCE_TEMPLATES,
  MCP_RESOURCES,
  normalizeBookId,
  normalizePositiveInt,
  searchLessons,
  searchScripture,
  toMemberLesson,
  type IndexPayload,
  type RawLesson,
} from "./mcp-data";
import { INBOX_TOOL_NAMES, INBOX_TOOLS, runInboxTool, type InboxEnv } from "./mcp-inbox";

const SUPPORTED_PROTOCOLS = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"] as const;

const MCP_CORS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Accept, Authorization, Mcp-Session-Id, Mcp-Protocol-Version",
};

interface JsonRpcReq {
  jsonrpc?: unknown;
  id?: string | number | null;
  method?: unknown;
  params?: Record<string, unknown>;
}

const READONLY_TOOLS_SPEC = [
  {
    name: "get_system_manifest",
    description: "返回「查到」MCP 能力域索引（<250 Token）、版本、分层权限与工具目录。",
    inputSchema: { type: "object", properties: {}, additionalProperties: false },
  },
  {
    name: "list_books",
    description: "列出圣经 66 卷书及有课章数，支持按约别（OT/NT）或关键词过滤。",
    inputSchema: {
      type: "object",
      properties: {
        testament: { type: "string", enum: ["OT", "NT"], description: "OT（旧约）或 NT（新约）" },
        keyword: { type: "string", description: "按书卷 ID（如 JHN）、中文名、简称或分类过滤" },
      },
      additionalProperties: false,
    },
  },
  {
    name: "get_lesson",
    description: "读取单章归纳法查经大纲。默认 member 无剧透，支持 timeBudgetMin（如 30/45/60 分钟）自动按 cuttable 裁剪。",
    inputSchema: {
      type: "object",
      required: ["book", "chapter"],
      properties: {
        book: { type: "string", description: "3 字母书卷 ID，如 JHN、GEN、ROM" },
        chapter: { type: "integer", minimum: 1 },
        mode: { type: "string", enum: ["member", "leader"], default: "member" },
        timeBudgetMin: { type: "integer", minimum: 15, maximum: 120, description: "可选小组时长（分钟），≤45 自动精简" },
      },
      additionalProperties: false,
    },
  },
  {
    name: "get_cuv_verses",
    description: "读取和合本（CUV）指定书卷与章的逐节经文，可选起止节号。",
    inputSchema: {
      type: "object",
      required: ["book", "chapter"],
      properties: {
        book: { type: "string", description: "3 字母书卷 ID" },
        chapter: { type: "integer", minimum: 1 },
        from: { type: "integer", minimum: 1 },
        to: { type: "integer", minimum: 1 },
      },
      additionalProperties: false,
    },
  },
  {
    name: "get_verses",
    description: "读取公有领域经文（和合本 cuv 或英文 World English Bible web），支持节号区间与稳定引用 ID。",
    inputSchema: {
      type: "object",
      required: ["book", "chapter"],
      properties: {
        book: { type: "string", description: "3 字母书卷 ID" },
        chapter: { type: "integer", minimum: 1 },
        from: { type: "integer", minimum: 1 },
        to: { type: "integer", minimum: 1 },
        translation: { type: "string", enum: ["cuv", "web"], default: "cuv" },
      },
      additionalProperties: false,
    },
  },
  {
    name: "search_lessons",
    description: "按关键词/主题/文体检索 1,189 章归纳法查经课（零剧透索引），返回最匹配章节与直达链接。",
    inputSchema: {
      type: "object",
      required: ["query"],
      properties: {
        query: { type: "string", description: "主题或问题关键词，如「饶恕」「焦虑」「祷告」「葡萄树」" },
        book: { type: "string", description: "可选限定书卷 ID" },
        genre: { type: "string", description: "可选限定文体，如 叙事、书信、诗篇" },
        limit: { type: "integer", minimum: 1, maximum: 20, default: 8 },
      },
      additionalProperties: false,
    },
  },
  {
    name: "search_scripture",
    description: "在和合本全本圣经中精准检索关键词，返回带稳定节号与直达链接的原文，杜绝背错经文。",
    inputSchema: {
      type: "object",
      required: ["query"],
      properties: {
        query: { type: "string", description: "中文经文关键词，多词用空格分隔" },
        book: { type: "string", description: "可选限定书卷 ID" },
        testament: { type: "string", enum: ["OT", "NT"], description: "可选限定旧约/新约" },
        limit: { type: "integer", minimum: 1, maximum: 30, default: 12 },
      },
      additionalProperties: false,
    },
  },
  {
    name: "build_group_handout",
    description: "一键生成严格无剧透的小组预习单（支持微信群纯文本或 Markdown），可选附和合本经文与时长裁剪。",
    inputSchema: {
      type: "object",
      required: ["book", "chapter"],
      properties: {
        book: { type: "string", description: "3 字母书卷 ID" },
        chapter: { type: "integer", minimum: 1 },
        format: { type: "string", enum: ["wechat", "markdown"], default: "wechat" },
        includeScripture: { type: "boolean", default: true },
        timeBudgetMin: { type: "integer", minimum: 15, maximum: 120 },
      },
      additionalProperties: false,
    },
  },
] as const;

const ALL_TOOLS = [...READONLY_TOOLS_SPEC, ...INBOX_TOOLS];
const READONLY_SET = new Set<string>(READONLY_TOOLS_SPEC.map((t) => t.name));

function mcpJson(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store", ...MCP_CORS },
  });
}

const rpcOk = (id: string | number | null, result: unknown) => ({ jsonrpc: "2.0", id, result });
const rpcErr = (id: string | number | null, code: number, message: string, data?: unknown) => ({
  jsonrpc: "2.0", id, error: data === undefined ? { code, message } : { code, message, data },
});

function forbiddenErr(id: string | number | null, toolName: string) {
  return rpcErr(
    id,
    -32003,
    `MCP_CALLER_FORBIDDEN: 拒绝未声明、未授权或直写操作 "${toolName}"（只读免登录；个人提案需 Bearer Token 且仅入收件箱）`,
    { code: "MCP_CALLER_FORBIDDEN", tier: "tier0_readonly_and_tier1_inbox", tool: toolName },
  );
}

async function runReadonlyTool(name: string, args: Record<string, unknown>, ctx: ExecutionContext): Promise<unknown> {
  if (name === "get_system_manifest") {
    return {
      app: "查到",
      version: "2.0.0",
      tiers: {
        tier0: "readonly_anonymous",
        tier1: "proposal_inbox_bearer_required_no_direct_write",
      },
      source: DATA_ORIGIN,
      discovery: `${DATA_ORIGIN}/.well-known/mcp.json`,
      llmsTxt: `${DATA_ORIGIN}/llms.txt`,
      domains: [
        { domain: "books", tools: ["list_books"], note: "66卷书与课章索引" },
        { domain: "lesson", tools: ["get_lesson", "search_lessons", "build_group_handout"], note: "1189章归纳法查经(无剧透/时长裁剪/预习单)" },
        { domain: "scripture", tools: ["get_cuv_verses", "get_verses", "search_scripture"], note: "和合本/WEB逐节经文与全本检索" },
        { domain: "inbox", tools: ["propose_study_plan", "propose_note", "propose_insight", "propose_chapter_favorite", "list_my_proposals"], note: "个人两阶段确认提案收件箱(需Bearer Token)" },
      ],
    };
  }

  if (name === "list_books") {
    const index = await fetchCachedJson<IndexPayload>(`${DATA_ORIGIN}/data/index.json`, ctx);
    const tRaw = typeof args.testament === "string" ? args.testament.trim().toUpperCase() : "";
    if (tRaw && tRaw !== "OT" && tRaw !== "NT" && tRaw !== "旧约" && tRaw !== "新约") throw new Error("INVALID_TESTAMENT");
    const wantZh = tRaw === "OT" || tRaw === "旧约" ? "旧约" : tRaw === "NT" || tRaw === "新约" ? "新约" : "";
    const kw = typeof args.keyword === "string" ? args.keyword.trim().toLowerCase() : "";
    const books = index.books
      .filter((b) => !wantZh || b.testament === wantZh)
      .filter((b) => !kw || [b.id, b.name, b.short, b.group].some((f) => f.toLowerCase().includes(kw)))
      .map((b) => ({
        id: b.id, name: b.name, short: b.short, group: b.group,
        testament: b.testament === "旧约" ? "OT" : "NT", testamentZh: b.testament,
        chapters: b.chapters, lessonCount: Array.isArray(b.les) ? b.les.length : 0,
      }));
    return { total: books.length, totalChapters: index.n, books };
  }

  if (name === "get_lesson") {
    const book = normalizeBookId(args.book);
    const chapter = normalizePositiveInt(args.chapter, "chapter");
    if (args.mode !== undefined && args.mode !== "member" && args.mode !== "leader") throw new Error("INVALID_MODE");
    const timeBudgetMin = typeof args.timeBudgetMin === "number" ? args.timeBudgetMin : undefined;
    const lesson = await fetchCachedJson<RawLesson>(`${DATA_ORIGIN}/data/lessons/${book}/${chapter}.json`, ctx);
    if (args.mode === "leader") {
      const dropCuttable = typeof timeBudgetMin === "number" && timeBudgetMin <= 45;
      const coreOnly = typeof timeBudgetMin === "number" && timeBudgetMin <= 35;
      const trimmedLesson: RawLesson = (dropCuttable || coreOnly) && Array.isArray(lesson.flow)
        ? {
            ...lesson,
            flow: lesson.flow
              .filter((step) => !(dropCuttable && step.cuttable === true))
              .map((step) => {
                let qs = Array.isArray(step.questions) ? step.questions : [];
                if (coreOnly && qs.some((q) => q.core)) qs = qs.filter((q) => q.core);
                return { ...step, ...(qs.length ? { questions: qs } : {}) };
              }),
          }
        : lesson;
      return { mode: "leader", book, chapter, ...(timeBudgetMin ? { timeBudgetMin } : {}), lesson: trimmedLesson, ...chapterUrls(book, chapter) };
    }
    return toMemberLesson(book, chapter, lesson, timeBudgetMin);
  }

  if (name === "get_cuv_verses" || name === "get_verses") {
    const book = normalizeBookId(args.book);
    const chapter = normalizePositiveInt(args.chapter, "chapter");
    const tr = name === "get_verses" && args.translation === "web" ? "web" : "cuv";
    const path = tr === "web" ? `/bible-en/${book}/${chapter}.json` : `/bible/${book}/${chapter}.json`;
    const all = await fetchCachedJson<string[]>(`${DATA_ORIGIN}${path}`, ctx);
    const from = args.from === undefined ? 1 : normalizePositiveInt(args.from, "from");
    const to = args.to === undefined ? all.length : normalizePositiveInt(args.to, "to");
    if (to < from || from > all.length) throw new Error("INVALID_VERSE_RANGE");
    const end = Math.min(to, all.length);
    return {
      book,
      chapter,
      translation: tr.toUpperCase(),
      from,
      to: end,
      totalChapterVerses: all.length,
      verses: all.slice(from - 1, end).map((text, idx) => ({
        ref: `${book}.${chapter}.${from + idx}`,
        verse: from + idx,
        text,
      })),
      ...chapterUrls(book, chapter, from),
    };
  }

  if (name === "search_lessons") return searchLessons(args, ctx);
  if (name === "search_scripture") return searchScripture(args, ctx);
  if (name === "build_group_handout") return buildGroupHandout(args, ctx);
  throw new Error("MCP_CALLER_FORBIDDEN");
}

async function readResource(uri: string, ctx: ExecutionContext) {
  if (uri === "chadao://method/inductive") {
    return { contents: [{ uri, mimeType: "text/markdown", text: INDUCTIVE_METHOD_MD }] };
  }
  if (uri === "chadao://books") {
    const index = await fetchCachedJson<IndexPayload>(`${DATA_ORIGIN}/data/index.json`, ctx);
    return { contents: [{ uri, mimeType: "application/json", text: JSON.stringify(index) }] };
  }
  const m = uri.match(/^chadao:\/\/lesson\/([1-3]?[A-Za-z]{2,3})\/(\d+)$/);
  if (m) {
    const book = normalizeBookId(m[1]);
    const chapter = normalizePositiveInt(m[2], "chapter");
    const lesson = await fetchCachedJson<RawLesson>(`${DATA_ORIGIN}/data/lessons/${book}/${chapter}.json`, ctx);
    return { contents: [{ uri, mimeType: "application/json", text: JSON.stringify(toMemberLesson(book, chapter, lesson)) }] };
  }
  throw new Error("RESOURCE_NOT_FOUND");
}

async function dispatchRpc(msg: JsonRpcReq, req: Request, env: InboxEnv, ctx: ExecutionContext): Promise<unknown | null> {
  if (!msg || typeof msg !== "object" || msg.jsonrpc !== "2.0" || typeof msg.method !== "string") {
    return rpcErr((msg?.id ?? null) as string | number | null, -32600, "Invalid Request");
  }
  if (msg.id === undefined) return null;

  const id = msg.id;
  const params = msg.params && typeof msg.params === "object" ? msg.params : {};

  if (msg.method === "initialize") {
    const reqVer = typeof params.protocolVersion === "string" ? params.protocolVersion : "";
    const protocolVersion = (SUPPORTED_PROTOCOLS as readonly string[]).includes(reqVer) ? reqVer : "2025-03-26";
    return rpcOk(id, {
      protocolVersion,
      capabilities: { tools: {}, prompts: {}, resources: {} },
      serverInfo: { name: "chadao-mcp", title: "查到 · 归纳法小组查经 MCP", version: "2.0.0" },
      instructions:
        "查到 66 卷 1,189 章归纳法查经与和合本/WEB 经文 MCP。请先调 get_system_manifest；" +
        "只读查询与预习单免登录；个人日程/笔记/领受/收藏需传个人 Bearer Token，且仅写入待确认收件箱，绝不直写同步库。",
    });
  }
  if (msg.method === "ping") return rpcOk(id, {});
  if (msg.method === "tools/list") return rpcOk(id, { tools: ALL_TOOLS });
  if (msg.method === "prompts/list") return rpcOk(id, { prompts: MCP_PROMPTS });
  if (msg.method === "resources/list") return rpcOk(id, { resources: MCP_RESOURCES });
  if (msg.method === "resources/templates/list") return rpcOk(id, { resourceTemplates: MCP_RESOURCE_TEMPLATES });

  if (msg.method === "prompts/get") {
    const name = typeof params.name === "string" ? params.name.trim() : "";
    const args = params.arguments && typeof params.arguments === "object" ? (params.arguments as Record<string, unknown>) : {};
    try {
      return rpcOk(id, buildPromptMessages(name, args));
    } catch {
      return rpcErr(id, -32602, `Prompt not found: ${name}`);
    }
  }

  if (msg.method === "resources/read") {
    const uri = typeof params.uri === "string" ? params.uri.trim() : "";
    try {
      return rpcOk(id, await readResource(uri, ctx));
    } catch {
      return rpcErr(id, -32002, `Resource not found: ${uri}`);
    }
  }

  if (msg.method === "tools/call") {
    const toolName = typeof params.name === "string" ? params.name.trim() : "";
    const isReadonly = READONLY_SET.has(toolName);
    const isInbox = INBOX_TOOL_NAMES.has(toolName);
    if (!isReadonly && !isInbox) return forbiddenErr(id, toolName);
    const args = params.arguments && typeof params.arguments === "object" && !Array.isArray(params.arguments)
      ? (params.arguments as Record<string, unknown>) : {};
    try {
      const payload = isInbox ? await runInboxTool(toolName, args, req, env) : await runReadonlyTool(toolName, args, ctx);
      return rpcOk(id, { content: [{ type: "text", text: JSON.stringify(payload) }], structuredContent: payload });
    } catch (err) {
      const code = (err as Error)?.message || "TOOL_ERROR";
      if (code === "MCP_CALLER_FORBIDDEN") return forbiddenErr(id, toolName);
      return rpcOk(id, { isError: true, content: [{ type: "text", text: JSON.stringify({ error: code }) }], structuredContent: { error: code } });
    }
  }

  if (/^(tools|resources|prompts)\/(write|create|update|delete)|^(write|mutate)/i.test(msg.method)) {
    return forbiddenErr(id, msg.method);
  }
  return rpcErr(id, -32601, `Method not found: ${msg.method}`);
}

export async function handleMcpRequest(req: Request, env: InboxEnv, ctx: ExecutionContext): Promise<Response> {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: MCP_CORS });

  if (req.method === "GET") {
    return mcpJson({
      name: "chadao-mcp",
      title: "查到 · 归纳法小组查经 MCP",
      version: "2.0.0",
      protocol: "MCP Streamable HTTP",
      protocolVersion: "2025-03-26",
      supportedProtocolVersions: SUPPORTED_PROTOCOLS,
      tiers: { tier0: "readonly_anonymous", tier1: "proposal_inbox_bearer" },
      endpoint: "https://chadao-bible.joshlabs.app/mcp",
      wellKnown: `${DATA_ORIGIN}/.well-known/mcp.json`,
      llmsTxt: `${DATA_ORIGIN}/llms.txt`,
      tools: ALL_TOOLS.map((t) => ({ name: t.name, description: t.description })),
      prompts: MCP_PROMPTS.map((p) => ({ name: p.name, description: p.description })),
      resources: MCP_RESOURCES.map((r) => ({ uri: r.uri, name: r.name })),
    });
  }

  if (req.method !== "POST") return mcpJson(rpcErr(null, -32600, `Method ${req.method} not allowed on /mcp`), 405);

  let body: unknown;
  try {
    body = await req.json();
  } catch {
    return mcpJson(rpcErr(null, -32700, "Parse error"), 400);
  }

  if (Array.isArray(body)) {
    if (body.length === 0) return mcpJson(rpcErr(null, -32600, "Invalid Request"), 400);
    const out = (await Promise.all(body.map((item) => dispatchRpc(item as JsonRpcReq, req, env, ctx)))).filter((r) => r !== null);
    return out.length === 0 ? new Response(null, { status: 202, headers: MCP_CORS }) : mcpJson(out);
  }

  const res = await dispatchRpc(body as JsonRpcReq, req, env, ctx);
  return res === null ? new Response(null, { status: 202, headers: MCP_CORS }) : mcpJson(res);
}
