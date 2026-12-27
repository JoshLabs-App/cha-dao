import { handleMcpRequest } from "./mcp";
import { handleInboxHttp } from "./mcp-inbox";

// 「查到」版权译本代理
//
// App 只跟这个 Worker 说话，两把 key 留在 secret 里，不进客户端。
//
//   GET /v1/verses?v=niv&book=JHN&ch=3&from=1&to=40
//     → { v, book, ch, from, verses: [...], copyright, publisher }
//
// **为什么按节区间取而不是整章**：NIV 那边没有「一次拿回整章逐节文本」的端点，
// 整章接口返回的是一大段连排文本、不带节号，所以逐节文本只能一节一个请求。
// Workers 免费档单次请求最多 50 个子请求，而诗篇 119 有 176 节——整章必爆。
// 客户端本地有和合本、知道每章多少节，自己切成几段来要就行（最多 5 段）。
//
// ESV 那边一次就能拿回带节号的整章 HTML，所以它其实只用 1 个子请求，
// 这里照样按区间切，纯粹是为了两边接口形状一致。

export interface Env {
  YVP_APP_KEY?: string;   // YouVersion Platform API（NIV）
  ESV_API_KEY?: string;   // Crossway 官方 API（ESV）
  DB?: D1Database;        // Cloudflare D1（chadao-sync：AI 提案收件箱）
}

/** 一次最多给多少节。留 10 个子请求的余量给重试和 verses 列表。 */
const MAX_SPAN = 40;

/** 边缘缓存多久。经文不会变，缓久一点既省上游配额也快。
 *  注意：这是**代理这一层**的缓存，客户端仍然不落盘、不批量缓存版权译本。 */
const CACHE_TTL = 60 * 60 * 24 * 30;

/** 缓存键的版本。改了「什么样的结果可以进缓存」就加一，旧条目不再被读到、到期自然消失。
 *  2 = 2026-12-23：此前上游限流 / 报错时的残缺经文也会被缓存 30 天，那批条目一律作废。 */
const CACHE_KEY_VERSION = 2;

/** 一次请求里，临时失败的节最多补取几次。40 节 + 6 次补取 + 缓存读写，留在免费档 50 个子请求以内。 */
const RETRY_BUDGET = 6;
const RETRY_DELAY_MS = 250;

/** 上游「暂时取不到」而不是「没有这一节」：限流、超时、服务器错、鉴权失效。 */
function isUpstreamFailure(status: number): boolean {
  return status === 401 || status === 403 || status === 408 || status === 425 || status === 429 || status >= 500;
}

type Version = {
  id: string;
  provider: "youversion" | "esv" | "askbible";
  remoteId?: string;
  copyright: string;
  publisher: string;
};

