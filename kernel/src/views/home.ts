/**
 * 查到首页（1:1 还原自原版 Home.kt / Home.swift + Verse.kt）：
 * 查到 + 主题经文（路 24:27）→ 查经日程 → 最近看过 → 方法对照（三条判准 + 带组现场）→ 工具只做参考落款
 */
import type { ChaDaoBridge } from '../bridge/contract';
import type { ContentRepo, IndexData } from '../data/content-repo';
import type { UserStore } from '../data/user-store';
import { icon } from '../ui/icons';

function esc(s: string): string {
  return String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]!));
}

function renderRule(
  num: string,
  before: string,
  bold: string,
  after: string,
  ref: string,
  quote: string,
  href: string
): string {
  return `
    <div class="cd-rule-row">
      <span class="cd-rule-num">${num}</span>
      <div class="cd-rule-body">
        <p class="cd-rule-text">${esc(before)}<b>${esc(bold)}</b>${esc(after)}</p>
        <a class="cd-rule-ref" href="${href}">${esc(ref)}「${esc(quote)}」</a>
      </div>
    </div>
  `;
}

interface SyncedReadingPlanItem {
  itemKey: string;
  bookId: string;
  startChapter: number;
  endChapter: number;
  label: { zhCN: string };
  done: boolean;
}

interface SyncedReadingPlanSummary {
  planName: { zhCN: string };
  doneCount: number;
  totalCount: number;
  items: SyncedReadingPlanItem[];
}

function getLocalTzDate(): string {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
}

