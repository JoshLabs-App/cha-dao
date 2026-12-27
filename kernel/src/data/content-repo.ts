/**
 * 查到统一内容仓库（content-repo.ts）
 * 原生壳通过 /local-content/* 0ms 直读随包/已下载离线资源；
 * Web / PWA 走 /data/*、/bible/*、/bible-en/*（由 sw.js 离线缓存）。
 */
import type { ChaDaoBridge } from '../bridge/contract';

export interface BookMeta {
  id: string;
  name: string;
  short: string;
  group: string;
  testament: string;
  chapters: number;
  les: number[];
}

export interface IndexData {
  n: number;
  books: BookMeta[];
  t: Record<string, string>;
}

export interface BookMetaPayload {
  h: Record<string, Array<{ v: number; zh: string }>>;
  p: Record<string, unknown>;
}

export interface LessonQuestion {
  number?: number;
  text: string;
  textualBasis?: string;
  expectedAnswer?: string;
  leaderNote?: string;
  stage?: string;
}

export interface LessonSection {
  stage: string;
  title?: string;
  questions?: LessonQuestion[];
}

export interface LessonData {
  id?: string;
  title: string;
  bigIdea?: string;
  objectives?: string[];
  context?: {
    immediate?: string;
    book?: string;
    canonical?: string;
    historicalBackground?: string[];
  };
  structure?: Array<{ label?: string; verses?: string; summary?: string; rationale?: string }>;
  passage: {
    book: string;
    start: { chapter: number; verse?: number };
    end?: { chapter: number; verse?: number };
  };
  readingMode?: string;
  flow: LessonSection[];
}

const INDEX_CACHE_PREFIX = 'cd-idx-cache-v2:';

function normalizeIndex(d: Partial<IndexData>): IndexData {
  return {
    n: d.n || 0,
    books: (d.books || []).map((b) => ({ ...b, les: Array.isArray(b.les) ? b.les : [] })),
    t: d.t || {},
  };
}

function getRemoteSiteBase(): string {
  const raw = window.__CHADAO_NATIVE__?.siteBase;
  if (typeof raw === 'string' && /^https:\/\/[a-z0-9.-]+$/i.test(raw.trim())) {
    return raw.trim().replace(/\/+$/, '');
  }
  return 'https://cd.askbible.me';
}

export class ContentRepo {
  private cache = new Map<string, Promise<unknown>>();
  private base: string;
  private idxRefreshed = false;

  constructor(bridge: ChaDaoBridge) {
    this.base = bridge.contentBaseUrl;
  }

  private getJson<T>(url: string, fallbackUrl?: string): Promise<T> {
    if (!this.cache.has(url)) {
      this.cache.set(
        url,
        fetch(url)
          .then((r) => {
            if (!r.ok) throw new Error(`HTTP ${r.status}: ${url}`);
            return r.json();
          })
          .catch((err) => {
            if (!fallbackUrl) throw err;
            return fetch(fallbackUrl).then((r) => {
              if (!r.ok) throw new Error(`HTTP ${r.status}: ${fallbackUrl}`);
              return r.json();
            });
          })
      );
    }
    return this.cache.get(url) as Promise<T>;
  }

  private readCachedIndex(key: string): IndexData | null {
    try {
      const raw = localStorage.getItem(key);
      if (!raw) return null;
      const parsed = JSON.parse(raw) as Partial<IndexData>;
      if (parsed && Array.isArray(parsed.books) && parsed.books.length > 0) {
        return normalizeIndex(parsed);
      }
    } catch {
      /* ignore */
    }
    return null;
  }

  private writeCachedIndex(key: string, data: IndexData): void {
    try {
      if (data.books.length > 0) {
        localStorage.setItem(key, JSON.stringify(data));
      }
    } catch {
      /* ignore */
    }
  }

  index(): Promise<IndexData> {
    const cacheKey = `${INDEX_CACHE_PREFIX}${this.base || 'web'}`;
    const url = `${this.base}/data/index.json`;
    const fallback = this.base ? `${getRemoteSiteBase()}/data/index.json` : undefined;

    const cached = this.readCachedIndex(cacheKey);
    if (cached) {
      if (!this.idxRefreshed) {
        this.idxRefreshed = true;
        window.setTimeout(() => {
          void fetch(url)
            .then((r) => (r.ok ? r.json() : null))
            .catch(() => (fallback ? fetch(fallback).then((r) => (r.ok ? r.json() : null)) : null))
            .then((fresh) => {
              if (fresh && Array.isArray((fresh as IndexData).books) && (fresh as IndexData).books.length > 0) {
                const norm = normalizeIndex(fresh as IndexData);
                this.writeCachedIndex(cacheKey, norm);
                this.cache.set(url, Promise.resolve(norm));
              }
            })
            .catch(() => {});
        }, 2500);
      }
      return Promise.resolve(cached);
    }

    return this.getJson<IndexData>(url, fallback).then((d) => {
      const norm = normalizeIndex(d);
      this.writeCachedIndex(cacheKey, norm);
      return norm;
    });
  }

  lesson(bookId: string, chapter: number): Promise<LessonData> {
    const rel = `/data/lessons/${bookId}/${chapter}.json`;
    if (!this.base) return this.getJson<LessonData>(rel);
    // 原生壳：线上优先、3 秒取不到（离线 / 弱网）回落安装包自带课件。原来本地优先，
    // 修订过的课在 App 里要等发商店新版才变（全系标准第 4 节，D-364）。
    const remote = `${getRemoteSiteBase()}${rel}`;
    const key = `remote-first:${remote}`;
    if (!this.cache.has(key)) {
      const ctrl = new AbortController();
      const timer = window.setTimeout(() => ctrl.abort(), 3000);
      this.cache.set(
        key,
        fetch(remote, { signal: ctrl.signal, cache: 'no-cache' })
          .then((r) => {
            if (!r.ok) throw new Error(`HTTP ${r.status}: ${remote}`);
            return r.json() as Promise<LessonData>;
          })
          .catch(() => this.getJson<LessonData>(`${this.base}${rel}`))
          .finally(() => window.clearTimeout(timer))
      );
    }
    return this.cache.get(key) as Promise<LessonData>;
  }