const VERSIONS: Record<string, Version> = {
  niv: {
    id: "niv",
    provider: "youversion",
    remoteId: "111",
    copyright:
      "Scripture quotations taken from The Holy Bible, New International Version® NIV®. " +
      "Copyright © 1973, 1978, 1984, 2011 by Biblica, Inc.™ Used by permission. All rights reserved worldwide.",
    publisher: "https://www.biblica.com",
  },
  esv: {
    id: "esv",
    provider: "esv",
    copyright:
      "Scripture quotations are from the ESV® Bible (The Holy Bible, English Standard Version®), © 2001 Crossway.",
    publisher: "https://www.esv.org",
  },

  // 当代译本 / 中文标准译本。Josh 2026-09-24：「1 要」。
  //
  // 这四个**在 `YVP_APP_KEY` 的授权目录里**（实测 36 / 1392 / 43 / 312 都返回 200），
  // 走的是和 NIV 同一条官方 API，比下面和修那条转发链路可靠。
  ccbs: {
    id: "ccbs",
    provider: "youversion",
    remoteId: "36",
    copyright:
      "《圣经·当代译本》Chinese Contemporary Bible. Copyright © 1979, 2005, 2007, 2011, 2022 " +
      "by Biblica, Inc.® Used by permission. All rights reserved worldwide.",
    publisher: "https://www.biblica.com",
  },
  ccbt: {
    id: "ccbt",
    provider: "youversion",
    remoteId: "1392",
    copyright:
      "《聖經·當代譯本》Chinese Contemporary Bible. Copyright © 1979, 2005, 2007, 2011, 2023 " +
      "by Biblica, Inc.® Used by permission. All rights reserved worldwide.",
    publisher: "https://www.biblica.com",
  },
  csbs: {
    id: "csbs",
    provider: "youversion",
    remoteId: "43",
    copyright: "《中文标准译本》Chinese Standard Bible® © 2011 Global Bible Initiative. 蒙允许使用。",
    publisher: "https://www.globalbibleinitiative.org",
  },
  csbt: {
    id: "csbt",
    provider: "youversion",
    remoteId: "312",
    copyright: "《中文標準譯本》Chinese Standard Bible® © 2011 Global Bible Initiative. 蒙允許使用。",
    publisher: "https://www.globalbibleinitiative.org",
  },

  // 和合本修订版（RCUV，2010）。Josh 2026-09-24：「我需要新版和合本 增加」。
  //
  // ⚠️ **这两个走的不是 YouVersion 官方 API**。实测我们那把 `YVP_APP_KEY`
  // 只覆盖 NIV(111) 和 5 个中文译本（36 / 43 / 312 / 1392 / 3354），
  // 和修（139 繁 / 140 简）打过去一律 404 —— 它不在这把 key 的授权目录里。
  // 唯一能拿到它的现成路子是 AskBible 那套抓页实现（430 行，线上跑着）。
  // 与其在这里再抄一份，不如把请求转过去：抓页只在一个地方存在，
  // bible.com 改版时只修 AskBible。代价是这两个版本依赖 askbible.me 在线。
  // 授权状态见 01AskBible/docs/授权登记.md，Josh 已确认和修是授权的。
  rcuvs: {
    id: "rcuvs",
    provider: "askbible",
    remoteId: "140",
    copyright: "《和合本修订版》© 2006, 2010, 2017 香港圣经公会 Hong Kong Bible Society. 蒙允许使用。",
    publisher: "https://www.hkbs.org.hk",
  },
  rcuvt: {
    id: "rcuvt",
    provider: "askbible",
    remoteId: "139",
    copyright: "《和合本修訂版》© 2006, 2010, 2017 香港聖經公會 Hong Kong Bible Society. 蒙允許使用。",
    publisher: "https://www.hkbs.org.hk",
  },
};

/** ESV 的接口按英文书名查，不认 GEN/JHN 这种 ID。表照搬 AskBible 的 esv.ts。 */
const ESV_BOOK_NAMES: Record<string, string> = {
  GEN: "Genesis", EXO: "Exodus", LEV: "Leviticus", NUM: "Numbers", DEU: "Deuteronomy",
  JOS: "Joshua", JDG: "Judges", RUT: "Ruth", "1SA": "1 Samuel", "2SA": "2 Samuel",
  "1KI": "1 Kings", "2KI": "2 Kings", "1CH": "1 Chronicles", "2CH": "2 Chronicles",
  EZR: "Ezra", NEH: "Nehemiah", EST: "Esther", JOB: "Job", PSA: "Psalms",
  PRO: "Proverbs", ECC: "Ecclesiastes", SNG: "Song of Solomon", ISA: "Isaiah",
  JER: "Jeremiah", LAM: "Lamentations", EZK: "Ezekiel", DAN: "Daniel", HOS: "Hosea",
  JOL: "Joel", AMO: "Amos", OBA: "Obadiah", JON: "Jonah", MIC: "Micah", NAM: "Nahum",
  HAB: "Habakkuk", ZEP: "Zephaniah", HAG: "Haggai", ZEC: "Zechariah", MAL: "Malachi",
  MAT: "Matthew", MRK: "Mark", LUK: "Luke", JHN: "John", ACT: "Acts", ROM: "Romans",
  "1CO": "1 Corinthians", "2CO": "2 Corinthians", GAL: "Galatians", EPH: "Ephesians",
  PHP: "Philippians", COL: "Colossians", "1TH": "1 Thessalonians", "2TH": "2 Thessalonians",
  "1TI": "1 Timothy", "2TI": "2 Timothy", TIT: "Titus", PHM: "Philemon", HEB: "Hebrews",
  JAS: "James", "1PE": "1 Peter", "2PE": "2 Peter", "1JN": "1 John", "2JN": "2 John",
  "3JN": "3 John", JUD: "Jude", REV: "Revelation",
};

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, HEAD, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type",
};

