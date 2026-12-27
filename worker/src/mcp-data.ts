// 「查到」MCP 数据检索、无剧透裁剪、预习单生成、Prompts 与 Resources

export const DATA_ORIGIN = "https://cd.askbible.me";
const MEM_CACHE_TTL_MS = 10 * 60 * 1000;
const EDGE_CACHE_TTL_S = 60 * 60 * 24;

export interface BookEntry {
  id: string; name: string; short: string; group: string; testament: string; chapters: number; les?: number[];
}
export interface IndexPayload { n: number; books: BookEntry[]; }
export interface LessonIndexItem { b: string; n: string; c: number; t: string; g?: string; qs?: string[]; }
export interface RawQuestion {
  text?: string; level?: string; core?: boolean; depth?: number; textualBasis?: string;
}
export interface RawFlowStep {
  kind?: string; stage?: string; readingMode?: string; cuttable?: boolean; questions?: RawQuestion[];
}
export interface RawLesson {
  id?: string; title?: string; passage?: { book?: string; range?: string } | unknown;
  genre?: string; audience?: string; readingMode?: string; flow?: RawFlowStep[];
}

const memCache = new Map<string, { value: unknown; expiresAt: number }>();

export async function fetchCachedJson<T>(url: string, ctx: ExecutionContext): Promise<T> {
  const now = Date.now();
  const hitMem = memCache.get(url);
  if (hitMem && hitMem.expiresAt > now) return hitMem.value as T;

  const cache = (caches as unknown as { default: Cache }).default;
  const cacheKey = new Request(url, { method: "GET" });
  const hitEdge = await cache.match(cacheKey);
  if (hitEdge) {
    const data = (await hitEdge.json()) as T;
    memCache.set(url, { value: data, expiresAt: now + MEM_CACHE_TTL_MS });
    return data;
  }

  const res = await fetch(url, { headers: { Accept: "application/json", "User-Agent": "chadao-mcp-worker/2.0" } });
  if (!res.ok) throw new Error(`UPSTREAM_${res.status}`);
  const data = (await res.json()) as T;

  memCache.set(url, { value: data, expiresAt: now + MEM_CACHE_TTL_MS });
  ctx.waitUntil(
    cache.put(cacheKey, new Response(JSON.stringify(data), {
      headers: { "Content-Type": "application/json; charset=utf-8", "Cache-Control": `public, max-age=${EDGE_CACHE_TTL_S}` },
    })),
  );
  return data;
}

export function normalizeBookId(raw: unknown): string {
  const book = typeof raw === "string" ? raw.trim().toUpperCase() : "";
  if (!/^[1-3]?[A-Z]{2,3}$/.test(book)) throw new Error("INVALID_BOOK");
  return book;
}

export function normalizePositiveInt(raw: unknown, field: string): number {
  const n = typeof raw === "number" ? raw : Number(raw);
  if (!Number.isInteger(n) || n < 1) throw new Error(`INVALID_${field.toUpperCase()}`);
  return n;
}

export function chapterUrls(book: string, chapter: number, verse?: number) {
  const slug = book.toLowerCase();
  const q = verse ? `?tab=bible&v=${verse}` : "?tab=study";
  return {
    webUrl: `${DATA_ORIGIN}/study/${slug}/${chapter}`,
    openUrl: `${DATA_ORIGIN}/app/#/${book}/${chapter}${q}`,
    shareUrl: `${DATA_ORIGIN}/share/?b=${book}&c=${chapter}`,
  };
}