  verses(bookId: string, chapter: number, lang: 'cuv' | 'web' = 'cuv'): Promise<string[]> {
    const dir = lang === 'web' ? 'bible-en' : 'bible';
    const fallback = this.base ? `${getRemoteSiteBase()}/${dir}/${bookId}/${chapter}.json` : undefined;
    return this.getJson<string[] | { verses?: string[] }>(`${this.base}/${dir}/${bookId}/${chapter}.json`, fallback).then((d) =>
      Array.isArray(d) ? d : Array.isArray(d?.verses) ? d.verses : []
    );
  }

  headings(): Promise<Record<string, Record<string, Array<{ v: number; zh: string }>>>> {
    const fallback = this.base ? `${getRemoteSiteBase()}/data/headings.json` : undefined;
    return this.getJson(`${this.base}/data/headings.json`, fallback);
  }

  paragraphs(): Promise<Record<string, Record<string, unknown>>> {
    const fallback = this.base ? `${getRemoteSiteBase()}/data/paragraphs.json` : undefined;
    return this.getJson(`${this.base}/data/paragraphs.json`, fallback);
  }

  bookMeta(bookId: string): Promise<BookMetaPayload> {
    const bid = bookId.toUpperCase();
    const url = `${this.base}/data/meta/${bid}.json`;
    if (!this.cache.has(url)) {
      const fallback = this.base ? `${getRemoteSiteBase()}/data/meta/${bid}.json` : undefined;
      const p = fetch(url)
        .then((r) => {
          if (!r.ok) throw new Error(`HTTP ${r.status}`);
          return r.json() as Promise<BookMetaPayload>;
        })
        .catch(() => {
          if (fallback) {
            return fetch(fallback).then((r) => {
              if (!r.ok) throw new Error(`HTTP ${r.status}`);
              return r.json() as Promise<BookMetaPayload>;
            });
          }
          throw new Error('no meta fallback');
        })
        .catch(async (): Promise<BookMetaPayload> => {
          const [allH, allP] = await Promise.all([
            this.headings().catch(() => ({} as Record<string, Record<string, Array<{ v: number; zh: string }>>>)),
            this.paragraphs().catch(() => ({} as Record<string, Record<string, unknown>>)),
          ]);
          return { h: allH?.[bid] || {}, p: allP?.[bid] || {} };
        });
      this.cache.set(url, p);
    }
    return this.cache.get(url) as Promise<BookMetaPayload>;
  }

  fullCuv(): Promise<Record<string, string[][]>> {
    const fallback = this.base ? `${getRemoteSiteBase()}/data/cuv.json` : undefined;
    return this.getJson(`${this.base}/data/cuv.json`, fallback);
  }

  /** 静默预取单章经文与课程数据（命中缓存时零请求，失败静默忽略） */
  prefetchChapter(bk: BookMeta, ch: number, includeEn = false): void {
    if (ch < 1 || ch > bk.chapters) return;
    void this.verses(bk.id, ch, 'cuv').catch(() => {});
    if (includeEn) void this.verses(bk.id, ch, 'web').catch(() => {});
    if (bk.les.includes(ch)) void this.lesson(bk.id, ch).catch(() => {});
    void this.bookMeta(bk.id).catch(() => {});
  }

  /** 利用浏览器空闲时间（requestIdleCallback）预取相邻上一课/下一课，实现 0ms 无白闪切课 */
  prefetchAdjacent(idx: IndexData, bk: BookMeta, ch: number, includeEn = false): () => void {
    const targets: Array<{ bk: BookMeta; ch: number }> = [];
    const bookIdx = idx.books.findIndex((b) => b.id === bk.id);

    if (ch < bk.chapters) {
      targets.push({ bk, ch: ch + 1 });
    } else if (bookIdx >= 0 && bookIdx + 1 < idx.books.length) {
      targets.push({ bk: idx.books[bookIdx + 1], ch: 1 });
    }

    if (ch > 1) {
      targets.push({ bk, ch: ch - 1 });
    } else if (bookIdx > 0) {
      const prevBk = idx.books[bookIdx - 1];
      targets.push({ bk: prevBk, ch: prevBk.chapters });
    }

    const nextLessonCh = bk.les.find((c) => c > ch);
    if (nextLessonCh && nextLessonCh !== ch + 1) {
      targets.push({ bk, ch: nextLessonCh });
    }

    if (!targets.length) return () => {};

    let cancelled = false;
    const run = () => {
      if (cancelled) return;
      for (const t of targets) {
        this.prefetchChapter(t.bk, t.ch, includeEn);
      }
    };

    const win = window as Window & {
      requestIdleCallback?: (cb: () => void, opts?: { timeout: number }) => number;
      cancelIdleCallback?: (id: number) => void;
    };

    if (typeof win.requestIdleCallback === 'function') {
      const idleId = win.requestIdleCallback(run, { timeout: 1500 });
      return () => {
        cancelled = true;
        win.cancelIdleCallback?.(idleId);
      };
    }

    const timerId = window.setTimeout(run, 260);
    return () => {
      cancelled = true;
      window.clearTimeout(timerId);
    };
  }
}