export function mountHomeView(
  container: HTMLElement,
  idx: IndexData,
  store: UserStore,
  bridge?: ChaDaoBridge,
  repo?: ContentRepo,
) {
  let criteriaOpen = false;
  let syncedPlan: SyncedReadingPlanSummary | null = null;
  let signedIn = false;

  function render() {
    const recent = store.recent();
    const last = recent[0];
    const plans = Object.values(store.all('plans')).sort((a, b) => b.updated - a.updated);
    const nextPlan = plans[0];

    const heroBookId = last ? last.b : nextPlan?.bookId ? String(nextPlan.bookId) : 'JHN';
    const heroCh = last ? last.c : Number(nextPlan?.startChapter || 5) || 5;
    const heroBook = idx.books.find((b) => b.id === heroBookId);
    const heroBookName = last ? last.n : heroBook?.name || String(nextPlan?.bookName || '约翰福音');
    const heroLessonTitle = idx.t[`${heroBookId}.${heroCh}`] || '';
    const heroHref = `#/${esc(heroBookId)}/${heroCh}?tab=study`;

    const fieldRules: Array<[string, string, string]> = [
      ['30%', '我说话的上限', '会后自查第一条：超过 30% 就是我在讲课，不是在带组。'],
      ['7 秒', '问完之后的沉默', '问完数七秒再开口。最好的答案通常在第五秒之后。'],
      ['30 秒', '一次回应的上限', '超过 30 秒的分享，温和地接一句「这一点我们待会儿接着说」。'],
      ['0 人', '允许全程不说话的人数', '每个人都要开口，哪怕只是读一节经文。'],
    ];

    container.innerHTML = `
      <div class="cd-home-top">
        <p class="cd-tagline">归纳法小组查经 · 观察 · 解释 · 神学综合 · 应用</p>

        <section class="cd-verse-card" aria-label="定盘经文">
          <p class="cd-verse-card__label">定盘经文</p>
          <p class="cd-verse-card__text">于是从摩西和众先知起，凡经上所指着自己的话都给他们讲解明白了。</p>
          <p class="cd-verse-card__ref"><a href="#/LUK/24">路加福音 24:27</a></p>
        </section>

        ${
          last
            ? `<section class="cd-hero" aria-label="继续上次查经">
                <div class="cd-hero__top">
                  <span class="cd-hero__pill">继续上次查经</span>
                  <span class="cd-hero__book">${esc(heroBookName)}</span>
                </div>
                <h2 class="cd-hero__title">${esc(heroBookName)} 第 ${heroCh} 章</h2>
                <p class="cd-hero__sub">${esc(heroLessonTitle || '归纳法四步：观察 · 解释 · 神学综合 · 应用')}</p>
                <div class="cd-hero__foot">
                  <span class="cd-hero__stat">左边经文 · 右边归纳查经引导</span>
                  <a class="cd-hero__cta" href="${heroHref}">${icon('book-open', 14)}<span>接着查</span></a>
                </div>
              </section>`
            : `<section class="cd-hero" aria-label="开始查经">
                <p class="cd-hero__sub">从一章开始 · 归纳法四步带组</p>
                <h2 class="cd-hero__title">${esc(heroBookName)} 第 ${heroCh} 章</h2>
                <p class="cd-hero__sub">${esc(heroLessonTitle || '先看经文说了什么，再一起走向基督与生命回应')}</p>
                <a class="cd-hero__btn" href="${heroHref}">${icon('book-open', 16)}<span>开始查经</span></a>
              </section>`
        }
      </div>

      <div class="cd-home-stack">
        ${
          syncedPlan && syncedPlan.items.length > 0
            ? `<section class="cd-home-sec" aria-label="今日读经计划">
                <div class="cd-sec-head">
                  <h2 class="cd-sec-label">${esc(syncedPlan.planName.zhCN)} · 今日 ${syncedPlan.doneCount}/${syncedPlan.totalCount}</h2>
                  <a class="cd-sec-action" href="https://askbible.me/plan" target="_blank" rel="noopener noreferrer">去读经</a>
                </div>
                <div class="cd-group-card">
                  ${syncedPlan.items
                    .map(
                      (it) =>
                        `<a class="cd-row" href="#/${esc(it.bookId)}/${it.startChapter}">
                          <div class="cd-row__lead${it.done ? ' is-done' : ''}">${icon(it.done ? 'check' : 'book-open', 18)}</div>
                          <div class="cd-row__main">
                            <div class="cd-row__title">
                              <span>${esc(it.label.zhCN)}</span>
                              ${it.done ? '<span class="cd-row__badge">已读</span>' : ''}
                            </div>
                            <div class="cd-row__caption">${it.done ? '今日已读 · 点此查看本章归纳查经' : '点此打开本章经文与归纳查经问题'}</div>
                          </div>
                          <span class="cd-chevron">${icon('chevron-right', 15)}</span>
                        </a>`,
                    )
                    .join('')}
                </div>
                ${
                  !signedIn
                    ? `<p class="cd-sec-hint">登录同一邮箱账号后，自动同步 AskBible、看到与听到的读经打卡进度。</p>`
                    : ''
                }
              </section>`
            : ''
        }

        <section class="cd-home-sec">
          <div class="cd-sec-head">
            <h2 class="cd-sec-label">查经日程</h2>
            <a class="cd-sec-action" href="#/plans">日历</a>
          </div>
          <div class="cd-group-card">
            ${
              nextPlan
                ? `<a class="cd-row" href="#/plans">
                    <div class="cd-row__lead">${icon('calendar', 19)}</div>
                    <div class="cd-row__main">
                      <div class="cd-row__title"><span>${esc(String(nextPlan.title || '小组查经计划'))}</span></div>
                      <div class="cd-row__caption">${esc(String(nextPlan.bookName || ''))} · 起点第 ${esc(String(nextPlan.startChapter || 1))} 章</div>
                    </div>
                    <span class="cd-chevron">${icon('chevron-right', 15)}</span>
                  </a>`
                : `<a class="cd-row" href="#/plans">
                    <div class="cd-row__lead">${icon('calendar', 19)}</div>
                    <div class="cd-row__main">
                      <div class="cd-row__title"><span>排一轮小组查经</span></div>
                      <div class="cd-row__caption">定好哪一卷、每次几章、星期几，整轮日期自动排开</div>
                    </div>
                    <span class="cd-chevron">${icon('chevron-right', 15)}</span>
                  </a>`
            }
          </div>
        </section>

        ${
          recent.length
            ? `<section class="cd-home-sec">
                <div class="cd-sec-head"><h2 class="cd-sec-label">最近看过</h2></div>
                <div class="cd-group-card">
                  ${recent
                    .slice(0, 5)
                    .map((r) => {
                      const sub = idx.t[`${r.b}.${r.c}`] || '经文与归纳查经';
                      return `<a class="cd-row" href="#/${esc(r.b)}/${r.c}">
                        <div class="cd-row__lead">${icon('book-open', 18)}</div>
                        <div class="cd-row__main">
                          <div class="cd-row__title"><span>${esc(r.n)} 第 ${r.c} 章</span></div>
                          <div class="cd-row__caption">${esc(sub)}</div>
                        </div>
                        <span class="cd-chevron">${icon('chevron-right', 15)}</span>
                      </a>`;
                    })
                    .join('')}
                </div>
              </section>`
            : ''
        }

        <section class="cd-home-sec">
          <div class="cd-sec-head"><h2 class="cd-sec-label">方法对照</h2></div>

          <div class="cd-card cd-criteria-card">
            <div class="cd-criteria-head">
              <b>三条判准</b>
              <span>两条判内容，一条判去向</span>
            </div>
            ${renderRule(
              '1',
              '如果本次讲的，一个无神论者也能完全同意，那',
              '可能',
              '是道德，不是福音。',
              '加 5:11',
              '十字架讨厌的地方就没有了',
              '#/GAL/5'
            )}
            ${renderRule(
              '2',
              '如果本次讲的，在经文里指不出来，那',
              '可能',
              '是你加的，不是圣经说的。',
              '林前 4:6',
              '不可过于圣经所记',
              '#/1CO/4'
            )}
            ${renderRule(
              '3',
              '如果查完之后，人只是',
              '多知道了一些知识',
              '，没有被带到祂面前，那可能是查考知识，不是来得生命。',
              '约 5:39-40',
              '你们查考圣经……然而你们不肯到我这里来得生命',
              '#/JHN/5'
            )}

            ${
              criteriaOpen
                ? `<div class="cd-criteria-more">
                    <div class="cd-caught"><b>被第 1 条抓住</b><span>追问：那我们的力量从哪里来？</span></div>
                    <div class="cd-caught"><b>被第 2 条抓住</b><span>追问：你从哪一节看出来的？</span></div>
                    <div class="cd-caught"><b>被第 3 条抓住</b><span>追问：本次我们看见祂什么？这段现在在对你说什么？</span></div>
                    <p class="cd-criteria-note">能过第 2 条的话，通常都指得出具体某一节。指不出节的，多半就是加进去的。</p>
                    <p class="cd-criteria-note">第 3 条不靠再讲一段：问完就停，留几分钟安静，让各人自己说圣灵光照了什么。替圣灵总结，就是把第三条又变回第一条。</p>
                    <hr class="cd-divider">
                    <div class="cd-basis-title">凭什么这么说</div>
                    <div class="cd-basis">
                      <div class="cd-basis__head"><b>第 1 条</b><span>加 5:11 · 林前 1:23 · 林前 2:14</span></div>
                      <p>这一条是推出来的，不是经文原话。前提是十字架本身带着冒犯：保罗说「十字架讨厌的地方就没有了」，意思是冒犯没了，说明内容被换掉了。反过来，罗 2:14-15 说律法的功用刻在人心里——所以无神论者认同「要诚实、要饶恕」是正常的。第 1 条不是说凡他同意的都错，而是说本次的落点如果整个不需要神也成立，那讲的是道德。</p>
                    </div>
                    <div class="cd-basis">
                      <div class="cd-basis__head"><b>第 2 条</b><span>林前 4:6 · 箴 30:6 · 可 7:7-8 · 徒 17:11</span></div>
                      <p>几乎是经文原话。「不可过于圣经所记」「他的言语，你不可加添」；耶稣责备的是「将人的吩咐当作道理教导人」。徒 17:11 的庇哩亚人「天天考查圣经，要晓得这道是与不是」——第 2 条要求的动作，圣经里本来就有人在做。</p>
                    </div>
                    <div class="cd-basis">
                      <div class="cd-basis__head"><b>第 3 条</b><span>约 5:39-40 · 路 24:27, 32 · 林前 8:1 · 雅 1:22</span></div>
                      <p>约 5:39-40 是耶稣直接描述的状态：查考了，却没来得生命。路 24:27 是它的正面版本——祂亲自把整本圣经讲成指向他自己，24:32 的「心火热」就是查到了的样子。</p>
                    </div>
                  </div>`
                : ''
            }

            <div class="cd-criteria-actions">
              <button type="button" class="cd-link-btn cd-inline-flex" data-toggle-criteria>${criteriaOpen ? `收起 ${icon('chevron-up', 14)}` : `被抓住了怎么问 ${icon('chevron-down', 14)}`}</button>
              <a class="cd-link-muted cd-inline-flex" href="https://cd.askbible.me/method/09" target="_top">读全文 ${icon('chevron-right', 14)}</a>
            </div>
          </div>

          <div class="cd-field-wrap">
            <div class="cd-field-label">带组现场</div>
            <div class="cd-list-stack">
              ${fieldRules
                .map(
                  ([n, title, detail]) => `
                  <div class="cd-card cd-field-row">
                    <span class="cd-field-num">${esc(n)}</span>
                    <div class="cd-field-body">
                      <b>${esc(title)}</b>
                      <p>${esc(detail)}</p>
                    </div>
                  </div>`
                )
                .join('')}
            </div>
          </div>
        </section>

        <footer class="cd-tool-note">
          <div class="cd-tool-note__title">工具只做参考</div>
          <p class="cd-tool-note__p">智能工具能帮我们更方便地查找资料、提供线索，却不能叫人认识神。</p>
          <div class="cd-life-quote">
            <div class="cd-life-quote__label">真正的生命</div>
            <div class="cd-life-row"><b>来自上帝</b><span>约翰福音 3:16</span></div>
            <div class="cd-life-row"><b>来自基督耶稣的救赎</b><span>以弗所书 1:7</span></div>
            <div class="cd-life-row"><b>来自圣灵的感动</b><span>约翰福音 16:13</span></div>
          </div>
          <p class="cd-tool-note__small">圣经才是最终的权威。这里的资料由编者借助智能工具整理，只能帮你查找，不能代替圣经；请亲自查考（使徒行传 17:11），求圣灵光照。</p>
          <div class="cd-tool-note__links">
            <span>我们的理念、方法都公开</span>
            <a class="cd-inline-flex" href="https://cd.askbible.me/method/00" target="_top">理念 ${icon('chevron-right', 13)}</a>
            <a class="cd-inline-flex" href="https://cd.askbible.me/method/" target="_top">方法 ${icon('chevron-right', 13)}</a>
          </div>
        </footer>
      </div>
    `;

    container.querySelector('[data-toggle-criteria]')?.addEventListener('click', () => {
      criteriaOpen = !criteriaOpen;
      render();

  if (repo) {
    const recent = store.recent();
    const last = recent[0];
    const plans = Object.values(store.all('plans')).sort((a, b) => b.updated - a.updated);
    const nextPlan = plans[0];
    const heroBookId = last ? last.b : nextPlan?.bookId ? String(nextPlan.bookId) : 'JHN';
    const heroCh = last ? last.c : Number(nextPlan?.startChapter || 5) || 5;
    const heroBook = idx.books.find((b) => b.id === heroBookId);
    if (heroBook) {
      let includeEn = false;
      try {
        includeEn = localStorage.getItem('cd-bmode') !== 'zh';
      } catch {
        /* ignore */
      }
      const win = window as Window & { requestIdleCallback?: (cb: () => void, opts?: { timeout: number }) => number };
      const prefetch = () => repo.prefetchChapter(heroBook, heroCh, includeEn);
      if (typeof win.requestIdleCallback === 'function') win.requestIdleCallback(prefetch, { timeout: 1200 });
      else window.setTimeout(prefetch, 350);
    }
  }
    });
  }

  render();

  if (repo) {
    const recent = store.recent();
    const last = recent[0];
    const plans = Object.values(store.all('plans')).sort((a, b) => b.updated - a.updated);
    const nextPlan = plans[0];
    const heroBookId = last ? last.b : nextPlan?.bookId ? String(nextPlan.bookId) : 'JHN';
    const heroCh = last ? last.c : Number(nextPlan?.startChapter || 5) || 5;
    const heroBook = idx.books.find((b) => b.id === heroBookId);
    if (heroBook) {
      let includeEn = false;
      try {
        includeEn = localStorage.getItem('cd-bmode') !== 'zh';
      } catch {
        /* ignore */
      }
      const win = window as Window & { requestIdleCallback?: (cb: () => void, opts?: { timeout: number }) => number };
      const prefetch = () => repo.prefetchChapter(heroBook, heroCh, includeEn);
      if (typeof win.requestIdleCallback === 'function') win.requestIdleCallback(prefetch, { timeout: 1200 });
      else window.setTimeout(prefetch, 350);
    }
  }

  // 异步拉取与 AskBible / 看到互通的今日读经计划（只读展示与一键跳查，不自动勾已读）
  void (async () => {
    try {
      let token = '';
      if (bridge) {
        const sess = await bridge
          .call<{ signedIn?: boolean; token?: string }>('auth.getSession')
          .catch((): { signedIn?: boolean; token?: string } => ({ signedIn: false }));
        if (sess?.signedIn && sess.token) {
          signedIn = true;
          token = sess.token;
        }
      }
      const tzDate = getLocalTzDate();
      const query = token
        ? `?tzDate=${encodeURIComponent(tzDate)}`
        : `?tzDate=${encodeURIComponent(tzDate)}&preview=1`;
      const headers: Record<string, string> = { Accept: 'application/json' };
      if (token) headers.Authorization = `Bearer ${token}`;
      const res = await fetch(`https://sync.askbible.me/v1/sync/reading/summary${query}`, {
        method: 'GET',
        credentials: 'include',
        headers,
        cache: 'no-store',
      });
      if (!res.ok) return;
      const data = (await res.json().catch(() => null)) as {
        ok?: boolean;
        signedIn?: boolean;
        summary?: { todayPlan?: SyncedReadingPlanSummary };
      } | null;
      if (data?.ok && data.summary?.todayPlan?.items?.length) {
        if (data.signedIn) signedIn = true;
        syncedPlan = data.summary.todayPlan;
        if (container.isConnected) render();
      }
    } catch {
      /* 离线静默降级 */
    }
  })();
}