/** 严格组员无剧透视图 + 按小组时长裁剪（timeBudgetMin <= 45 去 cuttable，<= 35 仅保留 core 核心题） */
export function toMemberLesson(book: string, chapter: number, lesson: RawLesson, timeBudgetMin?: number) {
  const dropCuttable = typeof timeBudgetMin === "number" && timeBudgetMin <= 45;
  const coreOnly = typeof timeBudgetMin === "number" && timeBudgetMin <= 35;

  const flow = Array.isArray(lesson.flow)
    ? lesson.flow
        .filter((step) => !(dropCuttable && step.cuttable === true))
        .map((step) => {
          let qs = Array.isArray(step.questions) ? step.questions : [];
          if (coreOnly && qs.some((q) => q.core)) {
            qs = qs.filter((q) => q.core);
          }
          return {
            ...(step.kind ? { kind: step.kind } : {}),
            ...(step.stage ? { stage: step.stage } : {}),
            ...(step.readingMode ? { readingMode: step.readingMode } : {}),
            ...(typeof step.cuttable === "boolean" ? { cuttable: step.cuttable } : {}),
            ...(qs.length
              ? {
                  questions: qs.map((q, qi) => ({
                    ref: `lesson:${book}.${chapter}#${step.stage || "s"}-${qi + 1}`,
                    text: q.text ?? "",
                    ...(q.level ? { level: q.level } : {}),
                    ...(q.textualBasis ? { textualBasis: q.textualBasis } : {}),
                    ...(typeof q.core === "boolean" ? { core: q.core } : {}),
                    ...(typeof q.depth === "number" ? { depth: q.depth } : {}),
                  })),
                }
              : {}),
          };
        })
    : [];

  const readingModes = [
    ...(lesson.readingMode ? [lesson.readingMode] : []),
    ...flow.map((s) => s.readingMode).filter((m): m is string => Boolean(m)),
  ];

  return {
    mode: "member" as const,
    book,
    chapter,
    ...(typeof timeBudgetMin === "number" ? { timeBudgetMin } : {}),
    id: lesson.id ?? `${book.toLowerCase()}-${String(chapter).padStart(2, "0")}`,
    title: lesson.title ?? "",
    passage: lesson.passage ?? null,
    genre: lesson.genre ?? null,
    audience: lesson.audience ?? null,
    readingModes,
    flow,
    ...chapterUrls(book, chapter),
  };
}

export async function searchLessons(args: Record<string, unknown>, ctx: ExecutionContext) {
  const query = typeof args.query === "string" ? args.query.trim().toLowerCase() : "";
  if (!query) throw new Error("EMPTY_QUERY");
  const bookFilter = args.book ? normalizeBookId(args.book) : "";
  const genreFilter = typeof args.genre === "string" ? args.genre.trim().toLowerCase() : "";
  const limit = Math.min(20, Math.max(1, Number(args.limit) || 8));

  const items = await fetchCachedJson<LessonIndexItem[]>(`${DATA_ORIGIN}/data/lessons-index.json`, ctx);
  const terms = query.split(/\s+/).filter(Boolean);

  const scored: Array<{ score: number; item: LessonIndexItem; matchedQ?: string }> = [];
  for (const it of items) {
    if (bookFilter && it.b !== bookFilter) continue;
    if (genreFilter && !(it.g || "").toLowerCase().includes(genreFilter)) continue;
    const titleLow = `${it.n} ${it.b} ${it.c} ${it.t}`.toLowerCase();
    const qs = it.qs || [];
    let score = 0;
    let matchedQ: string | undefined;
    for (const term of terms) {
      if (titleLow.includes(term)) score += 5;
      if ((it.g || "").toLowerCase().includes(term)) score += 2;
      for (const q of qs) {
        if (q.toLowerCase().includes(term)) {
          score += 3;
          if (!matchedQ) matchedQ = q;
          break;
        }
      }
    }
    if (score > 0) scored.push({ score, item: it, matchedQ });
  }

  scored.sort((a, b) => b.score - a.score || a.item.c - b.item.c);
  const hits = scored.slice(0, limit).map(({ item, matchedQ }) => ({
    book: item.b,
    bookName: item.n,
    chapter: item.c,
    title: item.t,
    genre: item.g || null,
    sampleQuestion: matchedQ || item.qs?.[0] || null,
    ...chapterUrls(item.b, item.c),
  }));
  return { query, totalMatched: scored.length, returned: hits.length, hits };
}

