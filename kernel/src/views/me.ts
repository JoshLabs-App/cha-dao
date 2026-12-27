/**
 * 「我的」页（A1 零业务 UI 完整接管 + 免密邮箱登录闭环 + 动态扩展链接 + 热更兜底）：
 * 大标题「我的」→ 4 格统计 → 账号同步 → 设置与指南（含 shell-tabs.json drawerLinks）→ 笔记/领受/收藏
 */
import type { ChaDaoBridge, PackStatus } from '../bridge/contract';
import type { IndexData } from '../data/content-repo';
import {
  approveProposal,
  fetchPendingProposals,
  getOrCreateInboxToken,
  rejectProposal,
  rotateInboxToken,
  type McpProposal,
} from '../data/mcp-inbox';
import type { UserStore } from '../data/user-store';
import { icon } from '../ui/icons';
import { openNativeEmailLoginSheet } from './email-login';
import { getShellTabsConfig } from '../ui/shell-tabs';

function esc(s: string): string {
  return String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]!));
}

const SHARE_APP_TEXT =
  '查到 · 小组查经\n段落连排读经、一章一课的问题与参考思路、小组排期轮值，一套做完。\n\n安卓：https://cd.askbible.me/download\niPhone / iPad：https://apps.apple.com/app/id6815240486';

