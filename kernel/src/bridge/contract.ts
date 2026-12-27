/**
 * 查到（01查到）五端同源最小双向桥接契约（window.ChaDaoBridge）
 * 受 scripts/check-contracts.mjs 静态门禁强制校验，Web / iOS / Android 三端 100% 对齐。
 */

export const BRIDGE_METHODS = [
  'content.listPacks',
  'content.downloadPack',
  'content.removePack',
  'speech.intent',
  'shell.setTab',
  'shell.setTheme',
  'shell.haptic',
  'pack.status',
  'pack.checkNow',
  'pack.commitSwap',
  'pack.bootHealthy',
  'pack.bootFailed',
  'pack.setChannel',
  'pack.clearCache',
  'auth.signIn',
  'auth.getSession',
  'auth.setSession',
  'auth.signOut',
  'shell.openExternal',
  'shell.exitApp',
  'sys.setReminder',
  'sys.shareImage',
  'sys.importLegacyData',
  'storage.get',
  'storage.set',
  'sys.clipboard',
  'sys.openSettings',
] as const;

export type BridgeMethod = (typeof BRIDGE_METHODS)[number];

export const BRIDGE_EVENTS = [
  'speech.state',
  'shell.tabSelected',
  'shell.backPressed',
  'shell.openRoute',
  'pack.readyToSwap',
] as const;

export type BridgeEvent = (typeof BRIDGE_EVENTS)[number];

export type TabId = 'home' | 'books' | 'chapter' | 'plans' | 'me';

export interface PackStatus {
  platform: 'web' | 'ios' | 'android';
  bundleId: string;
  builtinId: string;
  pendingBundleId?: string | null;
  checkedAt?: string | null;
  channel?: 'stable' | 'preview';
  verified?: boolean;
  shellProtocolVersion?: number;
  track?: string;
  quarantinedCount?: number;
  quarantined?: string[];
}

export interface SpeechState {
  playing: boolean;
  book?: string;
  chapter?: number;
  verse?: number;
  rate?: number;
}

export interface ChaDaoNativeEnv {
  platform?: string;
  version?: string;
  pureWebShell?: boolean;
  shellProtocolVersion?: number;
  siteBase?: string;
  mediaBase?: string;
  apiBase?: string;
}

export interface ChaDaoBridge {
  isNative: boolean;
  platform: 'web' | 'ios' | 'android';
  call<T = unknown>(method: BridgeMethod, payload?: Record<string, unknown>): Promise<T>;
  on(event: BridgeEvent, handler: (data: unknown) => void): () => void;
  contentBaseUrl: string;
}

declare global {
  interface Window {
    ChaDaoBridge?: ChaDaoBridge;
    __CHADAO_NATIVE__?: ChaDaoNativeEnv;
    __chadaoEmit?: (event: BridgeEvent, data?: unknown) => void;
    __chadaoNativeInvoke?: (id: string, method: string, payloadJson: string) => void;
    __chadaoNativeResolve?: (id: string, ok: boolean, resultJson: string) => void;
    webkit?: {
      messageHandlers?: {
        chadaoBridge?: { postMessage(msg: unknown): void };
      };
    };
    ChaDaoAndroid?: {
      invoke(id: string, method: string, payloadJson: string): void;
      shellInfo?: () => string;
    };
  }
}