export async function searchScripture(args: Record<string, unknown>, ctx: ExecutionContext) {
  const query = typeof args.query === "string" ? args.query.trim() : "";
  if (query.length < 1) throw new Error("EMPTY_QUERY");
  const bookFilter = args.book ? normalizeBookId(args.book) : "";
  const tRaw = typeof args.testament === "string" ? args.testament.trim().toUpperCase() : "";
  const wantZh = tRaw === "OT" || tRaw === "旧约" ? "旧约" : tRaw === "NT" || tRaw === "新约" ? "新约" : "";
  const limit = Math.min(30, Math.max(1, Number(args.limit) || 12));

  const [index, cuv] = await Promise.all([
    fetchCachedJson<IndexPayload>(`${DATA_ORIGIN}/data/index.json`, ctx),
    fetchCachedJson<Record<string, string[][]>>(`${DATA_ORIGIN}/data/cuv.json`, ctx),
  ]);

  const terms = query.split(/\s+/).filter(Boolean);
  const hits: Array<{
    ref: string; book: string; bookName: string; chapter: number; verse: number; text: string; openUrl: string;
  }> = [];

  for (const b of index.books) {
    if (bookFilter && b.id !== bookFilter) continue;
    if (wantZh && b.testament !== wantZh) continue;
    const chs = cuv[b.id];
    if (!Array.isArray(chs)) continue;
    for (let ci = 0; ci < chs.length; ci++) {
      const verses = chs[ci];
      if (!Array.isArray(verses)) continue;
      for (let vi = 0; vi < verses.length; vi++) {
        const text = verses[vi];
        if (terms.every((t) => text.includes(t))) {
          const ch = ci + 1;
          const v = vi + 1;
          hits.push({
            ref: `${b.id}.${ch}.${v}`,
            book: b.id,
            bookName: b.name,
            chapter: ch,
            verse: v,
            text,
            openUrl: `${DATA_ORIGIN}/app/#/${b.id}/${ch}?tab=bible&v=${v}`,
          });
          if (hits.length >= limit) {
            return { query, translation: "CUV", returned: hits.length, truncated: true, hits };
          }
        }
      }
    }
  }
  return { query, translation: "CUV", returned: hits.length, truncated: false, hits };
}

export async function buildGroupHandout(args: Record<string, unknown>, ctx: ExecutionContext) {
  const book = normalizeBookId(args.book);
  const chapter = normalizePositiveInt(args.chapter, "chapter");
  const format = args.format === "markdown" ? "markdown" : "wechat";
  const includeScripture = args.includeScripture !== false;
  const timeBudgetMin = typeof args.timeBudgetMin === "number" ? args.timeBudgetMin : undefined;

  const [index, lesson, verses] = await Promise.all([
    fetchCachedJson<IndexPayload>(`${DATA_ORIGIN}/data/index.json`, ctx),
    fetchCachedJson<RawLesson>(`${DATA_ORIGIN}/data/lessons/${book}/${chapter}.json`, ctx),
    includeScripture ? fetchCachedJson<string[]>(`${DATA_ORIGIN}/bible/${book}/${chapter}.json`, ctx) : Promise.resolve([]),
  ]);
  const bMeta = index.books.find((x) => x.id === book);
  const unit = book === "PSA" ? "篇" : "章";
  const bName = bMeta ? bMeta.name : book;
  const member = toMemberLesson(book, chapter, lesson, timeBudgetMin);
  const urls = chapterUrls(book, chapter);

  const lines: string[] = [];
  if (format === "markdown") {
    lines.push(`# ${bName} 第 ${chapter} ${unit} · 小组查经预习单（无剧透）`);
    if (member.title) lines.push(`> ${member.title}`);
    lines.push("");
  } else {
    lines.push(`【本次小组查经】${bName} 第 ${chapter} ${unit}`);
    if (member.title) lines.push(`主题：${member.title}`);
    if (timeBudgetMin) lines.push("现场节奏提示：不卡分钟数，神学综合与应用不删");
    lines.push("");
  }

  let qNum = 0;
  for (const step of member.flow) {
    if (!step.questions || !step.questions.length) continue;
    const stage = step.stage || step.kind || "讨论";
    lines.push(format === "markdown" ? `## ${stage}` : `【${stage}】`);
    for (const q of step.questions) {
      qNum += 1;
      const basis = q.textualBasis ? `（${q.textualBasis}）` : "";
      lines.push(`${qNum}. ${q.text}${basis}`);
    }
    lines.push("");
  }

  if (includeScripture && verses.length) {
    lines.push(format === "markdown" ? "## 和合本经文" : "—— 经文（和合本）——");
    verses.forEach((txt, i) => lines.push(`${i + 1} ${txt}`));
    lines.push("");
  }

  lines.push(format === "markdown" ? `在线阅读与分享：[打开查到](${urls.openUrl})` : `在线读经与查经：${urls.openUrl}`);
  return {
    book,
    bookName: bName,
    chapter,
    format,
    spoilerFree: true,
    questionCount: qNum,
    text: lines.join("\n"),
    ...urls,
  };
}

