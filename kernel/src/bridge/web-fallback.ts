/**
 * 查到平台桥接适配器：原生壳自动接入 iOS WKScriptMessageHandler / Android JavascriptInterface，
 * 浏览器与 PWA 环境自动走 Web 降级实现。
 */
import type { BridgeEvent, BridgeMethod, ChaDaoBridge, PackStatus } from './contract';

type Listener = (data: unknown) => void;

const listeners = new Map<BridgeEvent, Set<Listener>>();
const pending = new Map<string, { resolve: (v: unknown) => void; reject: (e: Error) => void }>();
let seq = 0;

function emit(event: BridgeEvent, data?: unknown) {
  const set = listeners.get(event);
  if (!set) return;
  for (const fn of set) {
    try {
      fn(data);
    } catch {
      /* ignore */
    }
  }
}

window.__chadaoEmit = emit;
window.__chadaoNativeResolve = (id: string, ok: boolean, resultJson: string) => {
  const entry = pending.get(id);
  if (!entry) return;
  pending.delete(id);
  try {
    const parsed = resultJson ? JSON.parse(resultJson) : null;
    if (ok) entry.resolve(parsed);
    else entry.reject(new Error(parsed?.error || String(parsed || 'Native error')));
  } catch (e) {
    if (ok) entry.resolve(resultJson);
    else entry.reject(e instanceof Error ? e : new Error(String(e)));
  }
};

function detectPlatform(): 'ios' | 'android' | 'web' {
  if (window.webkit?.messageHandlers?.chadaoBridge) return 'ios';
  if (window.ChaDaoAndroid?.invoke) return 'android';
  return 'web';
}

function invokeNative<T>(platform: 'ios' | 'android', method: BridgeMethod, payload?: Record<string, unknown>): Promise<T> {
  const id = `cb_${++seq}_${Date.now()}`;
  const payloadJson = JSON.stringify(payload || {});
  return new Promise<T>((resolve, reject) => {
    const timer = window.setTimeout(() => {
      if (pending.delete(id)) reject(new Error(`Bridge timeout: ${method}`));
    }, 15000);
    pending.set(id, {
      resolve: (v) => { window.clearTimeout(timer); resolve(v as T); },
      reject: (e) => { window.clearTimeout(timer); reject(e); },
    });
    try {
      if (platform === 'ios') {
        window.webkit!.messageHandlers!.chadaoBridge!.postMessage({ id, method, payload: payload || {} });
      } else {
        window.ChaDaoAndroid!.invoke(id, method, payloadJson);
      }
    } catch (err) {
      window.clearTimeout(timer);
      pending.delete(id);
      reject(err instanceof Error ? err : new Error(String(err)));
    }
  });
}

let webBundleId = 'web-1.2.0';
let webPendingBundle: string | null = null;
const CHANNEL_KEY = 'cd-pack-channel';
const SESSION_KEY = 'cd-sync-session';

function readWebChannel(): 'stable' | 'preview' {
  try {
    return localStorage.getItem(CHANNEL_KEY) === 'preview' ? 'preview' : 'stable';
  } catch {
    return 'stable';
  }
}

