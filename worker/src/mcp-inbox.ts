// 「查到」Cloudflare D1 外部 AI 两阶段提案收件箱（Tier 1 写隔离 · 零 Supabase）
// - 个人令牌格式：Authorization: Bearer cd_inbox_<高熵随机串>（客户端本地生成，可随时重置）
// - 服务端仅存储 SHA-256(token) 作为 owner_hash，绝不存明文令牌
// - 严禁直写用户同步主库；所有写意图仅落入 D1 chadao_mcp_inbox，由用户端内 1 秒确认入库

import { DATA_ORIGIN, normalizeBookId, normalizePositiveInt } from "./mcp-data";

export interface InboxEnv {
  DB?: D1Database;
}

const INBOX_CORS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, PATCH, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Authorization",
};

export const INBOX_TOOL_NAMES = new Set([
  "propose_study_plan",
  "propose_note",
  "propose_insight",
  "propose_chapter_favorite",
  "list_my_proposals",
]);

export const INBOX_TOOLS = [
  {
    name: "propose_study_plan",
    description: "【Tier 1 · 需个人收件箱令牌 cd_inbox_...】向用户的「查到」D1 提案收件箱投递查经日程草案（端内 1 秒确认入库）。",
    inputSchema: {
      type: "object",
      required: ["title", "book", "startChapter", "endChapter"],
      properties: {
        title: { type: "string", description: "日程标题，如「马可福音 8 周小组查经」" },
        book: { type: "string", description: "3 字母书卷 ID，如 MRK、ROM、JHN" },
        startChapter: { type: "integer", minimum: 1 },
        endChapter: { type: "integer", minimum: 1 },
        perSession: { type: "integer", minimum: 1, maximum: 5, default: 1 },
        weekday: { type: "integer", minimum: 0, maximum: 6, default: 3 },
        startDate: { type: "string", description: "YYYY-MM-DD（默认今天）" },
        rationale: { type: "string", description: "给用户看的推荐理由/备注" },
      },
      additionalProperties: false,
    },
  },
  {
    name: "propose_note",
    description: "【Tier 1 · 需个人收件箱令牌】向用户 D1 收件箱投递经文笔记提案，待端内确认后写入。",
    inputSchema: {
      type: "object",
      required: ["book", "chapter", "verse", "text"],
      properties: {
        book: { type: "string" },
        chapter: { type: "integer", minimum: 1 },
        verse: { type: "integer", minimum: 1 },
        text: { type: "string" },
        rationale: { type: "string" },
      },
      additionalProperties: false,
    },
  },
  {
    name: "propose_insight",
    description: "【Tier 1 · 需个人收件箱令牌】将用户本人亲口表述的章节领受原话原样投递至 D1 收件箱（严禁 AI 代拟祷告或代写领受），待端内确认后写入。",
    inputSchema: {
      type: "object",
      required: ["book", "chapter", "text"],
      properties: {
        book: { type: "string" },
        chapter: { type: "integer", minimum: 1 },
        insightKind: {
          type: "string",
          enum: ["christ", "light"],
          default: "light",
          description: "christ=这段怎样指向基督；light=此刻圣灵光照了什么",
        },
        text: { type: "string", description: "用户本人亲口说出的领受原话（严禁 AI 代写预填）" },
        rationale: { type: "string" },
      },
      additionalProperties: false,
    },
  },
  {
    name: "propose_chapter_favorite",
    description: "【Tier 1 · 需个人收件箱令牌】向用户 D1 收件箱投递整章收藏提案，待端内确认后写入。",
    inputSchema: {
      type: "object",
      required: ["book", "chapter"],
      properties: {
        book: { type: "string" },
        chapter: { type: "integer", minimum: 1 },
        rationale: { type: "string" },
      },
      additionalProperties: false,
    },
  },
  {
    name: "list_my_proposals",
    description: "【Tier 1 · 需个人收件箱令牌】查看当前用户的 D1 AI 提案收件箱。",
    inputSchema: {
      type: "object",
      properties: {
        status: { type: "string", enum: ["pending", "approved", "rejected", "all"], default: "pending" },
      },
      additionalProperties: false,
    },
  },
] as const;

