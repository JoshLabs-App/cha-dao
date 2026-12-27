/**
 * 查到 AI 提案收件箱（mcp-inbox.ts · 100% Cloudflare D1，零 Supabase）
 * - 自动生成并本地保存高熵个人收件箱令牌（cd_inbox_...），可随时一键重置
 * - 从 chadao-bible.joshlabs.app/v1/inbox 拉取 D1 待确认提案（服务端仅存 SHA-256 哈希）
 * - 同时兼容离线/本地浏览器 Agent 投递的本地提案（localStorage['cd-local-inbox']）
 * - 用户点击「确认入库」后，安全合并写入 UserStore（plans / notes / insights / chapterFavs），并标记提案状态
 */
import type { IndexData } from './content-repo';
import type { UserStore } from './user-store';

const INBOX_API_BASE = 'https://chadao-bible.joshlabs.app/v1/inbox';
const TOKEN_KEY = 'cd-inbox-token';
const LOCAL_INBOX_KEY = 'cd-local-inbox';

export type ProposalKind = 'plan' | 'note' | 'insight' | 'chapter_fav';

export interface McpProposal {
  id: string;
  kind: ProposalKind;
  title: string;
  summary: string;
  payload: Record<string, unknown>;
  status: 'pending' | 'approved' | 'rejected';
  source: string;
  created_at: string;
  localOnly?: boolean;
}

function generateInboxToken(): string {
  const bytes = new Uint8Array(24);
  crypto.getRandomValues(bytes);
  const hex = Array.from(bytes)
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
  return `cd_inbox_${hex}`;
}

export function getOrCreateInboxToken(): string {
  try {
    const existing = localStorage.getItem(TOKEN_KEY);
    if (existing && existing.startsWith('cd_inbox_') && existing.length >= 24) return existing;
    const fresh = generateInboxToken();
    localStorage.setItem(TOKEN_KEY, fresh);
    return fresh;
  } catch {
    return generateInboxToken();
  }
}

export function rotateInboxToken(): string {
  const fresh = generateInboxToken();
  try {
    localStorage.setItem(TOKEN_KEY, fresh);
  } catch {
    /* ignore */
  }
  return fresh;
}

function readLocalInbox(): McpProposal[] {
  try {
    const raw = JSON.parse(localStorage.getItem(LOCAL_INBOX_KEY) || '[]');
    return Array.isArray(raw) ? (raw as McpProposal[]) : [];
  } catch {
    return [];
  }
}

function writeLocalInbox(items: McpProposal[]) {
  try {
    localStorage.setItem(LOCAL_INBOX_KEY, JSON.stringify(items.slice(0, 30)));
  } catch {
    /* ignore */
  }
}

export function enqueueLocalProposal(
  kind: ProposalKind,
  title: string,
  summary: string,
  payload: Record<string, unknown>,
  source = 'agent',
): McpProposal {
  const item: McpProposal = {
    id: `local_${Date.now()}_${Math.random().toString(36).slice(2, 6)}`,
    kind,
    title,
    summary,
    payload,
    status: 'pending',
    source,
    created_at: new Date().toISOString(),
    localOnly: true,
  };
  writeLocalInbox([item, ...readLocalInbox()]);
  return item;
}

export async function fetchPendingProposals(): Promise<{ items: McpProposal[]; token: string; cloudReady: boolean }> {
  const localPending = readLocalInbox().filter((x) => x.status === 'pending');
  const token = getOrCreateInboxToken();
  try {
    const res = await fetch(`${INBOX_API_BASE}?status=pending`, {
      headers: { Authorization: `Bearer ${token}` },
    });
    if (!res.ok) return { items: localPending, token, cloudReady: false };
    const data = (await res.json()) as { items?: McpProposal[] };
    const remote = Array.isArray(data.items) ? data.items : [];
    return { items: [...remote, ...localPending], token, cloudReady: true };
  } catch {
    return { items: localPending, token, cloudReady: false };
  }
}

async function markProposalStatus(proposal: McpProposal, status: 'approved' | 'rejected') {
  if (proposal.localOnly) {
    const list = readLocalInbox().map((x) => (x.id === proposal.id ? { ...x, status } : x));
    writeLocalInbox(list);
    return;
  }
  const token = getOrCreateInboxToken();
  await fetch(`${INBOX_API_BASE}/${encodeURIComponent(proposal.id)}`, {
    method: 'PATCH',
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ status }),
  }).catch(() => {});
}

export async function approveProposal(proposal: McpProposal, store: UserStore, idx?: IndexData | null) {
  const p = proposal.payload || {};
  const bookId = String(p.bookId || p.book || 'JHN').toUpperCase();
  const bk = idx?.books.find((b) => b.id === bookId);
  const bookName = String(p.bookName || bk?.name || bookId);

  if (proposal.kind === 'plan') {
    const id = `plan_${Date.now()}`;
    const startChapter = Math.max(1, Number(p.startChapter) || 1);
    const endChapter = Math.max(startChapter, Number(p.endChapter) || bk?.chapters || startChapter);
    store.put('plans', id, {
      id,
      title: String(p.title || proposal.title || `${bookName} 小组查经`),
      bookId,
      bookName,
      bookShort: bk?.short || bookName.slice(0, 1),
      startChapter,
      endChapter,
      perSession: Math.max(1, Number(p.perSession) || 1),
      weekday: typeof p.weekday === 'number' ? p.weekday : 3,
      startDate: String(p.startDate || new Date().toISOString().slice(0, 10)),
      done: [],
    });
  } else if (proposal.kind === 'note') {
    const chapter = Math.max(1, Number(p.chapter) || 1);
    const verse = Math.max(1, Number(p.verse) || 1);
    const key = store.vk(bookId, chapter, verse);
    store.put('notes', key, {
      key: { book: bookId, chapter, verse },
      text: String(p.text || ''),
    });
  } else if (proposal.kind === 'insight') {
    const chapter = Math.max(1, Number(p.chapter) || 1);
    const id = `ins_${Date.now()}`;
    const kind = p.insightKind === 'christ' || p.kind === 'christ' ? 'christ' : 'light';
    store.put('insights', id, {
      id,
      kind,
      bookId,
      bookName,
      chapter,
      text: String(p.text || ''),
      keep: false,
    });
  } else if (proposal.kind === 'chapter_fav') {
    const chapter = Math.max(1, Number(p.chapter) || 1);
    const key = `${bookId}#${chapter}`;
    store.put('chapterFavs', key, { bookId, bookName, chapter });
  }

  await markProposalStatus(proposal, 'approved');
}

export async function rejectProposal(proposal: McpProposal) {
  await markProposalStatus(proposal, 'rejected');
}
