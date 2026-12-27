/**
 * 查经标签页（1:1 对齐原版 Study.kt）：
 * 课头 → 可折叠环节（观察默认收起参考思路，现场模式全收起）→ 题卡 → 末尾两张领受卡 → 完整版「工具只做参考」
 */
import type { ChaDaoBridge } from '../bridge/contract';
import type { BookMeta, LessonData } from '../data/content-repo';
import { buildTingdaoLessonUrl, type TingdaoQuestionClip } from '../data/tingdao-audio';
import type { UserStore } from '../data/user-store';
import { icon } from '../ui/icons';
import { getTingdaoPlayState, playTingdaoClip } from '../ui/tingdao-player';

function esc(s: string): string {
  return String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]!));
}

function rich(s: string): string {
  return esc(s)
    .replace(/&lt;b&gt;/g, '<b>')
    .replace(/&lt;\/b&gt;/g, '</b>')
    .replace(/&lt;br&gt;/g, '<br>');
}

export interface StudyRenderCtx {
  lesson: LessonData | null;
  bk: BookMeta;
  ch: number;
  fieldMode: boolean;
  collapsedSteps: Set<number>;
  openQuestions: Map<number, boolean>;
  store: UserStore;
  bridge: ChaDaoBridge;
  qClips?: Record<string, TingdaoQuestionClip>;
  onRerender: () => void;
  onJumpToBible: () => void;
}