function json(body: unknown, status = 200, extra: Record<string, string> = {}, headOnly = false): Response {
  return new Response(headOnly ? null : JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": `public, max-age=${CACHE_TTL}`,
      ...CORS,
      ...extra,
    },
  });
}

function fail(message: string, status: number): Response {
  return new Response(JSON.stringify({ error: message }), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store", ...CORS },
  });
}

// MARK: - NIV（YouVersion Platform API）

/**
 * 并发取节。上游一节一个请求，开 8 路并发，比串行快一个数量级。
 *
 * 每一节只有三种结果：取到了、上游明确说没有这一节（留 null）、暂时取不到。
 * 暂时取不到的补取一次；还不行就整段报错——**绝不把残缺的一段当成功返回**，
 * 否则它会被缓存 30 天，客户端还会把「少了后半段」当成「这章就这么短」。
 */
async function loadYouVersion(
  env: Env, remoteId: string, book: string, ch: number, from: number, to: number,
): Promise<(string | null)[]> {
  const key = env.YVP_APP_KEY?.trim();
  if (!key) throw new Error("YVP_APP_KEY 没配");

  const nums: number[] = [];
  for (let n = from; n <= to; n += 1) nums.push(n);
  const out: (string | null)[] = new Array(nums.length).fill(null);

  /** 取一节。返回 true = 有了确定的结果（取到，或上游明确没有这一节）；false = 暂时取不到。 */
  const loadOne = async (i: number): Promise<boolean> => {
    const url =
      `https://api.youversion.com/v1/bibles/${encodeURIComponent(remoteId)}` +
      `/passages/${encodeURIComponent(`${book}.${ch}.${nums[i]}`)}?content-type=text`;
    try {
      const res = await fetch(url, {
        headers: { "X-YVP-App-Key": key, Accept: "application/json" },
      });
      if (isUpstreamFailure(res.status)) return false;
      // 404 等 = 这一节不存在（章末尾算多了，或这个译本本来就没有），不是错误，留 null 让上层处理
      if (!res.ok) return true;
      const body = (await res.json()) as { content?: unknown };
      const text = typeof body.content === "string" ? body.content.trim() : "";
      if (text) out[i] = text;
      return true;
    } catch {
      // 断网、超时、返回的不是 JSON：都算暂时取不到
      return false;
    }
  };

  const failed: number[] = [];
  let cursor = 0;
  const worker = async () => {
    for (;;) {
      const i = cursor;
      cursor += 1;
      if (i >= nums.length) return;
      if (!(await loadOne(i))) failed.push(i);
    }
  };
  await Promise.all([0, 1, 2, 3, 4, 5, 6, 7].map(worker));

  if (failed.length > RETRY_BUDGET) {
    throw new Error(`上游暂时取不到经文（${failed.length} 节失败），请稍后再试`);
  }
  if (failed.length > 0) {
    await new Promise((r) => setTimeout(r, RETRY_DELAY_MS));
    const again = await Promise.all(failed.map((i) => loadOne(i)));
    const still = again.filter((ok) => !ok).length;
    if (still > 0) throw new Error(`上游暂时取不到经文（${still} 节失败），请稍后再试`);
  }
  return out;
}

// MARK: - 和修（转给 AskBible）

/**
 * 整章取一次再切区间。
 *
 * AskBible 那个接口一次就返回整章，而客户端是按 ≤40 节的区间来要的
 * （那是为了迁就 NIV 一节一个上游请求的限制）。如果每个区间都去打一次，
 * 诗篇 119 冷缓存时要打 5 次同样的上游。所以这里**按章**再缓一层：
 * 第一个区间把整章取回来放进边缘缓存，后面几个区间直接命中。
 */
