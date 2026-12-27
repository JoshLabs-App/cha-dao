/**
 * 邮箱登录窗口与等待（原生壳）：等确认挂在页面级，关窗口、切去邮箱、整页重载都接着等（看到 O-63）。
 * 等待逻辑是全系列共用的 shared/email-login；会话由原生侧领到就存好，这里只问结果、通知界面。
 */
import type { ChaDaoBridge } from '../bridge/contract';
import {
  askbibleHandoffUrl,
  createEmailLoginWait,
  type EmailLinkPoll,
} from '../shared/email-login/email-login';

const SYNC_API = 'https://sync.askbible.me';
/** main.ts 启动时先看这个键，有等待中的登录才载入本模块 */
const wait = createEmailLoginWait('chadao.pending-email-login.v1');
const SIGNED_IN_EVENT = 'chadao:signed-in';
const EXPIRED_EVENT = 'chadao:login-expired';

type SignInReply = { signedIn?: boolean; pending?: boolean; expired?: boolean };

export function resumeEmailLogin(bridge: ChaDaoBridge): void {
  if (!wait.pending()) return;
  wait.watch<null>({
    poll: async (pendingId): Promise<EmailLinkPoll<null>> => {
      const res = await bridge.call<SignInReply>('auth.signIn', { provider: 'email', pendingId });
      if (res?.signedIn) return { status: 'ok', session: null };
      return { status: res?.expired ? 'expired' : 'pending' };
    },
    onSession: () => window.dispatchEvent(new Event(SIGNED_IN_EVENT)),
    onExpired: () => window.dispatchEvent(new Event(EXPIRED_EVENT)),
  });
}

/** 寻到交回来的一次性票据 → 换成会话存进原生侧 */
export async function signInWithTicket(bridge: ChaDaoBridge, ticket: string): Promise<void> {
  const res = await fetch(`${SYNC_API}/v1/auth/sso/exchange`, {
    method: 'POST',
    credentials: 'omit',
    headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
    body: JSON.stringify({ ticket, platform: 'chadao-app' }),
  }).catch(() => null);
  const j = (await res?.json().catch(() => null)) as {
    ok?: boolean;
    sessionToken?: string;
    expiresAt?: string;
    user?: Record<string, unknown>;
  } | null;
  if (!j?.ok || !j.sessionToken || !j.user) return;
  await bridge.call('auth.setSession', { token: j.sessionToken, user: j.user, expiresAt: j.expiresAt || '' });
  wait.clear();
  window.dispatchEvent(new Event(SIGNED_IN_EVENT));
}

/** 安卓 App 之间不能直接共用登录，所以给一个「点一下借寻到登录」；iOS 走共享钥匙串 */
const canUseAskbibleLogin = (bridge: ChaDaoBridge): boolean => bridge.platform === 'android';