export function renderStudyTabHtml(ctx: StudyRenderCtx): string {
  const { lesson, bk, ch, fieldMode, collapsedSteps, openQuestions, store } = ctx;
  const qClips = ctx.qClips || {};
  const tdState = getTingdaoPlayState();
  if (!lesson) {
    return `<div class="cd-empty-study"><b>这一章还没有查经</b><p class="cd-sub">可先阅读和合本经文并画重点、记笔记。</p></div>`;
  }

  const flow = (lesson.flow || []).filter((s) => (s.stage || (s as unknown as { kind?: string }).kind) !== '承诺');
  let qNum = 0;

  const sectionsHtml = flow
    .map((sec, si) => {
      const kind = sec.stage || (sec as unknown as { kind?: string }).kind || '查经';
      const qs = sec.questions || [];
      const collapsed = collapsedSteps.has(si);
      const leaderNote = (sec as unknown as { leaderNote?: string }).leaderNote;
      const cardsHtml = qs
        .map((q) => {
          const num = ++qNum;
          const defaultOpen = !fieldMode && kind !== '观察';
          const isOpen = openQuestions.has(num) ? openQuestions.get(num)! : defaultOpen;
          const qKey = `${lesson.id || `${bk.id}.${ch}`}#${num}`;
          const isFav = Boolean(store.get('questions', qKey)?.favorite);
          const clip = (kind === '解释' || kind === '神学' || kind === '神学综合') ? qClips[String(num)] : undefined;
          let clipHtml = '';
          if (clip && clip.u) {
            const clipKey = `${bk.id.toUpperCase()}.${ch}#${num}`;
            const isCur = tdState.key === clip.k && tdState.clipKey === clipKey;
            const isPlay = isCur && tdState.playing;
            const extUrl = buildTingdaoLessonUrl(
              { k: clip.k, t: clip.t, s: clip.s, u: clip.u, ...(clip.en ? { en: clip.en } : {}) },
              bk.id,
              ch,
              clip.sec || 0,
            );
            const label = [clip.s, clip.t].filter(Boolean).join(' · ');
            clipHtml = `
              <div class="cd-q-clip">
                <button type="button" class="cd-q-clip__btn${isCur ? ' is-active' : ''}${isPlay ? ' is-playing' : ''}" data-q-clip="${num}" data-q-clip-key="${esc(clipKey)}" data-q-clip-lesson="${esc(clip.k)}" aria-pressed="${isPlay ? 'true' : 'false'}">
                  <span class="cd-q-clip__ico">${icon(isPlay ? 'pause' : 'play', 12)}</span>
                  <span class="cd-q-clip__tm">${esc(clip.tl || '原声')}</span>
                  <span class="cd-q-clip__lbl">${esc(label)}</span>
                </button>
                <a class="cd-q-clip__ext" href="${esc(extUrl)}" target="_blank" rel="noopener" aria-label="去听到打开该课">${icon('arrow-up-right', 13)}</a>
              </div>
            `;
          }
          return `
            <div class="cd-study-q" data-q-toggle="${num}" data-q-kind="${esc(kind)}">
              <span class="cd-study-q__num">${num}</span>
              <div class="cd-study-q__body">
                <p class="cd-study-q__text">${rich(q.text)}</p>
                <div class="cd-study-q__meta">
                  ${
                    q.expectedAnswer
                      ? `<span class="cd-study-q__ans-toggle cd-inline-flex">${icon(isOpen ? 'chevron-up' : 'chevron-down', 14)}<span>参考思路</span></span>`
                      : ''
                  }
                  ${q.textualBasis ? `<span class="cd-study-q__basis" data-jump-bible>${esc(q.textualBasis)}</span>` : ''}
                  <button type="button" class="cd-icon-mini" data-q-fav="${num}" aria-label="收藏题目">${icon(isFav ? 'star-fill' : 'star', 16)}</button>
                </div>
                ${
                  isOpen && q.expectedAnswer
                    ? `<div class="cd-study-q__ans">${rich(q.expectedAnswer)}${
                        q.leaderNote ? `<div class="cd-study-q__note">${rich(q.leaderNote)}</div>` : ''
                      }${clipHtml}</div>`
                    : ''
                }
              </div>
            </div>
          `;
        })
        .join('');

      return `
        <section class="cd-step-sec">
          <button type="button" class="cd-step-head" data-step-toggle="${si}">
            <span class="cd-step-head__title">${esc(kind)}</span>
            ${qs.length ? `<span class="cd-step-head__count">${qs.length} 题</span>` : ''}
            <span class="cd-step-head__arrow">${icon(collapsed ? 'chevron-down' : 'chevron-up', 16)}</span>
          </button>
          ${!collapsed && leaderNote ? `<p class="cd-step-note">${rich(leaderNote)}</p>` : ''}
          ${!collapsed ? `<div class="cd-list-stack">${cardsHtml}</div>` : ''}
        </section>
      `;
    })
    .join('');

  const allInsights = Object.values(store.all('insights'))
    .filter((i) => i.bookId === bk.id && Number(i.chapter) === ch)
    .sort((a, b) => a.updated - b.updated);

  const renderInsightCard = (kind: 'christ' | 'light', title: string, hint: string, ph: string) => {
    const mine = allInsights.filter((i) => i.kind === kind);
    return `
      <div class="cd-insight-card">
        <div class="cd-insight-card__title cd-inline-flex">${icon(kind === 'christ' ? 'cross' : 'sparkles', 17)}<span>${title}</span></div>
        <p class="cd-insight-card__hint">${hint}</p>
        ${mine
          .map(
            (item) => `
            <div class="cd-insight-item">
              <span>${esc(String(item.text || ''))}</span>
              <button type="button" class="cd-icon-mini" data-del-insight="${esc(String(item.id || ''))}" aria-label="删除">${icon('xmark', 15)}</button>
            </div>`
          )
          .join('')}
        <div class="cd-insight-input-row">
          <input class="cd-input" type="text" data-insight-input="${kind}" placeholder="${ph}">
          <button type="button" class="cd-btn cd-btn-clay" data-save-insight="${kind}">存</button>
        </div>
      </div>
    `;
  };

  const bgItems = lesson.context?.historicalBackground?.filter(Boolean) || [];
  const bgOpen = Boolean(openQuestions.get(-1));
  const bgHtml = bgItems.length
    ? `
      <div class="cd-card cd-bg-card">
        <button type="button" class="cd-bg-toggle" data-bg-toggle="1" aria-expanded="${bgOpen}">
          <span class="cd-bg-toggle__title">背景速查</span>
          <span class="cd-step-head__count">${bgItems.length} 条</span>
          <span class="cd-step-head__arrow">${icon(bgOpen ? 'chevron-up' : 'chevron-down', 15)}</span>
        </button>
        ${
          bgOpen
            ? `<ul class="cd-bg-list">${bgItems.map((b) => `<li>${rich(b)}</li>`).join('')}</ul>`
            : ''
        }
      </div>
    `
    : '';

  return `
    <div class="cd-study-wrap">
      <div class="cd-card cd-lesson-head">
        <h2 class="cd-lesson-head__title">${esc(lesson.title)}</h2>
        ${lesson.bigIdea ? `<p class="cd-lesson-head__idea">${rich(lesson.bigIdea)}</p>` : ''}
      </div>

      ${bgHtml}

      ${sectionsHtml}

      <div class="cd-closing-wrap">
        <div class="cd-closing-label">查完这一章，停在两件事上</div>
        ${renderInsightCard(
          'christ',
          '这段怎样指向基督',
          '问「这段在神救赎故事的哪一环」，不要硬挤预表。诚实的答案常常是：这段显出人的罪与神的圣洁，所以我们需要一位救主。',
          '写下这一段怎样指向祂…'
        )}
        ${renderInsightCard(
          'light',
          '此刻圣灵光照了什么',
          '先安静一分钟再写。写下来的是领受和回应，不是「这节的意思是」——那是解释环节的事。',
          '写下此刻领受到的…'
        )}
      </div>

      <footer class="cd-tool-note">
        <div class="cd-tool-note__title">工具只做参考</div>
        <p class="cd-tool-note__p">智能工具能帮我们更方便地查找资料、提供线索，却不能叫人认识神。</p>
        <div class="cd-life-quote">
          <div class="cd-life-quote__label">真正的生命</div>
          <div class="cd-life-row"><b>来自上帝</b><span>约翰福音 3:16</span></div>
          <div class="cd-life-row"><b>来自基督耶稣的救赎</b><span>以弗所书 1:7</span></div>
          <div class="cd-life-row"><b>来自圣灵的感动</b><span>约翰福音 16:13</span></div>
        </div>
        <div class="cd-come-quote">
          <p>「你们查考圣经……给我作见证的就是这经。然而，你们不肯到我这里来得生命。」</p>
          <span>约翰福音 5:39-40</span>
        </div>
        <p class="cd-tool-note__small">圣经才是最终的权威。这里的资料由编者借助智能工具整理，只能帮你查找，不能代替圣经；请亲自查考（使徒行传 17:11），求圣灵光照。</p>
        <div class="cd-tool-note__links">
          <a class="cd-inline-flex" href="https://cd.askbible.me/method/" target="_top">看我们公开的理念与方法 ${icon('chevron-right', 13)}</a>
        </div>
      </footer>
    </div>
  `;
}

