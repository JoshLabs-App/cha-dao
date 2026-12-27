/**
 * 讲道模糊搜索（听到资料库公开接口，每 IP 每分钟 240 次，调用方须防抖）
 */
export interface SermonItem {
  k: string;
  t: string;
  s: string;
  d: string;
  b: string;
  audio: boolean;
  url: string;
  tp?: string[];
  hl?: Array<[number, number]>;
}
export interface SermonResult {
  total: number;
  items: SermonItem[];
}

const ENDPOINT = 'https://tingdao-library.joshlabs.app/api/library/suggest';

export async function fetchSermons(q: string, offset: number, signal: AbortSignal, limit = 10): Promise<SermonResult> {
  const u = `${ENDPOINT}?q=${encodeURIComponent(q)}&limit=${limit}&offset=${offset}`;
  const r = await fetch(u, { signal });
  if (!r.ok) throw new Error(`sermon ${r.status}`);
  const j = await r.json();
  return { total: Number(j.total) || 0, items: Array.isArray(j.items) ? j.items : [] };
}
