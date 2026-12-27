/**
 * 查经日程页（1:1 对齐原版 Plan.kt）：
 * 顶栏「查经日程」→ 互动月历（标出聚会书卷章号）→ 当日聚会卡 → 排期列表 → 「+ 新建排期」
 */
import type { ChaDaoBridge } from '../bridge/contract';
import type { IndexData } from '../data/content-repo';
import type { UserStore } from '../data/user-store';
import { icon } from '../ui/icons';

function esc(s: string): string {
  return String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]!));
}

interface StoredPlan {
  id: string;
  title: string;
  bookId: string;
  bookName: string;
  bookShort?: string;
  startChapter: number;
  endChapter: number;
  perSession: number;
  weekday: number; // 0..6
  startDate: string; // YYYY-MM-DD
  done?: string[];
  updated: number;
}

interface SessionItem {
  planId: string;
  planTitle: string;
  bookId: string;
  bookName: string;
  bookShort: string;
  dateKey: string;
  chapters: number[];
  done: boolean;
}

function fmtKey(d: Date): string {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

function expandSessions(plans: StoredPlan[]): SessionItem[] {
  const out: SessionItem[] = [];
  for (const p of plans) {
    const lo = Math.max(1, Number(p.startChapter) || 1);
    const hi = Math.max(lo, Number(p.endChapter) || lo);
    const per = Math.max(1, Number(p.perSession) || 1);
    const chunks: number[][] = [];
    for (let c = lo; c <= hi; c += per) {
      const slice: number[] = [];
      for (let k = c; k < c + per && k <= hi; k++) slice.push(k);
      chunks.push(slice);
    }
    const wd = typeof p.weekday === 'number' ? p.weekday : 3;
    const base = p.startDate ? new Date(`${p.startDate}T00:00:00`) : new Date();
    if (Number.isNaN(base.getTime())) continue;
    const cur = new Date(base.getFullYear(), base.getMonth(), base.getDate());
    let guard = 0;
    let idx = 0;
    while (idx < chunks.length && guard < 1000) {
      guard++;
      if (cur.getDay() === wd) {
        const key = fmtKey(cur);
        out.push({
          planId: p.id,
          planTitle: p.title || `${p.bookName} 小组查经`,
          bookId: p.bookId,
          bookName: p.bookName,
          bookShort: p.bookShort || p.bookName.slice(0, 1),
          dateKey: key,
          chapters: chunks[idx],
          done: Array.isArray(p.done) && p.done.includes(key),
        });
        idx++;
      }
      cur.setDate(cur.getDate() + 1);
    }
  }
  return out.sort((a, b) => a.dateKey.localeCompare(b.dateKey));
}

export interface PlanDraftOpts {
  bookId: string;
  startChapter?: number;
  endChapter?: number;
  perSession?: number;
  weekday?: number;
  title?: string;
}

export function mountPlansView(
  container: HTMLElement,
  idx: IndexData,
  store: UserStore,
  bridge: ChaDaoBridge,
  draft?: PlanDraftOpts,
) {
  const now = new Date();
  let viewYear = now.getFullYear();
  let viewMonth = now.getMonth();
  let selectedKey: string | null = null;
  const todayKey = fmtKey(now);

  function render() {
    const plans = Object.values(store.all('plans'))
      .map((r) => r as unknown as StoredPlan)
      .sort((a, b) => (b.updated || 0) - (a.updated || 0));
    const sessions = expandSessions(plans);
    const byDay = new Map<string, SessionItem[]>();
    for (const s of sessions) {
      const list = byDay.get(s.dateKey) || [];
      list.push(s);
      byDay.set(s.dateKey, list);
    }

    const activeDay =
      selectedKey ||
      sessions.find((s) => !s.done && s.dateKey >= todayKey)?.dateKey ||
      sessions[sessions.length - 1]?.dateKey ||
      null;

    const first = new Date(viewYear, viewMonth, 1);
    const daysInMonth = new Date(viewYear, viewMonth + 1, 0).getDate();
    const lead = first.getDay();
    const cells: string[] = [];
    for (let i = 0; i < lead; i++) cells.push('<div class="cd-cal-cell is-empty"></div>');
    for (let d = 1; d <= daysInMonth; d++) {
      const key = fmtKey(new Date(viewYear, viewMonth, d));
      const here = byDay.get(key) || [];
      const isToday = key === todayKey;
      const isSel = key === activeDay;
      const label = here[0] ? `${here[0].bookShort} ${here[0].chapters[0]}` : '';
      cells.push(`
        <button type="button" class="cd-cal-cell${here.length ? ' has-ev' : ''}${isToday ? ' is-today' : ''}${isSel ? ' is-sel' : ''}" data-day="${key}">
          <span class="cd-cal-day">${d}</span>
          ${label ? `<span class="cd-cal-tag">${esc(label)}</span>` : ''}
          ${here.length > 1 ? `<span class="cd-cal-more">+${here.length - 1}</span>` : ''}
        </button>
      `);
    }

    const daySessions = activeDay ? byDay.get(activeDay) || [] : [];
    const wdNames = ['日', '一', '二', '三', '四', '五', '六'];

    container.innerHTML = `
      <div class="cd-home-stack">
        <section class="cd-card cd-cal-card">
          <div class="cd-cal-head">
            <button type="button" class="cd-ch-icon" data-prev-m aria-label="上个月">${icon('chevron-left', 20)}</button>
            <b>${viewYear} 年 ${viewMonth + 1} 月</b>
            <button type="button" class="cd-ch-icon" data-next-m aria-label="下个月">${icon('chevron-right', 20)}</button>
          </div>
          <div class="cd-cal-wds">${wdNames.map((w) => `<span>${w}</span>`).join('')}</div>
          <div class="cd-cal-grid">${cells.join('')}</div>
        </section>

        <section class="cd-home-sec">
          ${
            daySessions.length
              ? daySessions
                  .map(
                    (s) => `
                    <a class="cd-card cd-plan-row" href="#/${esc(s.bookId)}/${s.chapters[0]}">
                      <div class="cd-plan-row__main">
                        <b>${esc(s.bookName)} 第 ${s.chapters[0]}${s.chapters.length > 1 ? '–' + s.chapters[s.chapters.length - 1] : ''} 章</b>
                        <span>${esc(s.dateKey)} · ${esc(s.planTitle)}</span>
                      </div>
                      <span class="cd-chevron">${icon('chevron-right', 16)}</span>
                    </a>`
                  )
                  .join('')
              : `<p class="cd-sub">${selectedKey ? '这一天没有安排。' : '还没有排期。下面新建一份，整轮日期会自动排开。'}</p>`
          }
        </section>

        <section class="cd-home-sec">
          <div class="cd-sec-head"><h2 class="cd-sec-label">排期</h2></div>
          ${plans
            .map(
              (p) => `
              <div class="cd-card cd-plan-row">
                <a class="cd-plan-row__main" href="#/${esc(p.bookId)}/${p.startChapter || 1}" style="text-decoration:none;flex:1">
                  <b>${esc(p.title || `${p.bookName} 小组查经`)}</b>
                  <span>${esc(p.bookName)} ${p.startChapter || 1}–${p.endChapter || p.startChapter || 1} 章 · 每周${wdNames[p.weekday ?? 3]}</span>
                </a>
                <button type="button" class="cd-link-muted" data-del-plan="${esc(p.id)}" style="border:0;background:transparent;cursor:pointer;font-size:13px">删除</button>
              </div>`
            )
            .join('')}

          <button type="button" class="cd-new-plan-btn" data-new-plan>
            <span class="cd-new-plan-btn__plus">${icon('plus-circle', 22)}</span>
            <span class="cd-new-plan-btn__text">
              <b>新建排期</b>
              <small>一个小组一份：时间、书卷、名单各自独立</small>
            </span>
          </button>
        </section>
      </div>
    `;

    container.querySelector('[data-prev-m]')?.addEventListener('click', () => {
      viewMonth--;
      if (viewMonth < 0) { viewMonth = 11; viewYear--; }
      render();
    });
    container.querySelector('[data-next-m]')?.addEventListener('click', () => {
      viewMonth++;
      if (viewMonth > 11) { viewMonth = 0; viewYear++; }
      render();
    });
    container.querySelectorAll<HTMLElement>('[data-day]').forEach((btn) => {
      btn.addEventListener('click', () => {
        selectedKey = btn.dataset.day || null;
        render();
      });
    });
    container.querySelectorAll<HTMLElement>('[data-del-plan]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const id = btn.dataset.delPlan;
        if (id) store.del('plans', id);
        render();
      });
    });
    container.querySelector('[data-new-plan]')?.addEventListener('click', () => {
      openPlanEditor(idx, store, bridge, render);
    });
  }

  render();
  if (draft) {
    openPlanEditor(idx, store, bridge, render, draft);
  }
}

