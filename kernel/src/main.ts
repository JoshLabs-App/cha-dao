/**
 * 查到（01查到）五端同源纯静态内核入口（main.ts）
 */
import './styles/tokens.css';
import './styles/app.css';
import './styles/tingdao-chrome.css';
import './styles/tingdao-audio.css';
import type { TabId } from './bridge/contract';
import { initBridge } from './bridge/web-fallback';
import { ContentRepo, type IndexData } from './data/content-repo';
import { UserStore } from './data/user-store';
import { handleChunkError, installBootGuard, renderRecoveryCard, reportBootFailed, reportBootHealthy } from './updater/boot-guard';
import { restoreViewStateIfAny, startSilentUpdater } from './updater/silent-updater';
import { readAuthReturn } from './shared/email-login/email-login';
import { icon } from './ui/icons';
import {
  getShellTabsConfig,
  loadShellTabsConfig,
  renderSlotIcon,
  resolveSlotHref,
  resolveTabRoute,
} from './ui/shell-tabs';
import { closeOverlay } from './ui/overlay';
import { initTingdaoMiniBar, setActiveReaderChapter } from './ui/tingdao-player';
import { mountHomeView } from './views/home';
import type { PlanDraftOpts } from './views/plans';
import type { ReaderRouteOpts } from './views/reader';

const bridge = initBridge();
installBootGuard(bridge);
const repo = new ContentRepo(bridge);
const store = new UserStore();

function syncNativeMarkers(): void {
  if (!window.__CHADAO_NATIVE__ && typeof window.ChaDaoAndroid?.shellInfo === 'function') {
    try {
      const parsed = JSON.parse(window.ChaDaoAndroid.shellInfo());
      if (parsed && typeof parsed === 'object') window.__CHADAO_NATIVE__ = parsed;
    } catch {
      /* ignore */
    }
  }
  const native = bridge.isNative || Boolean(window.__CHADAO_NATIVE__?.platform);
  if (native) {
    document.documentElement.setAttribute('data-native', '1');
    document.body.setAttribute('data-native', '1');
  }
  const pure =
    Boolean(window.__CHADAO_NATIVE__?.pureWebShell) ||
    document.documentElement.getAttribute('data-pure-web-shell') === '1';
  if (pure) {
    document.documentElement.setAttribute('data-pure-web-shell', '1');
    document.body.setAttribute('data-pure-web-shell', '1');
  }
}

syncNativeMarkers();

function detectEmbedMode(): boolean {
  try {
    const sq = new URLSearchParams(location.search);
    if (/^(1|true)$/i.test(sq.get('embed') || '')) return true;
    const h = location.hash || '';
    const idx = h.indexOf('?');
    if (idx >= 0) {
      const hq = new URLSearchParams(h.slice(idx + 1));
      if (/^(1|true)$/i.test(hq.get('embed') || '')) return true;
    }
  } catch {
    /* ignore */
  }
  return false;
}

function syncEmbedMode(): void {
  const on = detectEmbedMode();
  if (on) {
    document.documentElement.setAttribute('data-embed', '1');
    document.body.setAttribute('data-embed', '1');
  } else {
    document.documentElement.removeAttribute('data-embed');
    document.body.removeAttribute('data-embed');
  }
}

syncEmbedMode();

try {
  const qsTheme = new URLSearchParams(location.search).get('theme');
  const savedTheme = qsTheme === 'light' || qsTheme === 'dark' ? qsTheme : localStorage.getItem('cd-theme');
  if (savedTheme === 'light' || savedTheme === 'dark') {
    document.documentElement.setAttribute('data-theme', savedTheme);
  }
} catch {
  /* ignore */
}

restoreViewStateIfAny();
startSilentUpdater(bridge);

let indexData: IndexData | null = null;
const root = document.getElementById('app')!;

function splitHash(raw: string): { path: string; qs: URLSearchParams } {
  const idx = raw.indexOf('?');
  if (idx < 0) return { path: raw || '#/', qs: new URLSearchParams() };
  return { path: raw.slice(0, idx) || '#/', qs: new URLSearchParams(raw.slice(idx + 1)) };
}

