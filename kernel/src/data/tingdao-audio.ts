/**
 * 查到 × 听到（03听到）按章关联音频索引加载与深链构造（纯数据层）
 */
import type { ChaDaoBridge } from '../bridge/contract';

export interface TingdaoLesson {
  k: string;
  t: string;
  s: string;
  u: string;
  b?: string;
  ts?: number;
  en?: number;
  d?: number;
  st?: number;
}

export interface TingdaoQuestionClip {
  k: string;
  t: string;
  s: string;
  u: string;
  en?: number;
  sec?: number;
  tl?: string;
}

export interface TingdaoChapterBucket {
  total: number;
  ls: TingdaoLesson[];
  qClips?: Record<string, TingdaoQuestionClip>;
}

export interface TingdaoBookIndex {
  bk: string;
  enBk: string;
  chapters: Record<string, TingdaoChapterBucket>;
  bookLessons: TingdaoLesson[];
}

export interface ChapterTingdaoResult {
  mode: 'chapter' | 'book' | 'none';
  bookKey: string;
  enBookKey: string;
  total: number;
  lessons: TingdaoLesson[];
  bookLessons: TingdaoLesson[];
  qClips: Record<string, TingdaoQuestionClip>;
}

const REMOTE_DATA_ORIGIN = 'https://cd.askbible.me';
const TINGDAO_WEB_ORIGIN = 'https://td.askbible.me';
const SESSION_PREFIX = 'cd-td-bk-v2:';
const memCache = new Map<string, Promise<TingdaoBookIndex | null>>();

function readSessionBook(bookId: string): TingdaoBookIndex | null {
  try {
    const raw = sessionStorage.getItem(`${SESSION_PREFIX}${bookId}`);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as TingdaoBookIndex;
    if (parsed && typeof parsed === 'object' && parsed.chapters) return parsed;
  } catch {
    /* ignore */
  }
  return null;
}

function writeSessionBook(bookId: string, data: TingdaoBookIndex): void {
  try {
    sessionStorage.setItem(`${SESSION_PREFIX}${bookId}`, JSON.stringify(data));
  } catch {
    /* ignore */
  }
}

export function fetchBookTingdaoIndex(bookId: string, bridge: ChaDaoBridge): Promise<TingdaoBookIndex | null> {
  const bid = bookId.toUpperCase();
  if (!memCache.has(bid)) {
    const cached = readSessionBook(bid);
    if (cached) {
      memCache.set(bid, Promise.resolve(cached));
    } else {
      const url = bridge.isNative
        ? `${REMOTE_DATA_ORIGIN}/data/tingdao/${bid}.json`
        : `/data/tingdao/${bid}.json`;
      const p = fetch(url)
        .then((res) => (res.ok ? (res.json() as Promise<TingdaoBookIndex>) : null))
        .then((data) => {
          if (data && typeof data === 'object' && data.chapters) {
            writeSessionBook(bid, data);
            return data;
          }
          return null;
        })
        .catch(() => null);
      memCache.set(bid, p);
    }
  }
  return memCache.get(bid)!;
}

function prioritizeBookLessons(bookId: string, chapter: number, raw: TingdaoLesson[]): TingdaoLesson[] {
  if (raw.length <= 1) return raw;
  const bid = bookId.toUpperCase();
  let boostRe: RegExp | null = null;
  if (bid === 'GEN') {
    if (chapter <= 11) boostRe = /一至十一|概论|亚伯|挪亚/;
    else if (chapter <= 24) boostRe = /亚伯拉罕/;
    else if (chapter <= 36) boostRe = /雅各|以撒/;
    else boostRe = /约瑟/;
  }
  if (!boostRe) return raw;
  return [...raw].sort((a, b) => Number(boostRe!.test(b.t)) - Number(boostRe!.test(a.t)));
}

export async function loadChapterTingdao(
  bookId: string,
  chapter: number,
  bridge: ChaDaoBridge,
): Promise<ChapterTingdaoResult> {
  const book = await fetchBookTingdaoIndex(bookId, bridge);
  if (!book) {
    return { mode: 'none', bookKey: '', enBookKey: '', total: 0, lessons: [], bookLessons: [], qClips: {} };
  }
  const bucket = book.chapters?.[String(chapter)];
  const rawBookLessons = Array.isArray(book.bookLessons) ? book.bookLessons : [];
  const bookLessons = prioritizeBookLessons(bookId, chapter, rawBookLessons);
  const qClips = bucket?.qClips && typeof bucket.qClips === 'object' ? bucket.qClips : {};

  if (bucket && Array.isArray(bucket.ls) && bucket.ls.length > 0) {
    return {
      mode: 'chapter',
      bookKey: book.bk || '',
      enBookKey: book.enBk || '',
      total: bucket.total || bucket.ls.length,
      lessons: bucket.ls,
      bookLessons,
      qClips,
    };
  }
  if (bookLessons.length > 0) {
    return {
      mode: 'book',
      bookKey: book.bk || '',
      enBookKey: book.enBk || '',
      total: bookLessons.length,
      lessons: bookLessons,
      bookLessons,
      qClips,
    };
  }
  return {
    mode: 'none',
    bookKey: book.bk || '',
    enBookKey: book.enBk || '',
    total: 0,
    lessons: [],
    bookLessons: [],
    qClips,
  };
}

export function buildTingdaoLessonUrl(
  lesson: TingdaoLesson,
  bookId: string,
  chapter: number,
  seekSec = 0,
): string {
  const qs = [
    `l=${encodeURIComponent(lesson.k)}`,
    'from=chadao',
    `ref=${encodeURIComponent(`${bookId}.${chapter}`)}`,
  ];
  if (seekSec > 3) qs.push(`t=${Math.floor(seekSec)}`);
  if (lesson.en) qs.push('en=1');
  if (lesson.ts) qs.push('open=transcript');
  return `${TINGDAO_WEB_ORIGIN}/?${qs.join('&')}`;
}

export function buildTingdaoBookUrl(
  bookKey: string,
  bookName: string,
  bookId: string,
  chapter: number,
): string {
  const target = bookKey
    ? `b=${encodeURIComponent(bookKey)}&ch=${chapter}`
    : `q=${encodeURIComponent(bookName)}`;
  return `${TINGDAO_WEB_ORIGIN}/?${target}&from=chadao&ref=${encodeURIComponent(`${bookId}.${chapter}`)}`;
}