function extractInboxToken(req: Request): string | null {
  const auth = req.headers.get("Authorization") || "";
  const m = auth.match(/^Bearer\s+(.+)$/i);
  const tok = m ? m[1].trim() : "";
  if (!tok.startsWith("cd_inbox_") || tok.length < 24 || tok.length > 160) return null;
  return tok;
}

async function sha256Hex(input: string): Promise<string> {
  const buf = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(input));
  return Array.from(new Uint8Array(buf))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function parseRow(r: Record<string, unknown>) {
  let payload: Record<string, unknown> = {};
  try {
    payload = typeof r.payload === "string" ? (JSON.parse(r.payload) as Record<string, unknown>) : {};
  } catch {
    payload = {};
  }
  return {
    id: String(r.id || ""),
    kind: String(r.kind || ""),
    title: String(r.title || ""),
    summary: String(r.summary || ""),
    payload,
    status: String(r.status || "pending"),
    source: String(r.source || "mcp"),
    created_at: String(r.created_at || ""),
    resolved_at: r.resolved_at ? String(r.resolved_at) : null,
  };
}

async function listRows(db: D1Database, ownerHash: string, status: string) {
  const stmt =
    status === "all"
      ? db
          .prepare(
            "SELECT id, kind, title, summary, payload, status, source, created_at, resolved_at FROM chadao_mcp_inbox WHERE owner_hash = ? ORDER BY created_at DESC LIMIT 30",
          )
          .bind(ownerHash)
      : db
          .prepare(
            "SELECT id, kind, title, summary, payload, status, source, created_at, resolved_at FROM chadao_mcp_inbox WHERE owner_hash = ? AND status = ? ORDER BY created_at DESC LIMIT 30",
          )
          .bind(ownerHash, status);
  const res = await stmt.all<Record<string, unknown>>();
  return (res.results || []).map(parseRow);
}

async function insertProposal(
  db: D1Database,
  ownerHash: string,
  row: { kind: string; title: string; summary: string; payload: Record<string, unknown> },
) {
  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  await db
    .prepare(
      "INSERT INTO chadao_mcp_inbox (id, owner_hash, kind, title, summary, payload, status, source, created_at) VALUES (?, ?, ?, ?, ?, ?, 'pending', 'mcp', ?)",
    )
    .bind(id, ownerHash, row.kind, row.title.slice(0, 120), row.summary.slice(0, 400), JSON.stringify(row.payload), now)
    .run();
  return {
    proposalId: id,
    status: "pending",
    kind: row.kind,
    title: row.title,
    requiresUserConfirmation: true,
    reviewUrl: `${DATA_ORIGIN}/app/#/me?inbox=1`,
    message: "提案已写入 Cloudflare D1 待确认收件箱，请用户在「查到」端内 1 秒确认后正式入库。",
  };
}