function openPlanEditor(
  idx: IndexData,
  store: UserStore,
  bridge: ChaDaoBridge,
  onSaved: () => void,
  draft?: PlanDraftOpts,
) {
  document.getElementById('sheet')?.remove();
  const bd = document.createElement('div');
  bd.id = 'sheet';
  const defaultBk =
    (draft?.bookId && idx.books.find((b) => b.id === draft.bookId.toUpperCase())) ||
    idx.books.find((b) => b.id === 'JHN') ||
    idx.books[0];
  const defWd = typeof draft?.weekday === 'number' && draft.weekday >= 0 && draft.weekday <= 6 ? draft.weekday : 3;
  const defPer = Math.min(5, Math.max(1, Number(draft?.perSession) || 1));
  const defTitle = draft?.title || `${defaultBk.name} 小组查经`;
  const defStart = Math.max(1, Number(draft?.startChapter) || 1);
  const defEnd = Math.min(defaultBk.chapters, Math.max(defStart, Number(draft?.endChapter) || defaultBk.chapters));
  bd.innerHTML = `
    <div class="sh-bd"></div>
    <div class="sh">
      <div class="cd-header" style="margin:0 0 12px">
        <b>${draft ? '确认 AI 预填排期' : '新建排期'}</b>
        <button type="button" class="cd-link-btn" data-close>取消</button>
      </div>
      <div class="cd-list-stack">
        <label class="cd-sub">日程标题</label>
        <input class="cd-input" id="pl-title" type="text" value="${esc(defTitle)}">
        <label class="cd-sub">选择书卷</label>
        <select class="cd-input" id="pl-book">
          ${idx.books
            .map((b) => `<option value="${esc(b.id)}"${b.id === defaultBk.id ? ' selected' : ''}>${esc(b.name)}（${b.chapters} 章）</option>`)
            .join('')}
        </select>
        <label class="cd-sub">起止章号</label>
        <div class="cd-pill-row">
          <input class="cd-input" id="pl-start" type="number" min="1" value="${defStart}" style="flex:1">
          <input class="cd-input" id="pl-end" type="number" min="1" value="${defEnd}" style="flex:1">
        </div>
        <label class="cd-sub">每周几聚会</label>
        <select class="cd-input" id="pl-wd">
          ${['周日', '周一', '周二', '周三', '周四', '周五', '周六']
            .map((label, i) => `<option value="${i}"${i === defWd ? ' selected' : ''}>${label}</option>`)
            .join('')}
        </select>
        <label class="cd-sub">每次几章</label>
        <input class="cd-input" id="pl-per" type="number" min="1" max="5" value="${defPer}">
        <button type="button" class="cd-btn cd-btn-clay" data-save style="margin-top:6px">保存并自动排期</button>
      </div>
    </div>
  `;
  const close = () => bd.remove();
  bd.querySelector('.sh-bd')?.addEventListener('click', close);
  bd.querySelector('[data-close]')?.addEventListener('click', close);
  bd.querySelector('[data-save]')?.addEventListener('click', () => {
    const bookId = (bd.querySelector('#pl-book') as HTMLSelectElement).value;
    const bk = idx.books.find((b) => b.id === bookId) || defaultBk;
    const title = ((bd.querySelector('#pl-title') as HTMLInputElement).value || '').trim() || `${bk.name} 小组查经`;
    const startChapter = Math.max(1, Math.min(bk.chapters, Number((bd.querySelector('#pl-start') as HTMLInputElement).value) || 1));
    const endChapter = Math.max(startChapter, Math.min(bk.chapters, Number((bd.querySelector('#pl-end') as HTMLInputElement).value) || bk.chapters));
    const wd = Number((bd.querySelector('#pl-wd') as HTMLSelectElement).value);
    const per = Math.max(1, Number((bd.querySelector('#pl-per') as HTMLInputElement).value) || 1);
    const id = `plan_${Date.now()}`;
    store.put('plans', id, {
      id,
      title,
      bookId: bk.id,
      bookName: bk.name,
      bookShort: bk.short || bk.name.slice(0, 1),
      startChapter,
      endChapter,
      perSession: per,
      weekday: wd,
      startDate: fmtKey(new Date()),
      done: [],
    });
    void bridge.call('sys.setReminder', { enabled: true, title: `${bk.name} 查经提醒` });
    void bridge.call('shell.haptic', { style: 'success' });
    close();
    onSaved();
  });
  document.body.appendChild(bd);
}