async function loadAskBible(
  remoteId: string, book: string, ch: number, from: number, to: number,
): Promise<(string | null)[]> {
  const chapterKey = new Request(
    `https://chadao-bible.joshlabs.app/_chapter/${remoteId}/${book}/${ch}`,
  );
  const cache = caches.default;

  let rows: { verse: number; text: string }[] | null = null;
  const hit = await cache.match(chapterKey);
  if (hit) {
    rows = ((await hit.json()) as { verses?: typeof rows }).verses ?? null;
  } else {
    const res = await fetch(
      "https://askbible.me/api/mobile/bible/youversion/chapter" +
        `?versionId=${encodeURIComponent(remoteId)}&bookId=${encodeURIComponent(book)}&chapter=${ch}`,
      { headers: { Accept: "application/json" } },
    );
    if (!res.ok) throw new Error(`上游 ${res.status}`);
    const body = (await res.json()) as { ok?: boolean; verses?: { verse: number; text: string }[] };
    if (!body.ok || !body.verses?.length) throw new Error("上游没有返回经文");
    rows = body.verses;
    await cache.put(
      chapterKey,
      new Response(JSON.stringify({ verses: rows }), {
        headers: {
          "Content-Type": "application/json; charset=utf-8",
          "Cache-Control": `public, max-age=${CACHE_TTL}`,
        },
      }),
    );
  }

  const byVerse = new Map(rows!.map((r) => [Number(r.verse), String(r.text || "").trim()]));
  const out: (string | null)[] = [];
  for (let n = from; n <= to; n += 1) out.push(byVerse.get(n) || null);
  return out;
}

// MARK: - ESV（Crossway 官方 API）

