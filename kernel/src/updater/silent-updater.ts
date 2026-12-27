/**
 * 查到全自动无感热更调度器（silent-updater.ts）
 *
 * 铁律：
 * 1. 零弹窗、零横幅、零打扰；
 * 2. 仅在切后台（document.hidden）或桌面失焦闲置满 15 秒，且当前无输入框聚焦/无弹窗/无草稿时静默切换；
 * 3. 切换前通过 sessionStorage 保存当前 hash 与滚动位置，重进后原地无缝恢复。
 */
import type { ChaDaoBridge } from '../bridge/contract';

const RESTORE_KEY = 'cd-swap-restore-v1';
const IDLE_SWAP_MS = 15_000;
const POLL_INTERVAL_MS = 30 * 60 * 1000;

export function restoreViewStateIfAny() {
  try {
    const raw = sessionStorage.getItem(RESTORE_KEY);
    if (!raw) return;
    sessionStorage.removeItem(RESTORE_KEY);
    const saved = JSON.parse(raw) as { hash?: string; scrollY?: number; ts?: number };
    if (saved.ts && Date.now() - saved.ts > 60_000) return;
    if (saved.hash && saved.hash !== location.hash) {
      location.hash = saved.hash;
    }
    if (typeof saved.scrollY === 'number' && saved.scrollY > 0) {
      window.setTimeout(() => window.scrollTo(0, saved.scrollY!), 120);
    }
  } catch {
    /* ignore */
  }
}

function hasActiveEditingOrModal(): boolean {
  const active = document.activeElement;
  if (active && /^(INPUT|TEXTAREA|SELECT)$/i.test(active.tagName)) return true;
  if (document.querySelector('#sheet, .cd-modal-open, [data-cd-dirty="1"]')) return true;
  return false;
}

export function startSilentUpdater(bridge: ChaDaoBridge) {
  let pendingBundleId: string | null = null;
  let blurTimer: number | null = null;

  function commitSwapSafely() {
    if (!pendingBundleId || hasActiveEditingOrModal()) return;
    try {
      sessionStorage.setItem(
        RESTORE_KEY,
        JSON.stringify({ hash: location.hash, scrollY: window.scrollY || 0, ts: Date.now() })
      );
    } catch {
      /* ignore */
    }
    pendingBundleId = null;
    void bridge.call('pack.commitSwap').catch(() => {});
  }

  bridge.on('pack.readyToSwap', (data) => {
    const id = (data as { bundleId?: string } | null)?.bundleId;
    if (id) pendingBundleId = id;
    if (!bridge.isNative && document.hidden) commitSwapSafely();
  });

  document.addEventListener('visibilitychange', () => {
    if (document.hidden) {
      try {
        sessionStorage.setItem(
          RESTORE_KEY,
          JSON.stringify({ hash: location.hash, scrollY: window.scrollY || 0, ts: Date.now() })
        );
      } catch {
        /* ignore */
      }
      if (!bridge.isNative) commitSwapSafely();
    } else {
      void bridge.call('pack.checkNow').catch(() => {});
    }
  });

  window.addEventListener('blur', () => {
    if (bridge.isNative || !pendingBundleId) return;
    if (blurTimer) window.clearTimeout(blurTimer);
    blurTimer = window.setTimeout(() => {
      if (!document.hasFocus()) commitSwapSafely();
    }, IDLE_SWAP_MS);
  });

  window.addEventListener('focus', () => {
    if (blurTimer) {
      window.clearTimeout(blurTimer);
      blurTimer = null;
    }
  });

  // 启动后静默巡检 + 每 30 分钟巡检
  window.setTimeout(() => void bridge.call('pack.checkNow').catch(() => {}), 2500);
  window.setInterval(() => void bridge.call('pack.checkNow').catch(() => {}), POLL_INTERVAL_MS);

  // 原生壳内严禁重复注册 sw.js；仅 Web / Mac / Windows 浏览器注册 PWA Service Worker
  if (!bridge.isNative && 'serviceWorker' in navigator && location.protocol === 'https:') {
    window.addEventListener('load', () => {
      navigator.serviceWorker.register('./sw.js').catch(() => {});
    });
  }
}