function currentTab(hashPath: string): TabId {
  if (/^#\/?books\b|^#\/?book\//.test(hashPath)) return 'books';
  if (/^#\/?plans\b/.test(hashPath)) return 'plans';
  if (/^#\/?me\b/.test(hashPath)) return 'me';
  if (/^#\/?[1-3A-Za-z]{3}\/\d+/.test(hashPath)) return 'chapter';
  return 'home';
}

function mapSafeRouteToHash(rawRoute: string): string | null {
  const raw = String(rawRoute || '').trim();
  if (!raw) return null;
  if (raw.startsWith('#/')) return raw;
  if (!raw.startsWith('/') || raw.startsWith('//')) return null;

  const hashIdx = raw.indexOf('#/');
  if (hashIdx >= 0) {
    const preHash = raw.slice(0, hashIdx);
    const prePath = (preHash.includes('?') ? preHash.slice(0, preHash.indexOf('?')) : preHash).replace(/\/+$/, '') || '/';
    if (prePath === '/' || prePath === '/web' || prePath === '/app') {
      return raw.slice(hashIdx);
    }
  }

  const cleanRaw = hashIdx >= 0 ? raw.slice(0, hashIdx) : raw;
  const qIdx = cleanRaw.indexOf('?');
  const pathPart = (qIdx >= 0 ? cleanRaw.slice(0, qIdx) : cleanRaw).replace(/\/+$/, '') || '/';
  const queryPart = qIdx >= 0 ? cleanRaw.slice(qIdx) : '';

  if (pathPart === '/' || pathPart === '/web' || pathPart === '/app') return `#/${queryPart}`;
  if (pathPart === '/books' || pathPart === '/web/books' || pathPart === '/app/books') return `#/books${queryPart}`;
  if (pathPart === '/plans' || pathPart === '/web/plans' || pathPart === '/app/plans') return `#/plans${queryPart}`;
  if (pathPart === '/me' || pathPart === '/web/me' || pathPart === '/app/me') return `#/me${queryPart}`;
  if (pathPart === '/search' || pathPart === '/web/search' || pathPart === '/app/search') return `#/search${queryPart}`;

  const shortMatch = pathPart.match(/^\/s\/([1-3][A-Za-z]{2}|[A-Za-z]{3})-?(\d+)(?:\/(live|split|app|read|q))?$/i);
  if (shortMatch) {
    const variant = (shortMatch[3] || '').toLowerCase();
    const tabHint = variant === 'read' ? 'tab=bible' : 'tab=study';
    const sep = queryPart ? '&' : '?';
    return `#/${shortMatch[1].toUpperCase()}/${shortMatch[2]}${queryPart}${sep}${tabHint}`;
  }

  const studyMatch = pathPart.match(/^\/(?:study|cuv)\/([1-3A-Za-z]{3})\/(\d+)$/);
  if (studyMatch) {
    const tabHint = pathPart.startsWith('/cuv/') ? 'tab=bible' : 'tab=study';
    const sep = queryPart ? '&' : '?';
    return `#/${studyMatch[1].toUpperCase()}/${studyMatch[2]}${queryPart}${sep}${tabHint}`;
  }
  const bookStudyMatch = pathPart.match(/^\/(?:study|cuv|book)\/([1-3A-Za-z]{3})$/);
  if (bookStudyMatch) {
    return `#/book/${bookStudyMatch[1].toUpperCase()}${queryPart}`;
  }
  const chMatch = pathPart.match(/^\/([1-3A-Za-z]{3})\/(\d+)$/);
  if (chMatch) {
    return `#/${chMatch[1].toUpperCase()}/${chMatch[2]}${queryPart}`;
  }
  return `#${pathPart}${queryPart}`;
}

function esc(s: string): string {
  return String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]!));
}

function searchBtnHtml(): string {
  return `<a class="cd-icon-btn" href="#/search" aria-label="搜索" title="搜索">${icon('search', 21)}</a>`;
}

/** 对齐《03听到》navLarge：主 Tab 页常驻吸顶粗宋大标题 + 右侧操作钮 */
function renderNavLarge(title: string, rightHtml = ''): string {
  return `<header class="cd-navbar" id="cd-navbar"><h1 class="cd-nav-title-large">${esc(title)}</h1>${rightHtml}</header>`;
}

/** 对齐《03听到》navInline：二级子页单行吸顶返回栏 + 居中标题 + 右侧工具钮 */
function renderNavInline(centerHtml: string, rightHtml = '', backFallback = '#/', compactBack = false): string {
  const backLabel = compactBack ? '' : '<span>返回</span>';
  const sideCls = compactBack ? 'cd-nav-side is-left is-compact' : 'cd-nav-side is-left';
  const rightCls = compactBack ? 'cd-nav-side is-compact' : 'cd-nav-side';
  return `<header class="cd-navbar is-inline" id="cd-navbar"><div class="${sideCls}"><button class="cd-back-btn" type="button" data-nav-back="${esc(backFallback)}" aria-label="返回">${icon('chevron-left', 22)}${backLabel}</button></div><div class="cd-nav-title">${centerHtml}</div><div class="${rightCls}">${rightHtml}</div></header>`;
}

function wireNavBack(fallbackHref: string): void {
  document.querySelector<HTMLElement>('[data-nav-back]')?.addEventListener('click', () => {
    if (history.length > 1) history.back();
    else location.hash = fallbackHref;
  });
}

function syncNavbarScrolled(): void {
  const nav = document.getElementById('cd-navbar');
  if (nav) nav.classList.toggle('is-scrolled', window.scrollY > 4);
}

window.addEventListener('scroll', syncNavbarScrolled, { passive: true });

function renderTabBar(active: TabId): string {
  const recent = store.recent()[0];
  const cfg = getShellTabsConfig();
  return `<nav class="cd-tabbar" aria-label="主导航" data-agent-nav="tabbar">${cfg.slots
    .map((slot) => {
      const href = resolveSlotHref(slot, recent);
      const isExt = slot.mode === 'external';
      const targetAttr = isExt ? ' target="_top" rel="noopener"' : '';
      const activeAttr = !isExt && active === slot.id ? ' aria-current="page"' : '';
      return `<a href="${esc(href)}" data-action="tab-${esc(slot.id)}" data-shell-tab="${esc(slot.id)}" aria-label="${esc(slot.label)}" title="${esc(slot.label)}"${targetAttr}${activeAttr}>${renderSlotIcon(slot, 27)}<span class="cd-sr-only">${esc(slot.label)}</span></a>`;
    })
    .join('')}</nav>`;
}

function wireTabBarHaptics(): void {
  document.querySelectorAll<HTMLAnchorElement>('.cd-tabbar a[data-shell-tab]').forEach((a) => {
    a.addEventListener('click', () => {
      if (bridge.isNative) {
        void bridge.call('shell.haptic', { style: 'selection' }).catch(() => {});
      }
    });
  });
}

function wireKeyboardAvoidance(): void {
  const syncKb = (open: boolean) => {
    if (open) document.body.setAttribute('data-kb-open', '1');
    else document.body.removeAttribute('data-kb-open');
  };
  document.addEventListener('focusin', (e) => {
    const el = e.target as HTMLElement | null;
    if (el && /^(INPUT|TEXTAREA|SELECT)$/i.test(el.tagName)) syncKb(true);
  });
  document.addEventListener('focusout', () => {
    window.setTimeout(() => {
      const el = document.activeElement as HTMLElement | null;
      if (!el || !/^(INPUT|TEXTAREA|SELECT)$/i.test(el.tagName)) syncKb(false);
    }, 80);
  });
  const vv = window.visualViewport;
  if (vv) {
    let baseH = vv.height;
    vv.addEventListener('resize', () => {
      if (vv.height > baseH) baseH = vv.height;
      syncKb(baseH - vv.height > 140);
    });
  }
}

function parsePlanDraft(qs: URLSearchParams): PlanDraftOpts | undefined {
  const draft = (qs.get('draft') || '').trim();
  if (!draft) return undefined;
  const m = draft.match(/^([1-3]?[A-Za-z]{2,3})(?::(\d+)(?:-(\d+))?)?$/);
  if (!m) return undefined;
  return {
    bookId: m[1].toUpperCase(),
    startChapter: m[2] ? Number(m[2]) : undefined,
    endChapter: m[3] ? Number(m[3]) : m[2] ? Number(m[2]) : undefined,
    weekday: qs.has('wd') ? Number(qs.get('wd')) : undefined,
    perSession: qs.has('per') ? Number(qs.get('per')) : undefined,
    title: qs.get('title') || undefined,
  };
}

let renderSeq = 0;
let hasRenderedOnce = false;
let prevRouteKey = '';

function prefersReducedMotion(): boolean {
  try {
    return window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  } catch {
    return false;
  }
}

function runWithViewTransition(animate: boolean, updateDom: () => void | Promise<void>): Promise<void> {
  const doc = document as Document & {
    startViewTransition?: (cb: () => void | Promise<void>) => { finished: Promise<void> };
  };
  if (animate && !prefersReducedMotion() && typeof doc.startViewTransition === 'function') {
    const html = document.documentElement;
    html.classList.add('cd-vt');
    try {
      const vt = doc.startViewTransition(updateDom);
      return vt.finished.catch(() => {}).finally(() => {
        html.classList.remove('cd-vt');
      });
    } catch {
      html.classList.remove('cd-vt');
    }
  }
  return Promise.resolve(updateDom());
}

async function renderRoute() {
  syncNativeMarkers();
  syncEmbedMode();
  closeOverlay();
  const seq = ++renderSeq;
  if (!indexData) {
    try {
      indexData = await repo.index();
    } catch (err) {
      if (seq !== renderSeq) return;
      renderRecoveryCard(err instanceof Error ? err.message : '离线课程索引加载失败，请检查网络后重试');
      reportBootFailed(bridge, err instanceof Error ? err.message : 'index_load_failed');
      return;
    }
  }
  if (seq !== renderSeq) return;

  try {
    const { path, qs } = splitHash(location.hash || '#/');
    const tab = currentTab(path);
    void bridge.call('shell.setTab', { tab });

    const chMatch = path.match(/^#\/?([1-3A-Za-z]{3})\/(\d+)/);
    if (chMatch) {
      const bk = indexData.books.find((b) => b.id === chMatch[1].toUpperCase());
      const ch = Number(chMatch[2]);
      if (bk && ch >= 1 && ch <= bk.chapters) {
        const routeOpts: ReaderRouteOpts = {
          tab: qs.get('tab') === 'study' ? 'study' : qs.get('tab') === 'bible' ? 'bible' : undefined,
          verse: qs.get('v') ? Number(qs.get('v')) || undefined : undefined,
          mode: qs.get('mode') === 'live' ? 'live' : undefined,
          fromAskBible: qs.get('from') === 'askbible',
          askBibleRef: qs.get('ref') || undefined,
        };
        const { loadReaderData, mountReaderView } = await import('./views/reader');
        if (seq !== renderSeq) return;
        const preloaded = await loadReaderData(bk, ch, repo);
        if (seq !== renderSeq) return;

        const nextRouteKey = `${bk.id}/${ch}`;
        const shouldTransition = hasRenderedOnce && prevRouteKey !== nextRouteKey;
        await runWithViewTransition(shouldTransition, () => {
          if (seq !== renderSeq) return;
          document.getElementById('sheet')?.remove();
          root.innerHTML = `<div class="cd-frame is-reader">${renderNavInline(
            `<button type="button" class="cd-nav-picker-btn" id="cd-nav-picker">${esc(bk.name)} ${ch}${icon('chevron-down', 14)}</button>`,
            `<div id="cd-nav-reader-tools" class="cd-ch-tools"></div>`,
            `#/book/${bk.id}`,
            true,
          )}<main class="cd-shell is-reader" id="cd-stage" data-route="${tab}"></main></div>${renderTabBar(tab)}`;
          wireTabBarHaptics();
          wireNavBack(`#/book/${bk.id}`);
          const stage = document.getElementById('cd-stage')!;
          if (shouldTransition && !routeOpts.verse) window.scrollTo(0, 0);
          syncNavbarScrolled();
          setActiveReaderChapter(bk.id, ch);
          void mountReaderView(stage, indexData!, bk, ch, repo, store, bridge, routeOpts, preloaded);
        });
        hasRenderedOnce = true;
        prevRouteKey = nextRouteKey;
        reportBootHealthy(bridge);
        return;
      }
    }

    setActiveReaderChapter();
    const nextRouteKey = path;
    const shouldTransition = hasRenderedOnce && prevRouteKey !== nextRouteKey;
    await runWithViewTransition(shouldTransition, async () => {
      if (seq !== renderSeq) return;
      document.getElementById('sheet')?.remove();

      if (/^#\/?search\b/.test(path)) {
        const { mountSearchView } = await import('./views/search');
        if (seq !== renderSeq) return;
        root.innerHTML = `<div class="cd-frame">${renderNavInline('搜索', '', '#/')}<main class="cd-shell" id="cd-stage" data-route="search"></main></div>${renderTabBar(tab)}`;
        wireTabBarHaptics();
        wireNavBack('#/');
        const stage = document.getElementById('cd-stage')!;
        if (shouldTransition) window.scrollTo(0, 0);
        syncNavbarScrolled();
        mountSearchView(stage, indexData!, repo, qs.get('q') || '');
        return;
      }

      const navHtml =
        tab === 'books'
          ? renderNavLarge('书目', searchBtnHtml())
          : tab === 'plans'
            ? renderNavLarge('日程', searchBtnHtml())
            : tab === 'me'
              ? renderNavLarge('我的')
              : renderNavLarge('查到', searchBtnHtml());

      root.innerHTML = `<div class="cd-frame">${navHtml}<main class="cd-shell" id="cd-stage" data-route="${tab}"></main></div>${renderTabBar(tab)}`;
      wireTabBarHaptics();
      const stage = document.getElementById('cd-stage')!;
      if (shouldTransition) window.scrollTo(0, 0);
      syncNavbarScrolled();

      if (tab === 'books') {
        const { mountCatalogPage } = await import('./ui/bible-catalog');
        if (seq !== renderSeq) return;
        const recent = store.recent()[0];
        const bid = path.match(/^#\/?book\/([1-3A-Za-z]{3})/)?.[1].toUpperCase();
        mountCatalogPage(stage, recent ? { bookId: recent.b, chapter: recent.c } : null, bridge, bid);
      } else if (tab === 'plans') {
        const { mountPlansView } = await import('./views/plans');
        if (seq !== renderSeq) return;
        mountPlansView(stage, indexData!, store, bridge, parsePlanDraft(qs));
      } else if (tab === 'me') {
        const { mountMeView } = await import('./views/me');
        if (seq !== renderSeq) return;
        await mountMeView(stage, store, bridge, indexData!, qs.get('inbox') === '1');
      } else {
        mountHomeView(stage, indexData!, store, bridge, repo);
      }
    });
    hasRenderedOnce = true;
    prevRouteKey = nextRouteKey;
    reportBootHealthy(bridge);
  } catch (err) {
    if (handleChunkError(bridge, err)) return;
    const msg = err instanceof Error ? err.message : 'render_route_failed';
    reportBootFailed(bridge, msg);
    if (!hasRenderedOnce) renderRecoveryCard(msg);
  }
}

bridge.on('shell.tabSelected', (data) => {
  const tab = (data as { tab?: TabId | string } | null)?.tab;
  if (!tab) return;
  location.hash = resolveTabRoute(tab, store.recent()[0]);
});

bridge.on('shell.openRoute', (data) => {
  const raw = (data as { route?: string } | null)?.route;
  if (!raw) return;
  // 寻到借登录回来 / 邮件确认页「返回 App」：有票据就兑换，不换页
  const ticket = readAuthReturn(raw);
  if (ticket !== null) {
    if (ticket) void import('./views/email-login').then((m) => m.signInWithTicket(bridge, ticket));
    return;
  }
  const mapped = mapSafeRouteToHash(raw);
  if (mapped && mapped !== location.hash) {
    location.hash = mapped;
  }
});

bridge.on('shell.backPressed', () => {
  if (closeOverlay()) return;
  if (document.getElementById('sheet')) {
    document.getElementById('sheet')?.remove();
    return;
  }
  const hash = location.hash || '#/';
  if (hash !== '#/' && hash !== '#') {
    history.back();
    return;
  }
  void bridge.call('shell.exitApp');
});

window.addEventListener('hashchange', () => void renderRoute());
window.addEventListener('chadao:signed-in', () => void renderRoute());
// 上次发了登录邮件、App 却被系统收掉：回来接着等
if (bridge.isNative && localStorage.getItem('chadao.pending-email-login.v1')) {
  void import('./views/email-login').then((m) => m.resumeEmailLogin(bridge));
}
wireKeyboardAvoidance();
initTingdaoMiniBar();

const winIdle = window as Window & { requestIdleCallback?: (cb: () => void, opts?: { timeout: number }) => number };
const loadAgent = () => {
  void import('./agent/webmcp').then(({ installWebMcpAgent }) => installWebMcpAgent(() => indexData, store, bridge));
};
if (typeof winIdle.requestIdleCallback === 'function') winIdle.requestIdleCallback(loadAgent, { timeout: 1500 });
else window.setTimeout(loadAgent, 800);

void (async () => {
  await store.hydrateNativeStorageIfNeeded(bridge);
  await store.migrateLegacyNativeIfNeeded(bridge);
  await loadShellTabsConfig(() => {
    const existingNav = document.querySelector('.cd-tabbar');
    if (existingNav && hasRenderedOnce) {
      const { path } = splitHash(location.hash || '#/');
      existingNav.outerHTML = renderTabBar(currentTab(path));
      wireTabBarHaptics();
    }
  });
  await renderRoute();
})();