export async function mountMeView(
  container: HTMLElement,
  store: UserStore,
  bridge: ChaDaoBridge,
  idx?: IndexData | null,
  focusInbox = false,
) {
  const [status, inboxRes, authSess] = await Promise.all([
    bridge.call<PackStatus>('pack.status').catch(
      (): PackStatus => ({ platform: bridge.platform, bundleId: '1.2.0', builtinId: '1.2.0', channel: 'stable' }),
    ),
    fetchPendingProposals(),
    bridge
      .call<{ signedIn?: boolean; token?: string; user?: { id?: string; email?: string; name?: string } }>(
        'auth.getSession',
      )
      .catch((): { signedIn?: boolean; token?: string; user?: { id?: string; email?: string; name?: string } } => ({ signedIn: false })),
  ]);
  const pending: McpProposal[] = inboxRes.items;
  const notes = Object.values(store.all('notes')).sort((a, b) => b.updated - a.updated);
  const highlights = Object.values(store.all('highlights')).sort((a, b) => b.updated - a.updated);
  const favs = Object.values(store.all('favorites')).sort((a, b) => b.updated - a.updated);
  const chFavs = Object.values(store.all('chapterFavs')).sort((a, b) => b.updated - a.updated);
  const insights = Object.values(store.all('insights')).sort((a, b) => b.updated - a.updated);
  const curTheme = document.documentElement.getAttribute('data-theme') || 'light';
  const shortVer = status.bundleId.split('-').slice(-1)[0] || status.bundleId;
  const channelLabel = status.channel === 'preview' ? ' · 预览轨' : '';
  const drawerLinks = getShellTabsConfig().drawerLinks;

  container.innerHTML = `
    <div class="cd-home-stack">
      <div class="cd-stat-row">
        <div class="cd-card cd-stat-box"><b>${notes.length}</b><span>笔记</span></div>
        <div class="cd-card cd-stat-box"><b>${highlights.length}</b><span>重点</span></div>
        <div class="cd-card cd-stat-box"><b>${favs.length + chFavs.length}</b><span>收藏</span></div>
        <div class="cd-card cd-stat-box"><b>${insights.length}</b><span>领受</span></div>
      </div>

      <section class="cd-home-sec">
        <div class="cd-sec-head"><h2 class="cd-sec-label">账号同步</h2></div>
        <div class="cd-group-card">
          ${
            authSess?.signedIn && authSess.user?.email
              ? `<div class="cd-row">
                  <div class="cd-row__lead">${icon('user-fill', 20)}</div>
                  <div class="cd-row__main">
                    <div class="cd-row__title"><span>${esc(String(authSess.user.name || authSess.user.email))}</span></div>
                    <div class="cd-row__caption">${esc(String(authSess.user.email))} · 与 AskBible / 看到 / 听到互通</div>
                  </div>
                  <button type="button" class="cd-btn cd-btn-ghost" data-signout style="padding:5px 12px;font-size:13px">退出</button>
                </div>`
              : `<button type="button" class="cd-row" data-signin>
                  <div class="cd-row__lead">${icon('user', 20)}</div>
                  <div class="cd-row__main">
                    <div class="cd-row__title"><span>登录同步</span></div>
                    <div class="cd-row__caption">用邮箱登录，与 AskBible、看到、听到共用账号</div>
                  </div>
                  <span class="cd-chevron">${icon('chevron-right', 15)}</span>
                </button>`
          }
        </div>
      </section>

      <section class="cd-home-sec">
        <div class="cd-sec-head"><h2 class="cd-sec-label">设置与指南</h2></div>
        <div class="cd-group-card">
          <div class="cd-row" style="justify-content:space-between">
            <div class="cd-row__main"><div class="cd-row__title"><span>外观</span></div></div>
            <div class="cd-pill-row">
              ${(['light', 'dark'] as const)
                .map(
                  (m) =>
                    `<button type="button" class="cd-btn${curTheme === m ? '' : ' cd-btn-ghost'}" data-theme-btn="${m}" style="padding:5px 12px;font-size:13px">${
                      m === 'light' ? '羊皮纸' : '深色'
                    }</button>`,
                )
                .join('')}
            </div>
          </div>
          ${drawerLinks
            .map(
              (link) => `<a class="cd-row" href="${esc(link.url)}"${link.mode === 'external' ? ' data-external-link target="_top" rel="noopener"' : ''}>
                <div class="cd-row__lead">${icon(link.icon || 'arrow-up-right', 19)}</div>
                <div class="cd-row__main">
                  <div class="cd-row__title"><span>${esc(link.label)}</span></div>
                  ${link.caption ? `<div class="cd-row__caption">${esc(link.caption)}</div>` : ''}
                </div>
                <span class="cd-chevron">${icon('chevron-right', 15)}</span>
              </a>`,
            )
            .join('')}
          <div class="cd-row" data-share-app>
            <div class="cd-row__lead">${icon('share', 19)}</div>
            <div class="cd-row__main"><div class="cd-row__title"><span>发给别人</span></div></div>
            <button type="button" class="cd-link-btn" data-copy-app style="font-size:13px">复制链接</button>
          </div>
          <button type="button" class="cd-row" data-check-update>
            <div class="cd-row__lead">${icon('refresh', 19)}</div>
            <div class="cd-row__main">
              <div class="cd-row__title"><span>检查更新</span></div>
              <div class="cd-row__caption" id="cd-update-msg">${esc(status.platform)} · 内核 ${esc(shortVer)}${esc(channelLabel)}</div>
            </div>
            <span class="cd-chevron">${icon('chevron-right', 15)}</span>
          </button>
        </div>
      </section>

      <section class="cd-home-sec">
        <div class="cd-sec-head"><h2 class="cd-sec-label">笔记</h2></div>
        ${
          notes.length
            ? `<div class="cd-list-stack">${notes
                .slice(0, 5)
                .map((n) => {
                  const k = n.key as { book?: string; chapter?: number; verse?: number } | undefined;
                  return `<a class="cd-card cd-mini-row" href="#/${esc(String(k?.book || 'JHN'))}/${k?.chapter || 1}">
                    <span class="cd-mini-row__tag">${esc(String(k?.book || ''))} ${k?.chapter || 1}:${k?.verse || 1}</span>
                    <p>${esc(String(n.text || ''))}</p>
                  </a>`;
                })
                .join('')}</div>`
            : '<p class="cd-sub">还没有</p>'
        }
      </section>

      <section class="cd-home-sec">
        <div class="cd-sec-head"><h2 class="cd-sec-label">领受</h2></div>
        ${
          insights.length
            ? `<div class="cd-list-stack">${insights
                .slice(0, 5)
                .map(
                  (i) => `<a class="cd-card cd-mini-row" href="#/${esc(String(i.bookId || 'JHN'))}/${esc(String(i.chapter || 1))}">
                    <span class="cd-mini-row__tag">${esc(String(i.bookName || i.bookId))} ${esc(String(i.chapter || 1))}</span>
                    <p>${esc(String(i.text || ''))}</p>
                  </a>`,
                )
                .join('')}</div>`
            : '<p class="cd-sub">还没有</p>'
        }
      </section>

      <section class="cd-home-sec">
        <div class="cd-sec-head"><h2 class="cd-sec-label">收藏</h2></div>
        ${
          chFavs.length || favs.length
            ? `<div class="cd-list-stack">${chFavs
                .slice(0, 5)
                .map(
                  (c) => `<a class="cd-card cd-mini-row" href="#/${esc(String(c.bookId || 'JHN'))}/${esc(String(c.chapter || 1))}">
                    <span class="cd-mini-row__tag">${esc(String(c.bookName || c.bookId))} ${esc(String(c.chapter || 1))}</span>
                    <p>整章收藏</p>
                  </a>`,
                )
                .join('')}</div>`
            : '<p class="cd-sub">还没有</p>'
        }
      </section>
    </div>
  `;

  if (focusInbox) {
    container.querySelector('#cd-ai-inbox')?.scrollIntoView({ behavior: 'smooth', block: 'start' });
  }

  container.querySelectorAll<HTMLButtonElement>('[data-approve]').forEach((btn) => {
    btn.addEventListener('click', async () => {
      const target = pending.find((p) => p.id === btn.dataset.approve);
      if (!target) return;
      btn.disabled = true;
      btn.textContent = '入库中…';
      await approveProposal(target, store, idx);
      void bridge.call('shell.haptic', { style: 'success' });
      await mountMeView(container, store, bridge, idx, true);
    });
  });

  container.querySelectorAll<HTMLButtonElement>('[data-reject]').forEach((btn) => {
    btn.addEventListener('click', async () => {
      const target = pending.find((p) => p.id === btn.dataset.reject);
      if (!target) return;
      btn.disabled = true;
      await rejectProposal(target);
      await mountMeView(container, store, bridge, idx, true);
    });
  });

  container.querySelector('[data-copy-token]')?.addEventListener('click', (e) => {
    const token = getOrCreateInboxToken();
    const btn = e.currentTarget as HTMLButtonElement;
    navigator.clipboard?.writeText(token).catch(() => {});
    btn.textContent = '已复制令牌';
    window.setTimeout(() => { btn.textContent = '复制收件箱令牌'; }, 2000);
  });

  container.querySelector('[data-reset-token]')?.addEventListener('click', (e) => {
    const btn = e.currentTarget as HTMLButtonElement;
    rotateInboxToken();
    btn.textContent = '已重置';
    window.setTimeout(() => { btn.textContent = '重置'; }, 2000);
    void mountMeView(container, store, bridge, idx, true);
  });

  container.querySelector('[data-signin]')?.addEventListener('click', () => {
    if (bridge.isNative) {
      openNativeEmailLoginSheet(bridge);
    } else {
      void bridge.call('auth.signIn', { provider: 'email' });
    }
  });

  container.querySelector('[data-signout]')?.addEventListener('click', async () => {
    await bridge.call('auth.signOut');
    await mountMeView(container, store, bridge, idx, focusInbox);
  });

  container.querySelector('[data-copy-app]')?.addEventListener('click', (e) => {
    e.stopPropagation();
    const btn = e.currentTarget as HTMLButtonElement;
    navigator.clipboard?.writeText(SHARE_APP_TEXT).catch(() => {});
    btn.textContent = '已复制';
    window.setTimeout(() => { btn.textContent = '复制链接'; }, 2000);
  });

  container.querySelector('[data-share-app]')?.addEventListener('click', () => {
    void bridge.call('sys.shareImage', { text: SHARE_APP_TEXT });
  });

  container.querySelectorAll<HTMLElement>('[data-theme-btn]').forEach((btn) => {
    btn.addEventListener('click', () => {
      const mode = btn.dataset.themeBtn || 'light';
      document.documentElement.setAttribute('data-theme', mode);
      try { localStorage.setItem('cd-theme', mode); } catch { /* ignore */ }
      void bridge.call('shell.setTheme', { mode });
      void mountMeView(container, store, bridge, idx);
    });
  });

  let verTapCount = 0;
  let verTapTimer: number | null = null;
  container.querySelector('[data-check-update]')?.addEventListener('click', async () => {
    verTapCount += 1;
    if (verTapTimer) window.clearTimeout(verTapTimer);
    verTapTimer = window.setTimeout(() => { verTapCount = 0; }, 1800);
    if (verTapCount >= 5) {
      verTapCount = 0;
      const nextChannel = status.channel === 'preview' ? 'stable' : 'preview';
      await bridge.call('pack.setChannel', { channel: nextChannel }).catch(() => {});
      await bridge.call('pack.checkNow', { manual: true }).catch(() => {});
      await mountMeView(container, store, bridge, idx, focusInbox);
      return;
    }
    const msg = container.querySelector('#cd-update-msg')!;
    msg.textContent = '查询中…';
    const res = await bridge.call<{ pendingBundleId?: string | null; bundleId?: string; hostUpgradeNeeded?: boolean }>('pack.checkNow').catch(() => null);
    if (res?.hostUpgradeNeeded) {
      msg.textContent = '发现新版内核，请前往商店或下载页更新客户端';
    } else if (res?.pendingBundleId) {
      msg.textContent = `已就绪新版 ${res.pendingBundleId}，切后台自动生效`;
    } else {
      const id = res?.bundleId || status.bundleId;
      const tail = id.split('-').slice(-1)[0] || id;
      msg.textContent = `已是最新（${tail}${channelLabel}）`;
    }
  });
}
