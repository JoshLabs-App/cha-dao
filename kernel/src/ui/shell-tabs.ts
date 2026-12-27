/**
 * 查到中性 1–7 槽位底栏与抽屉软配置（读取 ./shell-tabs.json，异常时 100% 回退默认配置）
 */
import type { TabId } from '../bridge/contract';
import { icon, type IconName } from './icons';

export interface ShellSlot {
  id: string;
  label: string;
  mode: 'web' | 'external';
  route: string;
  icon: IconName;
  iconSvgPath?: string;
  iconSvgFill?: boolean;
  showLabel?: boolean;
}

export interface ShellDrawerLink {
  id: string;
  label: string;
  caption?: string;
  mode: 'web' | 'external';
  url: string;
  icon?: IconName;
}

export interface ShellTabsConfig {
  schemaVersion: number;
  slots: ShellSlot[];
  drawerLinks: ShellDrawerLink[];
}

export const DEFAULT_SHELL_SLOTS: ShellSlot[] = [
  { id: 'home', label: '今天', mode: 'web', route: '#/', icon: 'home', showLabel: false },
  { id: 'books', label: '书目', mode: 'web', route: '#/books', icon: 'books', showLabel: false },
  { id: 'chapter', label: '当前章', mode: 'web', route: '#/{book}/{chapter}', icon: 'book-open', showLabel: false },
  { id: 'plans', label: '日程', mode: 'web', route: '#/plans', icon: 'calendar', showLabel: false },
  { id: 'me', label: '我的', mode: 'web', route: '#/me', icon: 'user', showLabel: false },
];

export const DEFAULT_DRAWER_LINKS: ShellDrawerLink[] = [
  {
    id: 'method',
    label: '归纳法方法论',
    caption: '十篇公开带领手册与提问库',
    mode: 'external',
    url: 'https://cd.askbible.me/method/',
    icon: 'book-open',
  },
];

let cachedConfig: ShellTabsConfig = {
  schemaVersion: 2,
  slots: DEFAULT_SHELL_SLOTS,
  drawerLinks: DEFAULT_DRAWER_LINKS,
};
let loadStarted = false;

const VALID_ICONS = new Set<IconName>([
  'home', 'books', 'book-open', 'calendar', 'user', 'user-fill', 'search', 'sparkles',
  'share', 'refresh', 'headphones', 'doc-text', 'arrow-up-right', 'star', 'note',
]);

function safeIcon(raw: unknown): IconName {
  return typeof raw === 'string' && VALID_ICONS.has(raw as IconName) ? (raw as IconName) : 'home';
}

function safeSvgPath(raw: unknown): string | undefined {
  if (typeof raw !== 'string') return undefined;
  const s = raw.trim();
  if (!s || s.length > 1000 || /[<>'"`]/.test(s)) return undefined;
  return /^[MmZzLlHhVvCcSsQqTtAa0-9.,+\-\s]+$/.test(s) ? s : undefined;
}

function safeRouteOrUrl(raw: unknown, mode: 'web' | 'external'): string | null {
  if (typeof raw !== 'string') return null;
  const s = raw.trim();
  if (!s) return null;
  if (mode === 'external') {
    return /^https:\/\//i.test(s) ? s : null;
  }
  if (s.startsWith('#/') || (s.startsWith('/') && !s.startsWith('//'))) {
    return s.startsWith('#/') ? s : `#${s}`;
  }
  return null;
}

export function normalizeShellConfig(raw: unknown): ShellTabsConfig {
  if (!raw || typeof raw !== 'object') {
    return { schemaVersion: 2, slots: DEFAULT_SHELL_SLOTS, drawerLinks: DEFAULT_DRAWER_LINKS };
  }
  const obj = raw as { schemaVersion?: unknown; slots?: unknown; drawerLinks?: unknown };
  const slotsOut: ShellSlot[] = [];
  if (Array.isArray(obj.slots)) {
    for (const item of obj.slots) {
      if (!item || typeof item !== 'object') continue;
      const r = item as Record<string, unknown>;
      const id = typeof r.id === 'string' ? r.id.trim() : '';
      const label = typeof r.label === 'string' ? r.label.trim() : '';
      const mode: 'web' | 'external' = r.mode === 'external' ? 'external' : 'web';
      const route = safeRouteOrUrl(r.route, mode);
      if (!id || !label || !route) continue;
      slotsOut.push({
        id,
        label,
        mode,
        route,
        icon: safeIcon(r.icon),
        iconSvgPath: safeSvgPath(r.iconSvgPath),
        iconSvgFill: r.iconSvgFill === true,
        showLabel: r.showLabel === true,
      });
      if (slotsOut.length >= 7) break;
    }
  }

  const linksOut: ShellDrawerLink[] = [];
  if (Array.isArray(obj.drawerLinks)) {
    for (const item of obj.drawerLinks) {
      if (!item || typeof item !== 'object') continue;
      const r = item as Record<string, unknown>;
      const id = typeof r.id === 'string' ? r.id.trim() : '';
      const label = typeof r.label === 'string' ? r.label.trim() : '';
      const mode: 'web' | 'external' = r.mode === 'external' ? 'external' : 'web';
      const url = safeRouteOrUrl(r.url, mode);
      if (!id || !label || !url) continue;
      linksOut.push({
        id,
        label,
        caption: typeof r.caption === 'string' ? r.caption.trim() : undefined,
        mode,
        url,
        icon: safeIcon(r.icon || 'arrow-up-right'),
      });
    }
  }

  return {
    schemaVersion: typeof obj.schemaVersion === 'number' ? obj.schemaVersion : 2,
    slots: slotsOut.length >= 1 ? slotsOut : DEFAULT_SHELL_SLOTS,
    drawerLinks: linksOut.length ? linksOut : DEFAULT_DRAWER_LINKS,
  };
}

export function getShellTabsConfig(): ShellTabsConfig {
  return cachedConfig;
}

export async function loadShellTabsConfig(onLoaded?: () => void): Promise<ShellTabsConfig> {
  if (loadStarted) return cachedConfig;
  loadStarted = true;
  try {
    const res = await fetch('./shell-tabs.json', { cache: 'no-store' });
    if (res.ok) {
      const json = await res.json();
      cachedConfig = normalizeShellConfig(json);
      onLoaded?.();
    }
  } catch {
    /* 缺失或损坏无缝回退默认 5 栏 */
  }
  return cachedConfig;
}

export function resolveSlotHref(slot: ShellSlot, recent?: { b: string; c: number }): string {
  const b = recent?.b || 'JHN';
  const c = recent?.c || 5;
  return slot.route.replace(/\{book\}/g, b).replace(/\{chapter\}/g, String(c));
}

export function resolveTabRoute(tabId: TabId | string, recent?: { b: string; c: number }): string {
  const hit = cachedConfig.slots.find((s) => s.id === tabId && s.mode === 'web');
  if (hit) return resolveSlotHref(hit, recent);
  if (tabId === 'books') return '#/books';
  if (tabId === 'plans') return '#/plans';
  if (tabId === 'me') return '#/me';
  if (tabId === 'chapter') return `#/${recent?.b || 'JHN'}/${recent?.c || 5}`;
  return '#/';
}

export function renderSlotIcon(slot: ShellSlot, size = 27): string {
  if (slot.iconSvgPath) {
    if (slot.iconSvgFill) {
      return `<svg class="cd-ico" width="${size}" height="${size}" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="${slot.iconSvgPath}"/></svg>`;
    }
    return `<svg class="cd-ico" width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="${slot.iconSvgPath}"/></svg>`;
  }
  return icon(slot.icon, size);
}
