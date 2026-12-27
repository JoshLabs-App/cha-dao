/**
 * 查到统一用户数据与双向同步仓库（user-store.ts）
 * - 本机优先：localStorage['cd-user']（固定同源 Origin 下热更零丢失）
 * - 兼容老版原生数据一次性无损导入（bridge.call('sys.importLegacyData')）
 * - 100% 兼容现有 Supabase public.chadao_sync_documents 双端形状（iOS 2001秒 / Android 毫秒）
 */
import type { ChaDaoBridge } from '../bridge/contract';

export type UserField =
  | 'chapterFavs'
  | 'visits'
  | 'insights'
  | 'plans'
  | 'notes'
  | 'highlights'
  | 'favorites'
  | 'questions';

export interface UserRecord {
  updated: number;
  [k: string]: unknown;
}

export interface UserDataBlob {
  f: Record<UserField, Record<string, UserRecord>>;
  deleted: Record<string, number>;
}

const KEY = 'cd-user';
const LEGACY_DONE_KEY = 'cd-legacy-migrated-v1';
const RECENT_KEY = 'cd-recent';
const FIELDS: UserField[] = [
  'chapterFavs',
  'visits',
  'insights',
  'plans',
  'notes',
  'highlights',
  'favorites',
  'questions',
];

const TOMB: Record<UserField, string> = {
  chapterFavs: 'chfav:',
  visits: 'visit:',
  insights: 'insight:',
  plans: 'plan:',
  notes: 'note:',
  highlights: 'hl:',
  favorites: 'fav:',
  questions: 'q:',
};

export interface RecentVisit {
  b: string;
  n: string;
  c: number;
  t: number;
}

export class UserStore {
  private data: UserDataBlob;
  private listeners = new Set<() => void>();
  private nativeBridge: ChaDaoBridge | null = null;
  private mirrorTimer: number | null = null;

  constructor() {
    this.data = this.load();
  }

  attachBridge(bridge: ChaDaoBridge) {
    this.nativeBridge = bridge.isNative ? bridge : null;
  }

  private load(): UserDataBlob {
    try {
      const parsed = JSON.parse(localStorage.getItem(KEY) || 'null');
      if (parsed && parsed.f) {
        for (const f of FIELDS) parsed.f[f] = parsed.f[f] || {};
        parsed.deleted = parsed.deleted || {};
        return parsed as UserDataBlob;
      }
    } catch {
      /* ignore */
    }
    const f = {} as Record<UserField, Record<string, UserRecord>>;
    for (const k of FIELDS) f[k] = {};
    return { f, deleted: {} };
  }

  private save(mirrorNative = true) {
    try {
      localStorage.setItem(KEY, JSON.stringify(this.data));
    } catch {
      /* ignore */
    }
    if (mirrorNative && this.nativeBridge) {
      if (this.mirrorTimer) window.clearTimeout(this.mirrorTimer);
      const bridgeRef = this.nativeBridge;
      this.mirrorTimer = window.setTimeout(() => {
        this.mirrorTimer = null;
        void bridgeRef.call('storage.set', { key: 'cd-user', value: JSON.stringify(this.data) }).catch(() => {});
      }, 500);
    }
    for (const fn of this.listeners) {
      try { fn(); } catch { /* ignore */ }
    }
  }

  onChange(fn: () => void): () => void {
    this.listeners.add(fn);
    return () => this.listeners.delete(fn);
  }

  vk(book: string, chapter: number, verse: number): string {
    return `${book}-${chapter}-${verse}`;
  }

  all(field: UserField): Record<string, UserRecord> {
    return this.data.f[field];
  }

  get(field: UserField, key: string): UserRecord | undefined {
    return this.data.f[field][key];
  }

  put(field: UserField, key: string, rec: Omit<UserRecord, 'updated'>) {
    this.data.f[field][key] = { ...rec, updated: Date.now() };
    delete this.data.deleted[TOMB[field] + key];
    this.save();
  }

  del(field: UserField, key: string) {
    if (!this.data.f[field][key]) return;
    delete this.data.f[field][key];
    this.data.deleted[TOMB[field] + key] = Date.now();
    this.save();
  }

  recent(): RecentVisit[] {
    try {
      return JSON.parse(localStorage.getItem(RECENT_KEY) || '[]');
    } catch {
      return [];
    }
  }

  recordVisit(bookId: string, bookName: string, chapter: number, hasStudy: boolean) {
    const list = this.recent().filter((x) => !(x.b === bookId && x.c === chapter));
    list.unshift({ b: bookId, n: bookName, c: chapter, t: Date.now() });
    try {
      localStorage.setItem(RECENT_KEY, JSON.stringify(list.slice(0, 16)));
    } catch {
      /* ignore */
    }
    const key = `${bookId}#${chapter}`;
    const existing = this.get('visits', key);
    if (!existing || Date.now() - existing.updated > 1_800_000) {
      this.put('visits', key, { bookId, bookName, chapter, hasStudy });
    }
  }

