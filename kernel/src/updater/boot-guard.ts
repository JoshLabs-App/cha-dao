/**
 * 查到静态内核启动守护与跨版本分包自愈（boot-guard.ts）
 *
 * 1. 监听 vite:preloadError、资源加载错误与未捕获运行时异常；
 * 2. 60 秒滑动窗口内最多自动重载 2 次，超限展示纯净兜底恢复界面（零硬编码色值/零 Emoji）；
 * 3. 首帧真实渲染完成后再通知原生壳 pack.bootHealthy，崩溃时立刻发 pack.bootFailed 熔断回滚。
 */
import type { ChaDaoBridge } from '../bridge/contract';

const RELOAD_KEY = 'cd-chunk-reload-v1';
const RELOAD_WINDOW_MS = 60_000;
const MAX_AUTO_RELOAD = 2;

let healthySent = false;
let failedSent = false;
let guardInstalled = false;

function readReloadState(): { count: number; ts: number } {
  try {
    const raw = sessionStorage.getItem(RELOAD_KEY);
    if (!raw) return { count: 0, ts: Date.now() };
    const parsed = JSON.parse(raw) as { count?: number; ts?: number };
    const ts = typeof parsed.ts === 'number' ? parsed.ts : 0;
    if (Date.now() - ts > RELOAD_WINDOW_MS) return { count: 0, ts: Date.now() };
    return { count: typeof parsed.count === 'number' ? parsed.count : 0, ts };
  } catch {
    return { count: 0, ts: Date.now() };
  }
}

function tryAutoReload(bridge: ChaDaoBridge, reason: string): boolean {
  const st = readReloadState();
  if (st.count >= MAX_AUTO_RELOAD) {
    reportBootFailed(bridge, reason);
    renderRecoveryCard(reason);
    return false;
  }
  try {
    sessionStorage.setItem(RELOAD_KEY, JSON.stringify({ count: st.count + 1, ts: st.ts || Date.now() }));
  } catch {
    /* ignore */
  }
  window.setTimeout(() => location.reload(), 180);
  return true;
}

export function renderRecoveryCard(reason: string): void {
  const root = document.getElementById('app');
  if (!root) return;
  const safeReason = String(reason || '页面加载遇到异常').slice(0, 120).replace(/[<>&"]/g, '');
  root.innerHTML = `
    <main class="cd-shell">
      <section class="cd-card" style="margin-top:calc(24px + max(env(safe-area-inset-top, 0px), var(--cd-safe-top, 0px)));display:grid;gap:12px">
        <h2 style="margin:0;font-size:1.125rem;color:var(--cd-ink-strong)">页面暂时未加载完成</h2>
        <p class="cd-sub" style="margin:0">${safeReason}</p>
        <div style="display:flex;gap:10px;flex-wrap:wrap">
          <button type="button" class="cd-btn" id="cd-guard-reload">重新加载</button>
          <button type="button" class="cd-btn cd-btn-ghost" id="cd-guard-home">回到首页</button>
        </div>
      </section>
    </main>
  `;
  document.getElementById('cd-guard-reload')?.addEventListener('click', () => {
    try { sessionStorage.removeItem(RELOAD_KEY); } catch { /* ignore */ }
    location.reload();
  });
  document.getElementById('cd-guard-home')?.addEventListener('click', () => {
    try { sessionStorage.removeItem(RELOAD_KEY); } catch { /* ignore */ }
    location.hash = '#/';
    location.reload();
  });
}

export function installBootGuard(bridge: ChaDaoBridge): void {
  if (guardInstalled) return;
  guardInstalled = true;

  window.addEventListener('vite:preloadError', (ev) => {
    ev.preventDefault();
    tryAutoReload(bridge, '分包资源版本已切换，正在恢复');
  });

  window.addEventListener(
    'error',
    (ev) => {
      const target = ev.target as HTMLElement | null;
      if (target && (target.tagName === 'SCRIPT' || target.tagName === 'LINK')) {
        const src = (target as HTMLScriptElement).src || (target as HTMLLinkElement).href || '';
        if (src.includes('/assets/') || src.includes('assets/')) {
          tryAutoReload(bridge, '静态资源加载失败');
          return;
        }
      }
      if (!healthySent && ev instanceof ErrorEvent) {
        reportBootFailed(bridge, ev.message || 'boot_runtime_error');
      }
    },
    true,
  );

  window.addEventListener('unhandledrejection', (ev) => {
    if (handleChunkError(bridge, ev.reason)) {
      ev.preventDefault();
      return;
    }
    const msg = String((ev.reason as Error | undefined)?.message || ev.reason || '');
    if (!healthySent && msg) {
      reportBootFailed(bridge, `unhandled_rejection:${msg.slice(0, 80)}`);
    }
  });
}

export function handleChunkError(bridge: ChaDaoBridge, err: unknown): boolean {
  const msg = String((err as Error | undefined)?.message || err || '');
  if (/Failed to fetch dynamically imported module|Importing a module script failed|Loading chunk/i.test(msg)) {
    tryAutoReload(bridge, '模块加载中断，正在重载');
    return true;
  }
  return false;
}

export function reportBootHealthy(bridge: ChaDaoBridge): void {
  if (healthySent || failedSent) return;
  window.requestAnimationFrame(() => {
    window.requestAnimationFrame(() => {
      if (healthySent || failedSent) return;
      const stage = document.getElementById('cd-stage');
      const root = document.getElementById('app');
      const target = stage || root;
      if (!target || target.children.length === 0) return;
      healthySent = true;
      try { sessionStorage.removeItem(RELOAD_KEY); } catch { /* ignore */ }
      void bridge.call('pack.bootHealthy').catch(() => {});
    });
  });
}

export function reportBootFailed(bridge: ChaDaoBridge, reason: string): void {
  if (healthySent || failedSent) return;
  failedSent = true;
  void bridge.call('pack.bootFailed', { reason: String(reason || 'boot_failed').slice(0, 160) }).catch(() => {});
}