export function bindStudyTabEvents(container: HTMLElement, ctx: StudyRenderCtx) {
  const { lesson, bk, ch, fieldMode, collapsedSteps, openQuestions, store, bridge, onRerender, onJumpToBible } = ctx;
  if (!lesson) return;

  container.querySelectorAll<HTMLElement>('[data-bg-toggle]').forEach((btn) => {
    btn.addEventListener('click', () => {
      openQuestions.set(-1, !openQuestions.get(-1));
      onRerender();
    });
  });

  container.querySelectorAll<HTMLElement>('[data-step-toggle]').forEach((btn) => {
    btn.addEventListener('click', () => {
      const si = Number(btn.dataset.stepToggle);
      if (collapsedSteps.has(si)) collapsedSteps.delete(si);
      else collapsedSteps.add(si);
      onRerender();
    });
  });

  container.querySelectorAll<HTMLElement>('[data-q-toggle]').forEach((card) => {
    card.addEventListener('click', (e) => {
      const target = e.target as HTMLElement;
      if (target.closest('[data-q-fav]') || target.closest('[data-jump-bible]') || target.closest('.cd-q-clip')) return;
      const num = Number(card.dataset.qToggle);
      const defaultOpen = !fieldMode && card.dataset.qKind !== '观察';
      const cur = openQuestions.has(num) ? openQuestions.get(num)! : defaultOpen;
      openQuestions.set(num, !cur);
      onRerender();
    });
  });

  const qClips = ctx.qClips || {};
  container.querySelectorAll<HTMLButtonElement>('[data-q-clip]').forEach((btn) => {
    btn.addEventListener('click', (e) => {
      e.stopPropagation();
      const num = btn.dataset.qClip || '';
      const clip = qClips[num];
      if (!clip) return;
      const clipKey = btn.dataset.qClipKey || `${bk.id.toUpperCase()}.${ch}#${num}`;
      void bridge.call('shell.haptic', { style: 'light' });
      playTingdaoClip(clip, bk.id, bk.name, ch, clipKey);
    });
  });

  container.querySelectorAll<HTMLElement>('.cd-q-clip__ext').forEach((el) => {
    el.addEventListener('click', (e) => {
      e.stopPropagation();
    });
  });

  container.querySelectorAll<HTMLElement>('[data-jump-bible]').forEach((el) => {
    el.addEventListener('click', (e) => {
      e.stopPropagation();
      onJumpToBible();
    });
  });

  container.querySelectorAll<HTMLElement>('[data-q-fav]').forEach((btn) => {
    btn.addEventListener('click', (e) => {
      e.stopPropagation();
      const num = Number(btn.dataset.qFav);
      const qKey = `${lesson.id || `${bk.id}.${ch}`}#${num}`;
      const existing = store.get('questions', qKey);
      if (existing?.favorite) store.del('questions', qKey);
      else store.put('questions', qKey, { key: { lessonId: lesson.id || `${bk.id}.${ch}`, number: num }, favorite: true });
      void bridge.call('shell.haptic', { style: 'light' });
      onRerender();
    });
  });

  container.querySelectorAll<HTMLElement>('[data-save-insight]').forEach((btn) => {
    btn.addEventListener('click', () => {
      const kind = btn.dataset.saveInsight as 'christ' | 'light';
      const input = container.querySelector<HTMLInputElement>(`[data-insight-input="${kind}"]`);
      const text = input?.value.trim() || '';
      if (!text) return;
      const id = `ins_${Date.now()}`;
      store.put('insights', id, { id, kind, bookId: bk.id, bookName: bk.name, chapter: ch, text, keep: false });
      void bridge.call('shell.haptic', { style: 'success' });
      onRerender();
    });
  });

  container.querySelectorAll<HTMLElement>('[data-del-insight]').forEach((btn) => {
    btn.addEventListener('click', () => {
      const id = btn.dataset.delInsight;
      if (id) store.del('insights', id);
      onRerender();
    });
  });
}

export function syncStudyClipButtons(container: HTMLElement): void {
  const st = getTingdaoPlayState();
  container.querySelectorAll<HTMLButtonElement>('[data-q-clip]').forEach((btn) => {
    const clipKey = btn.dataset.qClipKey || '';
    const lessonKey = btn.dataset.qClipLesson || '';
    const isCur = Boolean(clipKey && st.key === lessonKey && st.clipKey === clipKey);
    const isPlay = isCur && st.playing;
    btn.classList.toggle('is-active', isCur);
    btn.classList.toggle('is-playing', isPlay);
    btn.setAttribute('aria-pressed', isPlay ? 'true' : 'false');
    const ico = btn.querySelector<HTMLElement>('.cd-q-clip__ico');
    if (ico) ico.innerHTML = icon(isPlay ? 'pause' : 'play', 12);
  });
}