  async hydrateNativeStorageIfNeeded(bridge: ChaDaoBridge): Promise<boolean> {
    this.attachBridge(bridge);
    if (!bridge.isNative) return false;
    try {
      const res = await bridge.call<{ ok?: boolean; value?: string | null }>('storage.get', { key: 'cd-user' });
      if (!res?.ok || typeof res.value !== 'string' || !res.value.trim()) return false;
      const parsed = JSON.parse(res.value) as Partial<UserDataBlob> | null;
      if (!parsed?.f || typeof parsed.f !== 'object') return false;
      let changed = false;
      for (const field of FIELDS) {
        const src = parsed.f[field];
        if (!src || typeof src !== 'object') continue;
        for (const [k, v] of Object.entries(src)) {
          if (!v || typeof v !== 'object') continue;
          const updated = typeof v.updated === 'number' ? v.updated : 0;
          const cur = this.data.f[field][k];
          const tomb = this.data.deleted[TOMB[field] + k] ?? 0;
          if (tomb >= updated) continue;
          if (!cur || cur.updated < updated) {
            this.data.f[field][k] = { ...v, updated: updated || Date.now() };
            changed = true;
          }
        }
      }
      if (parsed.deleted && typeof parsed.deleted === 'object') {
        for (const [tk, ts] of Object.entries(parsed.deleted)) {
          if (typeof ts === 'number' && (this.data.deleted[tk] ?? 0) < ts) {
            this.data.deleted[tk] = ts;
            changed = true;
          }
        }
      }
      if (changed) {
        this.save(false);
      }
      return changed;
    } catch {
      return false;
    }
  }

  async migrateLegacyNativeIfNeeded(bridge: ChaDaoBridge): Promise<boolean> {
    if (!bridge.isNative) return false;
    try {
      if (localStorage.getItem(LEGACY_DONE_KEY) === '1') return false;
      const res = await bridge.call<{
        imported?: boolean;
        raw?: Record<string, unknown>;
        data?: Record<string, unknown>;
        userdata?: Record<string, unknown>;
      }>('sys.importLegacyData');
      localStorage.setItem(LEGACY_DONE_KEY, '1');
      const payload = res?.raw || res?.data || res?.userdata;
      if (!res?.imported || !payload) return false;
      this.mergeRawLegacy(payload);
      return true;
    } catch {
      return false;
    }
  }

  private normalizeLegacyTimestamp(rawUpdated: unknown): number {
    if (typeof rawUpdated !== 'number' || !Number.isFinite(rawUpdated) || rawUpdated <= 0) {
      return Date.now();
    }
    // iOS ReferenceDate (2001-01-01 起算秒数) -> Unix 毫秒
    if (rawUpdated < 1_000_000_000) return Math.round((rawUpdated + 978_307_200) * 1000);
    // Unix 秒 -> Unix 毫秒
    if (rawUpdated < 10_000_000_000) return Math.round(rawUpdated * 1000);
    return Math.round(rawUpdated);
  }

  private mergeRawLegacy(raw: Record<string, unknown>) {
    let changed = false;
    for (const field of FIELDS) {
      const src = raw[field];
      if (!src || typeof src !== 'object') continue;
      if (Array.isArray(src)) {
        src.forEach((item, idx) => {
          if (!item || typeof item !== 'object') return;
          const rec = item as Record<string, unknown>;
          const b = typeof rec.bookId === 'string' ? rec.bookId : typeof rec.book === 'string' ? rec.book : '';
          const c = typeof rec.chapter === 'number' ? rec.chapter : 0;
          const v = typeof rec.verse === 'number' ? rec.verse : 0;
          const derivedKey =
            (typeof rec.id === 'string' && rec.id) ||
            (typeof rec.key === 'string' && rec.key) ||
            (b && c && v ? `${b}-${c}-${v}` : b && c ? `${b}#${c}` : `legacy_${idx}`);
          const updated = this.normalizeLegacyTimestamp(rec.updated ?? rec.updatedAt ?? rec.createdAt);
          const cur = this.data.f[field][derivedKey];
          if (!cur || cur.updated < updated) {
            this.data.f[field][derivedKey] = { ...rec, updated };
            changed = true;
          }
        });
      } else {
        for (const [k, v] of Object.entries(src as Record<string, Record<string, unknown>>)) {
          if (!v || typeof v !== 'object') continue;
          const updated = this.normalizeLegacyTimestamp(v?.updated ?? v?.updatedAt);
          const cur = this.data.f[field][k];
          if (!cur || cur.updated < updated) {
            this.data.f[field][k] = { ...v, updated };
            changed = true;
          }
        }
      }
    }
    if (changed) this.save();
  }
}