function decodeEntities(raw: string): string {
  return raw
    .replace(/&nbsp;/g, " ").replace(/&quot;/g, '"').replace(/&#39;/g, "'")
    .replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&");
}

function stripHtml(raw: string): string {
  return decodeEntities(
    String(raw || "")
      .replace(/<\s*br\s*\/?\s*>/gi, " ")
      .replace(/<[^>]+>/g, "")
      .replace(/\s+/g, " ")
      .trim(),
  );
}

/** ESV 一次返回整章 HTML，节号在 `class="verse-num"` / `"chapter-num"` 里。 */
function parseEsvHtml(html: string): Map<number, string> {
  const rows = new Map<number, string>();
  const re =
    /<(?:span|b)[^>]*class="[^"]*(?:chapter-num|verse-num)[^"]*"[^>]*>(?:<sup[^>]*>)?(?:\d+:)?(\d+)(?:<\/sup>)?[^<]*<\/(?:span|b)>([\s\S]*?)(?=<(?:span|b)[^>]*class="[^"]*(?:chapter-num|verse-num)[^"]*"|$)/gi;
  for (const m of html.matchAll(re)) {
    const n = Number(m[1]);
    const text = stripHtml(m[2] || "");
    if (Number.isInteger(n) && n > 0 && text) rows.set(n, text);
  }
  return rows;
}

async function loadEsv(
  env: Env, book: string, ch: number, from: number, to: number,
): Promise<(string | null)[]> {
  const key = env.ESV_API_KEY?.trim();
  if (!key) throw new Error("ESV_API_KEY 没配");
  const name = ESV_BOOK_NAMES[book];
  if (!name) throw new Error(`ESV 不认识书卷 ${book}`);

  const url =
    `https://api.esv.org/v3/passage/html/?q=${encodeURIComponent(`${name} ${ch}`)}` +
    "&include-passage-references=false&include-verse-numbers=true&include-first-verse-numbers=true" +
    "&include-footnotes=false&include-footnote-body=false&include-headings=false" +
    "&include-short-copyright=false&include-copyright=false";
  const res = await fetch(url, { headers: { Authorization: `Token ${key}`, Accept: "application/json" } });
  if (!res.ok) throw new Error(`ESV 上游 ${res.status}`);
  const body = (await res.json()) as { passages?: unknown };
  const html = Array.isArray(body.passages) && typeof body.passages[0] === "string" ? body.passages[0] : "";
  if (!html) throw new Error("ESV 返回空");

  const rows = parseEsvHtml(html);
  const out: (string | null)[] = [];
  for (let n = from; n <= to; n += 1) out.push(rows.get(n) ?? null);
  return out;
}

// MARK: - 入口

export default {
  async fetch(req: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    const url = new URL(req.url);
    if (url.pathname === "/mcp") return handleMcpRequest(req, env, ctx);
    if (url.pathname === "/v1/inbox" || url.pathname.startsWith("/v1/inbox/")) {
      return handleInboxHttp(req, env, url);
    }

    if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });
    const isHead = req.method === "HEAD";
    if (req.method !== "GET" && !isHead) return fail("只支持 GET / HEAD", 405);

    if (url.pathname === "/" || url.pathname === "/v1/versions") {
      return json({
        versions: Object.values(VERSIONS).map((v) => ({
          id: v.id, copyright: v.copyright, publisher: v.publisher,
        })),
        maxSpan: MAX_SPAN,
      }, 200, {}, isHead);
    }

    if (url.pathname !== "/v1/verses") return fail("没有这个路径", 404);

    const vid = (url.searchParams.get("v") || "").trim().toLowerCase();
    const version = VERSIONS[vid];
    if (!version) return fail(`不支持的版本 ${vid || "（空）"}`, 400);

    const book = (url.searchParams.get("book") || "").trim().toUpperCase();
    const ch = Number(url.searchParams.get("ch"));
    const from = Number(url.searchParams.get("from") || "1");
    const to = Number(url.searchParams.get("to") || String(from + MAX_SPAN - 1));

    if (!book || !ESV_BOOK_NAMES[book]) return fail(`不认识的书卷 ${book || "（空）"}`, 400);
    if (!Number.isInteger(ch) || ch < 1) return fail("章号不对", 400);
    if (!Number.isInteger(from) || !Number.isInteger(to) || from < 1 || to < from) return fail("节区间不对", 400);
    if (to - from + 1 > MAX_SPAN) return fail(`一次最多 ${MAX_SPAN} 节`, 400);

    // 边缘缓存：经文不变，命中就不碰上游
    const cacheKey = new Request(
      `https://chadao-bible.joshlabs.app/v1/verses?v=${vid}&book=${book}&ch=${ch}&from=${from}&to=${to}` +
        `&ck=${CACHE_KEY_VERSION}`,
      req,
    );
    const cache = caches.default;
    const hit = await cache.match(cacheKey);
    if (hit) {
      if (isHead) return new Response(null, { status: hit.status, headers: hit.headers });
      return hit;
    }

    let verses: (string | null)[];
    try {
      verses = version.provider === "esv"
        ? await loadEsv(env, book, ch, from, to)
        : version.provider === "askbible"
          ? await loadAskBible(version.remoteId!, book, ch, from, to)
          : await loadYouVersion(env, version.remoteId!, book, ch, from, to);
    } catch (e) {
      return fail(String((e as Error)?.message || e), 502);
    }

    // 走到这里的一定是完整结果：上游暂时取不到的情况已经在上面报错返回（不缓存）。
    // 末尾连续的 null 是「这章没这么多节」，截掉；中间的 null 保留成空串占位
    while (verses.length > 0 && verses[verses.length - 1] === null) verses.pop();
    if (verses.length === 0) return fail("上游没有返回经文", 404);

    const fullRes = json({
      v: vid,
      book,
      ch,
      from,
      verses: verses.map((t) => t ?? ""),
      copyright: version.copyright,
      publisher: version.publisher,
    });
    ctx.waitUntil(cache.put(cacheKey, fullRes.clone()));
    if (isHead) return new Response(null, { status: fullRes.status, headers: fullRes.headers });
    return fullRes;
  },
};