export async function runInboxTool(
  name: string,
  args: Record<string, unknown>,
  req: Request,
  env: InboxEnv,
): Promise<unknown> {
  const token = extractInboxToken(req);
  if (!token) throw new Error("MCP_CALLER_FORBIDDEN");
  if (!env.DB) throw new Error("INBOX_DB_NOT_BOUND");
  const ownerHash = await sha256Hex(token);

  if (name === "list_my_proposals") {
    const status = typeof args.status === "string" ? args.status : "pending";
    const items = await listRows(env.DB, ownerHash, status);
    return { status, items, reviewUrl: `${DATA_ORIGIN}/app/#/me?inbox=1` };
  }

  if (name === "propose_study_plan") {
    const title = typeof args.title === "string" ? args.title.trim() : "";
    if (!title) throw new Error("INVALID_TITLE");
    const book = normalizeBookId(args.book);
    const startChapter = normalizePositiveInt(args.startChapter, "startChapter");
    const endChapter = normalizePositiveInt(args.endChapter, "endChapter");
    if (endChapter < startChapter) throw new Error("INVALID_CHAPTER_RANGE");
    const perSession = args.perSession === undefined ? 1 : Math.min(5, normalizePositiveInt(args.perSession, "perSession"));
    const weekday = typeof args.weekday === "number" && args.weekday >= 0 && args.weekday <= 6 ? Math.floor(args.weekday) : 3;
    const today = new Date().toISOString().slice(0, 10);
    const startDate = typeof args.startDate === "string" && /^\d{4}-\d{2}-\d{2}$/.test(args.startDate) ? args.startDate : today;
    const rationale = typeof args.rationale === "string" ? args.rationale.trim() : `${book} 第 ${startChapter}-${endChapter} 章查经日程`;
    return insertProposal(env.DB, ownerHash, {
      kind: "plan",
      title,
      summary: rationale,
      payload: { title, bookId: book, startChapter, endChapter, perSession, weekday, startDate },
    });
  }

  if (name === "propose_note") {
    const book = normalizeBookId(args.book);
    const chapter = normalizePositiveInt(args.chapter, "chapter");
    const verse = normalizePositiveInt(args.verse, "verse");
    const text = typeof args.text === "string" ? args.text.trim() : "";
    if (!text) throw new Error("EMPTY_TEXT");
    const rationale = typeof args.rationale === "string" && args.rationale.trim() ? args.rationale.trim() : text.slice(0, 80);
    return insertProposal(env.DB, ownerHash, {
      kind: "note",
      title: `经文笔记 · ${book} ${chapter}:${verse}`,
      summary: rationale,
      payload: { bookId: book, chapter, verse, text: text.slice(0, 2000) },
    });
  }

  if (name === "propose_insight") {
    const book = normalizeBookId(args.book);
    const chapter = normalizePositiveInt(args.chapter, "chapter");
    const text = typeof args.text === "string" ? args.text.trim() : "";
    if (!text) throw new Error("EMPTY_TEXT");
    const insightKind = args.insightKind === "christ" ? "christ" : "light";
    const rationale = typeof args.rationale === "string" && args.rationale.trim() ? args.rationale.trim() : text.slice(0, 80);
    return insertProposal(env.DB, ownerHash, {
      kind: "insight",
      title: `查经领受 · ${book} ${chapter}`,
      summary: rationale,
      payload: { bookId: book, chapter, insightKind, text: text.slice(0, 2000) },
    });
  }

  if (name === "propose_chapter_favorite") {
    const book = normalizeBookId(args.book);
    const chapter = normalizePositiveInt(args.chapter, "chapter");
    const rationale = typeof args.rationale === "string" && args.rationale.trim() ? args.rationale.trim() : `收藏 ${book} 第 ${chapter} 章`;
    return insertProposal(env.DB, ownerHash, {
      kind: "chapter_fav",
      title: `收藏章节 · ${book} ${chapter}`,
      summary: rationale,
      payload: { bookId: book, chapter },
    });
  }

  throw new Error("MCP_CALLER_FORBIDDEN");
}

function inboxJson(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store", ...INBOX_CORS },
  });
}

/** 端内 REST 接口：GET /v1/inbox & PATCH /v1/inbox/:id（由「查到」前端读取与确认提案） */
export async function handleInboxHttp(req: Request, env: InboxEnv, url: URL): Promise<Response> {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: INBOX_CORS });
  if (!env.DB) return inboxJson({ error: "INBOX_DB_NOT_BOUND" }, 503);
  const token = extractInboxToken(req);
  if (!token) return inboxJson({ error: "UNAUTHORIZED" }, 401);
  const ownerHash = await sha256Hex(token);

  if (req.method === "GET" && url.pathname === "/v1/inbox") {
    const status = url.searchParams.get("status") || "pending";
    const items = await listRows(env.DB, ownerHash, status);
    return inboxJson({ items });
  }

  const m = url.pathname.match(/^\/v1\/inbox\/([a-zA-Z0-9_-]{8,64})$/);
  if (req.method === "PATCH" && m) {
    let body: { status?: string } = {};
    try {
      body = (await req.json()) as { status?: string };
    } catch {
      return inboxJson({ error: "INVALID_JSON" }, 400);
    }
    if (body.status !== "approved" && body.status !== "rejected") {
      return inboxJson({ error: "INVALID_STATUS" }, 400);
    }
    const now = new Date().toISOString();
    await env.DB
      .prepare("UPDATE chadao_mcp_inbox SET status = ?, resolved_at = ? WHERE id = ? AND owner_hash = ?")
      .bind(body.status, now, m[1], ownerHash)
      .run();
    return inboxJson({ ok: true, id: m[1], status: body.status });
  }

  return inboxJson({ error: "NOT_FOUND" }, 404);
}