/** 原生壳里的邮箱登录窗口；登进后由 SIGNED_IN_EVENT 通知页面重画 */
export function openNativeEmailLoginSheet(bridge: ChaDaoBridge): void {
  document.getElementById('sheet')?.remove();
  const sheet = document.createElement('div');
  sheet.id = 'sheet';
  sheet.innerHTML = `
    <div class="sh-bd" data-close-login></div>
    <div class="sh" role="dialog" aria-modal="true" aria-label="登录查到账号">
      <div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:10px">
        <strong style="font-size:1.0625rem;color:var(--cd-ink-strong)">邮箱登录同步</strong>
        <button type="button" class="cd-btn cd-btn-ghost" data-close-login style="padding:4px 10px;font-size:13px">关闭</button>
      </div>
      ${canUseAskbibleLogin(bridge) ? `
      <button type="button" class="cd-btn" id="cd-login-askbible" style="width:100%">用「寻到」登录</button>
      <p class="cd-sub" style="margin:6px 0 14px">寻到已登录的话，点一下就好，不用收邮件。</p>` : ''}
      <p class="cd-sub" style="margin:0 0 12px">不用设密码。输入邮箱后点邮件里的确认链接即可同步（与 AskBible、看到、听到互通）。</p>
      <div style="display:flex;gap:8px;flex-wrap:wrap;margin-bottom:10px">
        <input id="cd-login-email" type="email" autocomplete="email" placeholder="输入邮箱地址" style="flex:1 1 180px;font:inherit;padding:10px 12px;border-radius:10px;border:1px solid var(--cd-edge-strong);background:var(--cd-panel);color:var(--cd-ink)">
        <button type="button" class="cd-btn" id="cd-login-send">发送登录邮件</button>
      </div>
      <div id="cd-login-pick-box" hidden style="text-align:center;padding:10px 0">
        <div id="cd-login-pick-num" style="font-size:2.5rem;font-weight:700;color:var(--cd-clay-text);line-height:1.1"></div>
        <p class="cd-sub" style="margin:6px 0 0">在邮件里点「确认登录」，再点这个数字</p>
      </div>
      <div id="cd-login-code-box" hidden style="display:flex;gap:8px;flex-wrap:wrap;margin-top:8px">
        <input id="cd-login-code" type="text" inputmode="numeric" maxlength="6" placeholder="6 位确认码" style="flex:1 1 140px;font:inherit;padding:9px 12px;border-radius:10px;border:1px solid var(--cd-edge-strong);background:var(--cd-panel);color:var(--cd-ink)">
        <button type="button" class="cd-btn cd-btn-ghost" id="cd-login-verify">用码登录</button>
      </div>
      <p id="cd-login-msg" class="cd-sub" style="margin:8px 0 0"></p>
    </div>
  `;
  document.body.appendChild(sheet);

  const onExpired = () => {
    pickBox.hidden = true;
    msgEl.textContent = '确认链接已失效，请重新发送';
  };
  const close = () => {
    window.removeEventListener(SIGNED_IN_EVENT, close);
    window.removeEventListener(EXPIRED_EVENT, onExpired);
    sheet.remove();
  };
  window.addEventListener(SIGNED_IN_EVENT, close);
  window.addEventListener(EXPIRED_EVENT, onExpired);
  sheet.querySelectorAll('[data-close-login]').forEach((el) => el.addEventListener('click', close));

  const emailInput = sheet.querySelector<HTMLInputElement>('#cd-login-email')!;
  const sendBtn = sheet.querySelector<HTMLButtonElement>('#cd-login-send')!;
  const pickBox = sheet.querySelector<HTMLElement>('#cd-login-pick-box')!;
  const pickNum = sheet.querySelector<HTMLElement>('#cd-login-pick-num')!;
  const codeBox = sheet.querySelector<HTMLElement>('#cd-login-code-box')!;
  const codeInput = sheet.querySelector<HTMLInputElement>('#cd-login-code')!;
  const verifyBtn = sheet.querySelector<HTMLButtonElement>('#cd-login-verify')!;
  const msgEl = sheet.querySelector<HTMLElement>('#cd-login-msg')!;

  const showPending = () => {
    const p = wait.pending();
    pickBox.hidden = !p;
    if (!p) return;
    pickNum.textContent = String(p.pick);
    emailInput.value = p.email;
    sendBtn.textContent = '重新发送';
    msgEl.textContent = `登录邮件已发至 ${p.email}，10 分钟内有效。`;
  };
  showPending();
  sheet.querySelector('#cd-login-askbible')?.addEventListener('click', () => {
    void bridge.call('shell.openExternal', { url: askbibleHandoffUrl('chadao') });
  });

  sendBtn.addEventListener('click', async () => {
    const email = emailInput.value.trim().toLowerCase();
    if (!/^\S+@\S+\.\S+$/.test(email)) {
      msgEl.textContent = '请输入有效的邮箱地址';
      return;
    }
    sendBtn.disabled = true;
    msgEl.textContent = '正在发送登录邮件…';

    try {
      const nativeRes = await bridge.call<{
        sent?: boolean;
        pendingId?: string;
        pick?: number;
        error?: string;
      }>('auth.signIn', { provider: 'email', email });

      sendBtn.disabled = false;
      if (nativeRes?.error) {
        msgEl.textContent = nativeRes.error;
        return;
      }
      sendBtn.textContent = '重新发送';
      msgEl.textContent = `登录邮件已发至 ${email}，10 分钟内有效。`;
      if (nativeRes?.pendingId && typeof nativeRes.pick === 'number') {
        wait.save({ pendingId: nativeRes.pendingId, pick: nativeRes.pick, email });
        resumeEmailLogin(bridge);
        showPending();
      } else {
        codeBox.hidden = false;
      }
    } catch (err) {
      sendBtn.disabled = false;
      msgEl.textContent = err instanceof Error ? err.message : '发送失败，请稍后重试';
    }
  });

  verifyBtn.addEventListener('click', async () => {
    const email = emailInput.value.trim().toLowerCase();
    const code = codeInput.value.trim();
    if (!email || !code) {
      msgEl.textContent = '请填写邮箱与 6 位确认码';
      return;
    }
    verifyBtn.disabled = true;
    msgEl.textContent = '正在核验…';
    const res = await bridge
      .call<{ signedIn?: boolean; token?: string; user?: Record<string, unknown>; error?: string }>('auth.signIn', {
        provider: 'email',
        email,
        code,
      })
      .catch((e: Error) => ({ signedIn: false, error: e.message }));
    verifyBtn.disabled = false;
    if (res?.signedIn) {
      wait.clear();
      window.dispatchEvent(new Event(SIGNED_IN_EVENT));
    } else {
      msgEl.textContent = res?.error || '确认码不正确或已过期';
    }
  });
}