export const MCP_RESOURCES = [
  {
    uri: "chadao://method/inductive",
    name: "查到归纳法查经原则与无剧透铁律",
    description: "观察→解释→神学综合→应用四步法、无剧透边界、常见偏差纠正守则。",
    mimeType: "text/markdown",
  },
  {
    uri: "chadao://books",
    name: "圣经 66 卷目录索引",
    description: "66 卷书 ID、中文名、约别、分类与有课章数 JSON。",
    mimeType: "application/json",
  },
] as const;

export const MCP_RESOURCE_TEMPLATES = [
  {
    uriTemplate: "chadao://lesson/{book}/{chapter}",
    name: "单章无剧透查经大纲",
    description: "按 3 字母书卷 ID 与章号读取无剧透归纳法查经大纲（如 chadao://lesson/JHN/15）。",
    mimeType: "application/json",
  },
] as const;

export const INDUCTIVE_METHOD_MD = `# 查到 · 归纳法查经四步、正统护栏与 AI 工具边界

1. **观察（Observation）**：先看文本实际写了什么（人物、动作、重复词、转折、对比、上下文边界），不急着下结论。
2. **解释（Interpretation）**：按历史—文法字义解经，问作者对初代读者原本想表达什么，结合文体与上下文核对；肯定圣经无误权威与历史真实性，不以“文化已过时”消解创造次序。
3. **神学综合（Theological Synthesis）**：把本章放进整本圣经的救赎主线中，看它如何显明三一神性情并指向基督（此步必须先于应用，防止退化成道德说教）。
4. **应用（Application）**：从福音恩典长出具体真诚的回应；不用世俗心理学话术替代罪、悔改与恩典，涉及婚姻顺服必同讲基督舍己之爱并严守反家暴安全线，顾及单身与无子处境。

## AI 使用「查到」的五条铁律
- **工具只做参考，不做属灵引导**：AI 仅提供经文核对、资料检索与无剧透问题卡片辅助；绝不冒充查经带领者、牧者或心理咨询师，也不替人下神学定论或属灵裁决。
- **严禁剧透**：呈现小组预习或个人读经卡片时，不提前吐出 \`expectedAnswer\`、\`leaderNote\` 或 \`bigIdea\`；一次只呈现 1 个思考问题。
- **经文必核对**：引用经文必须先调 \`get_cuv_verses\` / \`get_verses\` / \`search_scripture\`，不得凭记忆编造节号。
- **严禁代写祷告与领受**：祷告、领受与个人回应只由信徒本人在神面前亲手写下；AI 绝不代拟祷告词、不替用户预填或改写领受总结（仅当用户主动口述原话要求代存时，方可原样投递收件箱）。
- **写操作必确认**：个人日程、笔记、原话领受、收藏一律只走提案收件箱（\`propose_*\`），由用户在「查到」端内亲自确认入库。
`;

export const MCP_PROMPTS = [
  {
    name: "lead_small_group",
    description: "按归纳法四步提供无剧透的经文与讨论题卡片（纯工具辅助，不替代真实小组长与牧者）。",
    arguments: [
      { name: "book", description: "3 字母书卷 ID，如 JHN、LUK、ROM", required: true },
      { name: "chapter", description: "章号", required: true },
      { name: "timeBudgetMin", description: "可选精简尺度（如 30/45，仅用于筛选核心题，现场不限时）", required: false },
    ],
  },
  {
    name: "prep_leader_brief",
    description: "生成组长备课速览资料包：经文脉络、核心张力、防跑偏提醒（辅助资料，不替代个人素读）。",
    arguments: [
      { name: "book", description: "3 字母书卷 ID", required: true },
      { name: "chapter", description: "章号", required: true },
      { name: "timeBudgetMin", description: "可选精简尺度，默认 45", required: false },
    ],
  },
  {
    name: "personal_devotion",
    description: "15 分钟个人安静灵修引导：读经 + 观察/神学综合/应用三步提问 + 留白安静向主祷告。",
    arguments: [
      { name: "book", description: "3 字母书卷 ID", required: true },
      { name: "chapter", description: "章号", required: true },
    ],
  },
  {
    name: "plan_topic_series",
    description: "按现实处境或主题（如焦虑、饶恕、祷告、职场）从 1,189 课中选课并排多周查经日程。",
    arguments: [
      { name: "topic", description: "主题或处境关键词", required: true },
      { name: "weeks", description: "周数，默认 4", required: false },
    ],
  },
] as const;