async function webCall<T>(method: BridgeMethod, payload?: Record<string, unknown>): Promise<T> {
  switch (method) {
    case 'content.listPacks':
      return { packs: [{ id: 'cuv', name: '和合本（简体）', installed: true }, { id: 'web', name: 'World English Bible', installed: true }] } as T;
    case 'content.downloadPack':
      return { ok: true, id: payload?.id || '' } as T;
    case 'content.removePack':
    case 'pack.clearCache':
    case 'sys.openSettings':
      return { ok: true, webOnly: true } as T;
    case 'speech.intent': {
      const action = String(payload?.action || 'stop');
      if ('speechSynthesis' in window) {
        if (action === 'stop') {
          window.speechSynthesis.cancel();
          emit('speech.state', { playing: false });
        } else if (action === 'play' && typeof payload?.text === 'string') {
          window.speechSynthesis.cancel();
          const u = new SpeechSynthesisUtterance(payload.text);
          u.lang = 'zh-CN';
          u.rate = Number(payload?.rate || 1);
          u.onend = () => emit('speech.state', { playing: false });
          window.speechSynthesis.speak(u);
          emit('speech.state', { playing: true, book: payload.book, chapter: payload.chapter, verse: payload.verse });
        }
      }
      return { ok: true } as T;
    }
    case 'shell.setTab':
    case 'shell.setTheme':
    case 'shell.haptic':
    case 'shell.exitApp':
    case 'pack.bootHealthy':
    case 'pack.bootFailed':
      return { ok: true } as T;
    case 'shell.openExternal': {
      const url = typeof payload?.url === 'string' ? payload.url.trim() : '';
      if (/^(https?:|mailto:|tel:)/i.test(url)) {
        window.open(url, '_blank', 'noopener');
        return { ok: true } as T;
      }
      return { ok: false, error: 'invalid_external_url' } as T;
    }
    case 'pack.setChannel': {
      const ch = payload?.channel === 'preview' ? 'preview' : 'stable';
      try { localStorage.setItem(CHANNEL_KEY, ch); } catch { /* ignore */ }
      return { ok: true, channel: ch } as T;
    }
    case 'pack.status': {
      const status: PackStatus = {
        platform: 'web',
        bundleId: webBundleId,
        builtinId: webBundleId,
        pendingBundleId: webPendingBundle,
        channel: readWebChannel(),
        verified: true,
        shellProtocolVersion: 1,
        quarantinedCount: 0,
      };
      return status as T;
    }
    case 'pack.checkNow': {
      try {
        const res = await fetch('/assets/site-version.json?t=' + Date.now(), { cache: 'no-store' });
        if (res.ok) {
          const meta = await res.json();
          const remoteId = meta.buildId || meta.version || webBundleId;
          if (webBundleId === 'web-1.2.0') webBundleId = remoteId;
          else if (remoteId !== webBundleId) {
            webPendingBundle = remoteId;
            emit('pack.readyToSwap', { bundleId: remoteId });
          }
        }
      } catch {
        /* 离线静默 */
      }
      return { ok: true, bundleId: webBundleId, pendingBundleId: webPendingBundle, channel: readWebChannel() } as T;
    }
    case 'pack.commitSwap':
      location.reload();
      return { ok: true } as T;
    case 'auth.signIn':
      location.href = '/account?next=' + encodeURIComponent('/app/' + (location.hash || '#/me'));
      return { ok: true } as T;
    case 'auth.setSession': {
      try {
        const token = typeof payload?.token === 'string' ? payload.token : '';
        const user = payload?.user;
        if (token && user && typeof user === 'object') {
          localStorage.setItem(SESSION_KEY, JSON.stringify({ token, user }));
          return { ok: true, signedIn: true } as T;
        }
      } catch {
        /* ignore */
      }
      return { ok: false } as T;
    }
    case 'auth.getSession': {
      const SYNC_API = 'https://sync.askbible.me';
      const readLocal = (): { token?: string; user?: { id: string; email: string; name: string; locale?: string } } | null => {
        try {
          return JSON.parse(localStorage.getItem(SESSION_KEY) || 'null');
        } catch {
          return null;
        }
      };
      const writeLocal = (val: unknown) => {
        try {
          if (val) localStorage.setItem(SESSION_KEY, JSON.stringify(val));
          else localStorage.removeItem(SESSION_KEY);
        } catch {
          /* ignore */
        }
      };
      try {
        const cur = readLocal();
        const headers: Record<string, string> = { Accept: 'application/json' };
        if (cur?.token) headers.Authorization = `Bearer ${cur.token}`;
        const res = await fetch(`${SYNC_API}/v1/auth/sso`, {
          method: 'GET',
          credentials: 'include',
          headers,
          cache: 'no-store',
        });
        if (res.ok) {
          const data = (await res.json().catch(() => ({}))) as {
            ok?: boolean;
            signedIn?: boolean;
            revoked?: boolean;
            sessionToken?: string;
            user?: { id: string; email: string; name?: string; locale?: string | null };
          };
          if (data.ok && data.signedIn && data.sessionToken && data.user?.id) {
            const normUser = {
              id: data.user.id,
              email: data.user.email,
              name: data.user.name || data.user.email.split('@')[0] || data.user.email,
              locale: data.user.locale || 'zh-CN',
            };
            writeLocal({ token: data.sessionToken, user: normUser });
            return { signedIn: true, token: data.sessionToken, user: normUser } as T;
          }
          if (data.ok && !data.signedIn && (data.revoked || cur)) {
            writeLocal(null);
            return { signedIn: false } as T;
          }
        }
      } catch {
        /* 离线时回落本地缓存会话 */
      }
      const fallback = readLocal();
      if (fallback?.token && fallback.user?.id) {
        return { signedIn: true, token: fallback.token, user: fallback.user } as T;
      }
      return { signedIn: false } as T;
    }
    case 'auth.signOut': {
      let token = '';
      try {
        const cur = JSON.parse(localStorage.getItem(SESSION_KEY) || 'null');
        token = cur?.token || '';
        localStorage.removeItem(SESSION_KEY);
      } catch {
        /* ignore */
      }
      try {
        await fetch('https://sync.askbible.me/v1/auth/logout', {
          method: 'POST',
          credentials: 'include',
          headers: token ? { Authorization: `Bearer ${token}` } : {},
        });
      } catch {
        /* ignore */
      }
      return { ok: true } as T;
    }
    case 'sys.setReminder':
      return { ok: true, webOnly: true } as T;
    case 'sys.shareImage': {
      const text = String(payload?.text || '');
      const fileContent = typeof payload?.fileContent === 'string' ? payload.fileContent : '';
      const fileName = typeof payload?.fileName === 'string' ? payload.fileName : 'chadao-export.txt';
      const mimeType = typeof payload?.mimeType === 'string' ? payload.mimeType : 'text/plain;charset=utf-8';
      if (fileContent && !navigator.share) {
        try {
          const blob = new Blob([fileContent], { type: mimeType });
          const url = URL.createObjectURL(blob);
          const a = document.createElement('a');
          a.href = url;
          a.download = fileName;
          a.click();
          URL.revokeObjectURL(url);
        } catch {
          /* ignore */
        }
      } else if (navigator.share && (text || fileContent)) {
        try { await navigator.share({ text: text || fileContent }); } catch { /* cancel */ }
      }
      return { ok: true } as T;
    }
    case 'sys.importLegacyData':
      return { imported: false } as T;
    case 'storage.get': {
      const key = typeof payload?.key === 'string' ? payload.key.trim() : '';
      if (!/^[A-Za-z0-9._-]{1,64}$/.test(key)) {
        return { ok: false, error: 'invalid_storage_key' } as T;
      }
      try {
        return { ok: true, value: localStorage.getItem(`cd-kv-${key}`) } as T;
      } catch {
        return { ok: true, value: null } as T;
      }
    }
    case 'storage.set': {
      const key = typeof payload?.key === 'string' ? payload.key.trim() : '';
      if (!/^[A-Za-z0-9._-]{1,64}$/.test(key)) {
        return { ok: false, error: 'invalid_storage_key' } as T;
      }
      try {
        const val = payload?.value;
        if (val == null) localStorage.removeItem(`cd-kv-${key}`);
        else localStorage.setItem(`cd-kv-${key}`, typeof val === 'string' ? val : JSON.stringify(val));
        return { ok: true } as T;
      } catch {
        return { ok: false, error: 'storage_write_failed' } as T;
      }
    }
    case 'sys.clipboard': {
      const action = String(payload?.action || 'write').toLowerCase();
      if (action === 'read') {
        try {
          if (navigator.clipboard?.readText) {
            const text = await navigator.clipboard.readText();
            return { ok: true, text } as T;
          }
        } catch {
          /* ignore */
        }
        return { ok: false, text: '' } as T;
      }
      const text = typeof payload?.text === 'string' ? payload.text : '';
      try {
        if (navigator.clipboard?.writeText) {
          await navigator.clipboard.writeText(text);
          return { ok: true } as T;
        }
      } catch {
        /* ignore */
      }
      return { ok: false } as T;
    }
    default:
      return { ok: false } as T;
  }
}

export function initBridge(): ChaDaoBridge {
  if (window.ChaDaoBridge) return window.ChaDaoBridge;
  const platform = detectPlatform();
  const isNative = platform !== 'web';
  const bridge: ChaDaoBridge = {
    isNative,
    platform,
    contentBaseUrl: isNative ? '/local-content' : '',
    call: <T>(method: BridgeMethod, payload?: Record<string, unknown>) =>
      isNative ? invokeNative<T>(platform, method, payload) : webCall<T>(method, payload),
    on(event: BridgeEvent, handler: Listener) {
      let set = listeners.get(event);
      if (!set) {
        set = new Set();
        listeners.set(event, set);
      }
      set.add(handler);
      return () => set!.delete(handler);
    },
  };
  window.ChaDaoBridge = bridge;
  return bridge;
}
