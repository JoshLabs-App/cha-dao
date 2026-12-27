/**
 * 查到浏览器 Agent & WebMCP 语义接管桥（agent/webmcp.ts）
 * - 暴露 window.__chadaoAgent 供浏览器 Agent / 脚本语义化读取状态与触发安全导航/提案
 * - 若宿主浏览器支持原生 WebMCP（navigator.modelContext.registerTool），自动注册对应语义工具
 * - 严禁绕过用户确认直接篡改个人数据：写意图统一进入两阶段提案收件箱或预填草稿
 */
import type { ChaDaoBridge } from '../bridge/contract';
import type { IndexData } from '../data/content-repo';
import {
  enqueueLocalProposal,
  fetchPendingProposals,
  type ProposalKind,
} from '../data/mcp-inbox';
import type { UserStore } from '../data/user-store';

export interface ChaDaoAgentApi {
  version: string;
  getState: () => {
    hash: string;
    theme: string;
    platform: string;
    planCount: number;
    noteCount: number;
    insightCount: number;
    chapterFavCount: number;
  };
  openChapter: (book: string, chapter: number, opts?: { tab?: 'bible' | 'study'; verse?: number; mode?: 'live' | 'default' }) => { ok: boolean; hash: string };
  openPlanDraft: (opts: { book: string; startChapter?: number; endChapter?: number; weekday?: number; perSession?: number; title?: string }) => { ok: boolean; hash: string };
  openInbox: () => { ok: boolean; hash: string };
  setTheme: (mode: 'light' | 'dark') => { ok: boolean; theme: string };
  proposeLocal: (kind: ProposalKind, title: string, summary: string, payload: Record<string, unknown>) => { ok: boolean; proposalId: string; reviewHash: string };
  listPendingProposals: () => ReturnType<typeof fetchPendingProposals>;
}

declare global {
  interface Window {
    __chadaoAgent?: ChaDaoAgentApi;
  }
}

interface WebMcpNavigator {
  modelContext?: {
    registerTool?: (tool: {
      name: string;
      description: string;
      inputSchema: Record<string, unknown>;
      execute: (args: Record<string, unknown>) => Promise<unknown> | unknown;
    }) => void;
  };
}

export function installWebMcpAgent(
  _getIndex: () => IndexData | null,
  store: UserStore,
  bridge: ChaDaoBridge,
) {
  const api: ChaDaoAgentApi = {
    version: '1.0.0',
    getState() {
      return {
        hash: location.hash || '#/',
        theme: document.documentElement.getAttribute('data-theme') || 'light',
        platform: bridge.platform,
        planCount: Object.keys(store.all('plans')).length,
        noteCount: Object.keys(store.all('notes')).length,
        insightCount: Object.keys(store.all('insights')).length,
        chapterFavCount: Object.keys(store.all('chapterFavs')).length,
      };
    },
    openChapter(book, chapter, opts) {
      const b = String(book || 'JHN').trim().toUpperCase();
      const c = Math.max(1, Math.floor(Number(chapter) || 1));
      const qs = new URLSearchParams();
      if (opts?.tab) qs.set('tab', opts.tab);
      if (opts?.verse && opts.verse > 0) qs.set('v', String(Math.floor(opts.verse)));
      if (opts?.mode === 'live') qs.set('mode', 'live');
      const q = qs.toString();
      const hash = `#/${b}/${c}${q ? `?${q}` : ''}`;
      location.hash = hash;
      return { ok: true, hash };
    },
    openPlanDraft(opts) {
      const b = String(opts.book || 'JHN').trim().toUpperCase();
      const s = Math.max(1, Math.floor(Number(opts.startChapter) || 1));
      const e = Math.max(s, Math.floor(Number(opts.endChapter) || s));
      const qs = new URLSearchParams();
      qs.set('draft', `${b}:${s}-${e}`);
      if (typeof opts.weekday === 'number') qs.set('wd', String(opts.weekday));
      if (typeof opts.perSession === 'number') qs.set('per', String(opts.perSession));
      if (opts.title) qs.set('title', opts.title);
      const hash = `#/plans?${qs.toString()}`;
      location.hash = hash;
      return { ok: true, hash };
    },
    openInbox() {
      const hash = '#/me?inbox=1';
      location.hash = hash;
      return { ok: true, hash };
    },
    setTheme(mode) {
      const next = mode === 'dark' ? 'dark' : 'light';
      document.documentElement.setAttribute('data-theme', next);
      try { localStorage.setItem('cd-theme', next); } catch { /* ignore */ }
      void bridge.call('shell.setTheme', { mode: next });
      return { ok: true, theme: next };
    },
    proposeLocal(kind, title, summary, payload) {
      const item = enqueueLocalProposal(kind, title, summary, payload, 'webmcp');
      return { ok: true, proposalId: item.id, reviewHash: '#/me?inbox=1' };
    },
    listPendingProposals() {
      return fetchPendingProposals();
    },
  };

  window.__chadaoAgent = api;

  // 若宿主浏览器支持原生 WebMCP（navigator.modelContext），自动注册语义动作
  const mc = (navigator as unknown as WebMcpNavigator).modelContext;
  if (mc && typeof mc.registerTool === 'function') {
    const defs = [
      {
        name: 'chadao_get_state',
        description: '读取当前「查到」页面路由、主题与个人统计状态',
        inputSchema: { type: 'object', properties: {} },
        execute: () => api.getState(),
      },
      {
        name: 'chadao_open_chapter',
        description: '在「查到」内导航到指定书卷章号，并可切换圣经/查经标签或定位节号',
        inputSchema: {
          type: 'object',
          required: ['book', 'chapter'],
          properties: {
            book: { type: 'string' },
            chapter: { type: 'integer' },
            tab: { type: 'string', enum: ['bible', 'study'] },
            verse: { type: 'integer' },
            mode: { type: 'string', enum: ['live', 'default'] },
          },
        },
        execute: (a: Record<string, unknown>) =>
          api.openChapter(String(a.book || 'JHN'), Number(a.chapter) || 1, {
            tab: a.tab === 'study' ? 'study' : a.tab === 'bible' ? 'bible' : undefined,
            verse: typeof a.verse === 'number' ? a.verse : undefined,
            mode: a.mode === 'live' ? 'live' : undefined,
          }),
      },
      {
        name: 'chadao_open_plan_draft',
        description: '打开「查到」查经日程并预填排期草稿，由用户确认保存',
        inputSchema: {
          type: 'object',
          required: ['book'],
          properties: {
            book: { type: 'string' },
            startChapter: { type: 'integer' },
            endChapter: { type: 'integer' },
            weekday: { type: 'integer' },
            perSession: { type: 'integer' },
            title: { type: 'string' },
          },
        },
        execute: (a: Record<string, unknown>) =>
          api.openPlanDraft({
            book: String(a.book || 'JHN'),
            startChapter: typeof a.startChapter === 'number' ? a.startChapter : undefined,
            endChapter: typeof a.endChapter === 'number' ? a.endChapter : undefined,
            weekday: typeof a.weekday === 'number' ? a.weekday : undefined,
            perSession: typeof a.perSession === 'number' ? a.perSession : undefined,
            title: typeof a.title === 'string' ? a.title : undefined,
          }),
      },
    ];
    for (const d of defs) {
      try {
        mc.registerTool(d);
      } catch {
        /* 忽略不支持或重复注册 */
      }
    }
  }
}