export function buildPromptMessages(name: string, args: Record<string, unknown>) {
  const book = typeof args.book === "string" ? args.book.trim().toUpperCase() : "JHN";
  const ch = Number(args.chapter) || 1;
  const mins = Number(args.timeBudgetMin) || 45;
  if (name === "lead_small_group") {
    return {
      description: `归纳法无剧透经文与讨论卡片辅助 ${book} ${ch}`,
      messages: [{
        role: "user",
        content: {
          type: "text",
          text:
            `请作为我的「查到」资料检索与无剧透提问辅助工具，帮我对照查考 ${book} 第 ${ch} 章。\n` +
            `定位与边界要求：\n` +
            `1. 仅调用 get_cuv_verses(book="${book}", chapter=${ch}) 和 get_lesson(book="${book}", chapter=${ch}, mode="member", timeBudgetMin=${mins})，绝不以 AI 身份充当查经带领者、牧者或心理咨询师，也不替我下神学裁决或代拟祷告词。\n` +
            `2. 严格遵守零剧透铁律：只呈现和合本原文与「观察 → 解释 → 神学综合 → 应用」卡片问题，每次只列出 1 个问题供我自己在神面前思考回答。\n` +
            `3. 我回答后，仅客观对照原文节号帮我核对经文依据或提示下一题，不越权做属灵定论。`,
        },
      }],
    };
  }
  if (name === "prep_leader_brief") {
    return {
      description: `组长备课资料简报 ${book} ${ch}`,
      messages: [{
        role: "user",
        content: {
          type: "text",
          text:
            `我今晚要带小组查考 ${book} 第 ${ch} 章（请只提供核心题目精简参考，现场不卡分钟数）。\n` +
            `请先调用 get_lesson(book="${book}", chapter=${ch}, mode="leader", timeBudgetMin=${mins}) 和 build_group_handout(book="${book}", chapter=${ch}, format="wechat", timeBudgetMin=${mins})。\n` +
            `请输出两部分：\n` +
            `A. 可直接发微信群的【无剧透预习单】（直接复用 build_group_handout 输出，严禁夹带答案）；\n` +
            `B. 私下给组长的【备课资料速览】：经文上下文脉络、核心张力、需要守住的正统神学护栏（如遇婚姻/创伤经文留意反家暴与不同处境照顾），最终取舍与带组权完全由组长现场按圣灵引导决定。`,
        },
      }],
    };
  }
  if (name === "personal_devotion") {
    return {
      description: `个人灵修 ${book} ${ch}`,
      messages: [{
        role: "user",
        content: {
          type: "text",
          text:
            `请陪我用 15 分钟安静查考灵修 ${book} 第 ${ch} 章。先调用 get_cuv_verses 和 get_lesson(mode="member", timeBudgetMin=30)，` +
            `先呈现经文，再按次序选 1 个观察题、1 个神学综合题（认识这位神是谁、怎样指向基督）与 1 个应用题逐一温和问我（严禁跳过神学综合直接讲道德应用）。` +
            `等我分享后，请留出安静空间，邀请我自己向主祷告并在查到章末亲手写下领受（严格遵守红线：切勿替我代拟祷告词或编造领受总结；仅当我亲口说出自己的领受原话并明确要求代存时，才原样调用 propose_insight 投递收件箱）。`,
        },
      }],
    };
  }
  if (name === "plan_topic_series") {
    const topic = typeof args.topic === "string" && args.topic.trim() ? args.topic.trim() : "祷告";
    const weeks = Math.min(12, Math.max(2, Number(args.weeks) || 4));
    return {
      description: `主题系列排课：${topic}（${weeks} 周）`,
      messages: [{
        role: "user",
        content: {
          type: "text",
          text:
            `请围绕主题「${topic}」帮我们小组规划一个 ${weeks} 周的查经系列。\n` +
            `1. 先调用 search_lessons(query="${topic}", limit=12) 与 search_scripture(query="${topic}", limit=10) 挑选最贴切的 ${weeks} 章。\n` +
            `2. 给出每周书卷章号、为什么选这一章、以及对应的查到直达链接（openUrl）。\n` +
            `3. 如果用户已提供个人授权，询问是否调用 propose_study_plan 将计划写入「查到」待确认收件箱；未授权时附上可直接预填的日程草稿链接（https://cd.askbible.me/app/#/plans?draft=...）。`,
        },
      }],
    };
  }
  throw new Error("UNKNOWN_PROMPT");
}
