/**
 * 接着查 / 章页（1:1 对齐原版 Chapter.kt + Read.kt + Study.kt）：
 * 顶栏两行（返回 + 上下章/目录/画笔/朗读/更多；书名章号 + 圣经/查经分段切换）
 * 圣经：诗 119:18 祷告行 + 段落连排 + 小标题 + 只看主版本/两栏对照/只看对照 + 画笔浮条
 * 查经：交由 reader-study.ts 渲染
 */
import type { ChaDaoBridge } from '../bridge/contract';
import type { BookMeta, ContentRepo, IndexData, LessonData } from '../data/content-repo';
import { loadChapterTingdao, type ChapterTingdaoResult } from '../data/tingdao-audio';
import type { UserStore } from '../data/user-store';
import { icon } from '../ui/icons';
import {
  mountChapterTingdaoBar,
  onTingdaoPlayStart,
  pauseTingdaoIfPlaying,
  subscribeTingdaoState,
} from '../ui/tingdao-player';
import { bindStudyTabEvents, renderStudyTabHtml, syncStudyClipButtons } from './reader-study';

function esc(s: string): string {
  return String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]!));
}

type BibleMode = 'zh' | 'both' | 'en';
type PenColor = 'yellow' | 'green' | 'blue' | 'pink';

interface ParaBlock {
  verses: number[];
  kind: string;
}

function buildParagraphs(total: number, starts: unknown): ParaBlock[] {
  if (total <= 0) return [];
  const rawList: Array<{ v: number; k: string }> = [];
  if (Array.isArray(starts)) {
    for (const item of starts) {
      if (typeof item === 'number') rawList.push({ v: item, k: 'p' });
      else if (item && typeof item === 'object' && typeof (item as { v?: number }).v === 'number') {
        rawList.push({ v: (item as { v: number }).v, k: String((item as { k?: string }).k || 'p') });
      }
    }
  }
  const valid = rawList.filter((x) => x.v >= 1 && x.v <= total).sort((a, b) => a.v - b.v);
  if (!valid.length) return [{ verses: Array.from({ length: total }, (_, i) => i + 1), kind: 'p' }];
  const out: ParaBlock[] = [];
  if (valid[0].v > 1) {
    out.push({ verses: Array.from({ length: valid[0].v - 1 }, (_, i) => i + 1), kind: 'p' });
  }
  valid.forEach((s, i) => {
    const end = i + 1 < valid.length ? valid[i + 1].v - 1 : total;
    if (s.v <= end) {
      out.push({ verses: Array.from({ length: end - s.v + 1 }, (_, idx) => s.v + idx), kind: s.k });
    }
  });
  return out;
}

export interface ReaderRouteOpts {
  tab?: 'bible' | 'study';
  verse?: number;
  mode?: 'live' | 'default';
  fromAskBible?: boolean;
  askBibleRef?: string;
}

export interface ReaderPreloadedData {
  zhVerses: string[];
  enVerses: string[];
  lesson: LessonData | null;
  bookHeadings: Record<string, Array<{ v: number; zh: string }>>;
  bookParas: Record<string, unknown>;
}

function readBibleMode(): BibleMode {
  try {
    const m = localStorage.getItem('cd-bmode');
    if (m === 'both' || m === 'en') return m;
  } catch {
    /* ignore */
  }
  return 'zh';
}

export async function loadReaderData(
  bk: BookMeta,
  ch: number,
  repo: ContentRepo,
): Promise<ReaderPreloadedData> {
  const needEn = readBibleMode() !== 'zh';
  const [zhVerses, enVerses, lesson, meta] = await Promise.all([
    repo.verses(bk.id, ch, 'cuv').catch(() => [] as string[]),
    needEn ? repo.verses(bk.id, ch, 'web').catch(() => [] as string[]) : Promise.resolve([] as string[]),
    bk.les.includes(ch) ? repo.lesson(bk.id, ch).catch(() => null) : Promise.resolve<LessonData | null>(null),
    repo.bookMeta(bk.id).catch(() => ({ h: {}, p: {} })),
  ]);
  return {
    zhVerses,
    enVerses,
    lesson,
    bookHeadings: meta.h || {},
    bookParas: meta.p || {},
  };
}

let cancelAdjacentPrefetch: (() => void) | null = null;
let cleanupReaderTingdao: (() => void) | null = null;
let readerEventsAC: AbortController | null = null;
let readerMountSeq = 0;

export async function mountReaderView(
  container: HTMLElement,
  idx: IndexData,
  bk: BookMeta,
  ch: number,
  repo: ContentRepo,
  store: UserStore,
  bridge: ChaDaoBridge,
  routeOpts?: ReaderRouteOpts,
  preloaded?: ReaderPreloadedData,
) {
  if (cancelAdjacentPrefetch) {
    cancelAdjacentPrefetch();
    cancelAdjacentPrefetch = null;
  }
  if (cleanupReaderTingdao) {
    cleanupReaderTingdao();
    cleanupReaderTingdao = null;
  }
  if (readerEventsAC) {
    readerEventsAC.abort();
    readerEventsAC = null;
  }
  const myMountSeq = ++readerMountSeq;

  store.recordVisit(bk.id, bk.name, ch, bk.les.includes(ch));
  if (!preloaded) {
    container.innerHTML = `<div class="cd-loading">正在打开 ${esc(bk.name)} ${ch}…</div>`;
  }
  const data = preloaded ?? (await loadReaderData(bk, ch, repo));
  if (myMountSeq !== readerMountSeq) return;

  let { zhVerses, enVerses } = data;
  const { lesson, bookHeadings, bookParas } = data;

  const headMap = new Map<number, string>();
  if (lesson?.structure?.length) {
    for (const s of lesson.structure) {
      const m = String(s.verses || '').match(/^(?:\d+[:：])?(\d+)/);
      if (m && s.label) {
        const vStart = Number(m[1]);
        if (vStart >= 1 && !headMap.has(vStart)) headMap.set(vStart, s.label);
      }
    }
  }
  if (headMap.size === 0) {
    const chHeads = bookHeadings?.[String(ch)] || [];
    for (const h of chHeads) if (h.zh) headMap.set(h.v, h.zh);
  }
  const paras = buildParagraphs(zhVerses.length, bookParas?.[String(ch)]);

  let activeTab: 'bible' | 'study' =
    routeOpts?.tab === 'study' && lesson ? 'study' : routeOpts?.tab === 'bible' ? 'bible' : 'bible';
  let penOn = false;
  let penColor: PenColor = (localStorage.getItem('cd-pen') as PenColor) || 'yellow';
  let bibleMode: BibleMode = (localStorage.getItem('cd-bmode') as BibleMode) || 'zh';
  let fieldMode = routeOpts?.mode === 'live' ? true : localStorage.getItem('cd-field') === '1';
  let fontSize = Number(localStorage.getItem('cd-fsize') || '17') || 17;
  let speaking = false;
  let moreOpen = false;
  let floatDismissed = (() => {
    try {
      return sessionStorage.getItem('cd-float-app-dismiss-v1') === '1';
    } catch {
      return false;
    }
  })();
  const isWebUninstalled =
    !bridge.isNative &&
    !window.matchMedia('(display-mode: standalone)').matches &&
    !(window.navigator as Navigator & { standalone?: boolean }).standalone;
  const isIosWeb =
    isWebUninstalled &&
    (/iPad|iPhone|iPod/.test(navigator.userAgent) ||
      (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1));
  const askBibleReturnHref = (() => {
    const raw = (routeOpts?.askBibleRef || '').trim();
    const m = /^([1-3]?[A-Za-z]{2,4})\.(\d+)$/.exec(raw);
    if (m) return `https://askbible.me/read/${m[1].toUpperCase()}/${Number(m[2])}`;
    return `https://askbible.me/read/${bk.id}/${ch}`;
  })();
  const collapsedSteps = new Set<number>();
  if (!fieldMode && lesson?.flow) {
    lesson.flow.forEach((_, i) => {
      if (i > 0) collapsedSteps.add(i);
    });
  }
  const openQuestions = new Map<number, boolean>();

  const MERGED_VERSE_RE = /^[\s]*(?:[并並併][于於]上[节節][。.]?|[（(][见見]上[节節][）)][。.]?)[\s]*$/;
  const groupByPrimary = new Map<number, { start: number; end: number; label: string; covered: number[] }>();
  const primaryOfVerse = new Map<number, number>();
  let lastGroup: { start: number; end: number; label: string; covered: number[] } | null = null;
  for (let v = 1; v <= zhVerses.length; v += 1) {
    const raw = (zhVerses[v - 1] || '').trim();
    if (MERGED_VERSE_RE.test(raw) && lastGroup) {
      lastGroup.end = v;
      lastGroup.covered.push(v);
      lastGroup.label = `${lastGroup.start}-${lastGroup.end}`;
      primaryOfVerse.set(v, lastGroup.start);
    } else {
      lastGroup = { start: v, end: v, label: String(v), covered: [v] };
      groupByPrimary.set(v, lastGroup);
      primaryOfVerse.set(v, v);
    }
  }

  const modeLabels: Record<BibleMode, string> = { zh: '只看主版本', both: '两栏对照', en: '只看对照版本' };
  const hasPrev = ch > 1;
  const hasNext = ch < bk.chapters;

  function renderVerseSpan(v: number, text: string, isEn: boolean, label: string = String(v)): string {
    const k = store.vk(bk.id, ch, v);
    const hl = !isEn ? (store.get('highlights', k)?.color as string | undefined) : undefined;
    const fav = !isEn && store.get('favorites', k) ? icon('star-fill', 12, 'cd-verse-ico') : '';
    const note = !isEn && store.get('notes', k) ? icon('note', 12, 'cd-verse-ico') : '';
    return `<span class="cd-verse-line${hl ? ' hl-' + esc(hl) : ''}${isEn ? ' is-en' : ''}" data-v="${v}"><sup>${esc(label)}</sup>${esc(text)}${fav}${note}${isEn ? ' ' : ''}</span>`;
  }

  function renderBibleHtml(): string {
    const body = paras
      .map((p, pi) => {
        const heading = headMap.get(p.verses[0]);
        const indentCls = p.kind.startsWith('q') ? ' is-poetry' : '';
        let inner = '';
        if (bibleMode === 'both' && enVerses.length) {
          inner = p.verses
            .map((v) => {
              const grp = groupByPrimary.get(v);
              if (!grp) return '';
              const zh = zhVerses[v - 1] || '';
              const en =
                grp.covered.map((cv) => (enVerses[cv - 1] || '').trim()).filter(Boolean).join(' ') ||
                '[Omitted in Majority Text; see CUV]';
              return `<div class="cd-bilingual-v"><div>${renderVerseSpan(v, zh, false, grp.label)}</div><div class="cd-bilingual-en">${renderVerseSpan(v, en, true, grp.label)}</div></div>`;
            })
            .join('');
        } else if (bibleMode === 'en' && enVerses.length) {
          inner = p.verses.map((v) => renderVerseSpan(v, enVerses[v - 1] || '[Omitted in Majority Text; see CUV]', true)).join('');
        } else {
          inner = p.verses
            .map((v) => {
              const grp = groupByPrimary.get(v);
              if (!grp) return '';
              return renderVerseSpan(v, zhVerses[v - 1] || '', false, grp.label);
            })
            .join('');
        }
        return `
          <div class="cd-para${indentCls}">
            ${heading ? `<h3 class="cd-para-head${pi === 0 ? ' is-first' : ''}">${esc(heading)}</h3>` : ''}
            <div class="cd-para-text" style="font-size:${fontSize}px">${inner}</div>
          </div>
        `;
      })
      .join('');

    return `
      <div class="cd-bible-wrap">
        <div class="cd-pray-line">
          <span>求你开我的眼睛，使我看出你律法中的奇妙。</span>
          <small>诗篇 119:18</small>
        </div>
        ${body || '<p class="cd-sub">经文加载中…</p>'}
      </div>
    `;
  }

  function renderMoreMenuHtml(): string {
    const isFav = Boolean(store.get('chapterFavs', `${bk.id}#${ch}`));
    return `<div class="cd-more-menu" data-more-menu>
      <button type="button" data-act="share">${icon('share', 16)}<span>分享本章</span></button>
      <button type="button" data-act="field">${icon('eye', 16)}<span>现场模式 · ${fieldMode ? '开' : '关'}</span></button>
      <button type="button" data-act="fav">${icon(isFav ? 'star-fill' : 'star', 16)}<span>${isFav ? '取消收藏本章' : '收藏本章'}</span></button>
      <button type="button" data-act="mode">${icon('book-open', 16)}<span>经文：${modeLabels[bibleMode]}</span></button>
      <button type="button" data-act="size">${icon('text-size', 16)}<span>字号：${fontSize}px（点切换）</span></button>
    </div>`;
  }

  function renderPenBarHtml(): string {
    return `<div class="cd-pen-bar">
      <span>点哪一节就画哪一节</span>
      <div class="cd-pen-dots">
        ${(['yellow', 'green', 'blue', 'pink'] as const)
          .map(
            (c) =>
              `<button type="button" class="cd-pen-dot is-${c}${penColor === c ? ' is-on' : ''}" data-pick-pen="${c}" aria-label="${c}"></button>`
          )
          .join('')}
      </div>
      <button type="button" class="cd-link-btn" data-close-pen>收笔</button>
    </div>`;
  }

  function syncNavButtons() {
    const penBtn = document.querySelector<HTMLElement>('#cd-nav-reader-tools [data-pen]');
    if (penBtn) penBtn.classList.toggle('is-on', penOn);
    const speakBtn = document.querySelector<HTMLElement>('#cd-nav-reader-tools [data-speak]');
    if (speakBtn) {
      speakBtn.classList.toggle('is-on', speaking);
      speakBtn.innerHTML = speaking ? icon('pause', 17) : icon('play', 17);
    }
  }

  function syncMoreMenuDom() {
    const existing = container.querySelector('[data-more-menu]');
    if (moreOpen && !existing) {
      container.insertAdjacentHTML('afterbegin', renderMoreMenuHtml());
    } else if (!moreOpen && existing) {
      existing.remove();
    }
  }

  function syncPenBarDom() {
    const existing = container.querySelector('.cd-pen-bar');
    if (penOn && activeTab === 'bible' && !existing) {
      container.insertAdjacentHTML('beforeend', renderPenBarHtml());
    } else if ((!penOn || activeTab !== 'bible') && existing) {
      existing.remove();
    }
    syncNavButtons();
  }

  const tdSlot = document.createElement('div');
  tdSlot.className = 'cd-td-slot';
  tdSlot.id = 'cd-tingdao-slot';
  tdSlot.hidden = true;
  let unmountTdBar: (() => void) | null = null;
  let tdData: ChapterTingdaoResult | null = null;
  const unsubTdStart = onTingdaoPlayStart(() => {
    if (speaking) {
      speaking = false;
      void bridge.call('speech.intent', { action: 'stop' });
      syncNavButtons();
    }
  });
  const unsubTdState = subscribeTingdaoState(() => {
    syncStudyClipButtons(container);
  });
  cleanupReaderTingdao = () => {
    unsubTdStart();
    unsubTdState();
    if (unmountTdBar) {
      unmountTdBar();
      unmountTdBar = null;
    }
  };

  const navTools = document.getElementById('cd-nav-reader-tools');
  if (navTools) {
    navTools.innerHTML = `
      <button type="button" class="cd-ch-icon" data-prev ${hasPrev ? '' : 'disabled'} aria-label="上一章">${icon('chevron-left', 19)}</button>
      <button type="button" class="cd-ch-icon" data-next ${hasNext ? '' : 'disabled'} aria-label="下一章">${icon('chevron-right', 19)}</button>
      <button type="button" class="cd-ch-icon${penOn ? ' is-on' : ''}" data-pen aria-label="画笔">${icon('pencil', 18)}</button>
      <button type="button" class="cd-ch-icon${speaking ? ' is-on' : ''}" data-speak aria-label="朗读">${speaking ? icon('pause', 17) : icon('play', 17)}</button>
      <button type="button" class="cd-ch-icon" data-more aria-label="更多">${icon('ellipsis', 19)}</button>
    `;
  }

  function makeStudyCtx() {
    return {
      lesson,
      bk,
      ch,
      fieldMode,
      collapsedSteps,
      openQuestions,
      store,
      bridge,
      qClips: tdData?.qClips,
      onRerender: render,
      onJumpToBible: () => {
        activeTab = 'bible';
        render();
      },
    };
  }

  function render() {
    const studyCtx = makeStudyCtx();
    syncNavButtons();

    container.innerHTML = `
      ${moreOpen ? renderMoreMenuHtml() : ''}
      ${
        lesson
          ? `<div class="cd-segmented" role="tablist" aria-label="阅读与查经切换">
              <button type="button" role="tab" aria-selected="${activeTab === 'bible'}" class="${activeTab === 'bible' ? 'is-on' : ''}" data-tab="bible">圣经</button>
              <button type="button" role="tab" aria-selected="${activeTab === 'study'}" class="${activeTab === 'study' ? 'is-on' : ''}" data-tab="study">查经</button>
            </div>`
          : ''
      }
      <div id="cd-tingdao-anchor"></div>
      ${activeTab === 'bible' || !lesson ? renderBibleHtml() : renderStudyTabHtml(studyCtx)}
      ${
        routeOpts?.fromAskBible && !floatDismissed
          ? `<div class="cd-companion-float" role="region" aria-label="伴读联动与下载">
              <a class="cd-companion-back" href="${esc(askBibleReturnHref)}">${icon('chevron-left', 15)}<span>返回经文</span></a>
              <div class="cd-companion-right">
                ${
                  isWebUninstalled
                    ? `<a class="cd-companion-dl" href="${isIosWeb ? 'https://apps.apple.com/app/id6815240486' : '/download'}"${isIosWeb ? ' target="_blank" rel="noopener"' : ''}>下载「查到」App</a>`
                    : ''
                }
                <button type="button" class="cd-companion-close" data-dismiss-float aria-label="关闭">${icon('xmark', 16)}</button>
              </div>
            </div>`
          : ''
      }
      ${penOn && activeTab === 'bible' ? renderPenBarHtml() : ''}
    `;

    container.querySelector('#cd-tingdao-anchor')?.replaceWith(tdSlot);
    if (activeTab === 'study' && lesson) {
      bindStudyTabEvents(container, studyCtx);
    }
  }

  // 事件委托：每次挂章仅绑一次，消除长章重绘后的反复 bind 成本
  const ac = new AbortController();
  readerEventsAC = ac;
  const navRoot = document.getElementById('cd-navbar') || container;

  navRoot.addEventListener(
    'click',
    (e) => {
      const target = e.target as HTMLElement;
      if (target.closest('#cd-nav-picker')) {
        void import('../ui/bible-catalog').then((m) => m.openCatalogSheet({ bookId: bk.id, chapter: ch }, bridge));
        return;
      }
      if (target.closest('[data-prev]')) {
        if (hasPrev) location.hash = `#/${bk.id}/${ch - 1}${activeTab === 'study' ? '?tab=study' : ''}`;
        return;
      }
      if (target.closest('[data-next]')) {
        if (hasNext) location.hash = `#/${bk.id}/${ch + 1}${activeTab === 'study' ? '?tab=study' : ''}`;
        return;
      }
      if (target.closest('[data-pen]')) {
        penOn = !penOn;
        void bridge.call('shell.haptic', { style: 'light' });
        if (activeTab !== 'bible') {
          activeTab = 'bible';
          render();
        } else {
          syncPenBarDom();
        }
        return;
      }
      if (target.closest('[data-speak]')) {
        speaking = !speaking;
        if (speaking) pauseTingdaoIfPlaying();
        void bridge.call('speech.intent', {
          action: speaking ? 'play' : 'stop',
          book: bk.id,
          chapter: ch,
          verse: 1,
          text: zhVerses.join('。'),
        });
        syncNavButtons();
        return;
      }
      if (target.closest('[data-more]')) {
        moreOpen = !moreOpen;
        syncMoreMenuDom();
      }
    },
    { signal: ac.signal },
  );

  container.addEventListener(
    'click',
    (e) => {
      const target = e.target as HTMLElement;

      if (target.closest('[data-dismiss-float]')) {
        floatDismissed = true;
        try {
          sessionStorage.setItem('cd-float-app-dismiss-v1', '1');
        } catch {
          /* ignore */
        }
        container.querySelector('.cd-companion-float')?.remove();
        return;
      }

      if (target.closest('[data-close-pen]')) {
        penOn = false;
        syncPenBarDom();
        return;
      }

      const pickPenBtn = target.closest<HTMLElement>('[data-pick-pen]');
      if (pickPenBtn) {
        penColor = pickPenBtn.dataset.pickPen as PenColor;
        try {
          localStorage.setItem('cd-pen', penColor);
        } catch {
          /* ignore */
        }
        container.querySelectorAll<HTMLElement>('[data-pick-pen]').forEach((b) => {
          b.classList.toggle('is-on', b.dataset.pickPen === penColor);
        });
        return;
      }

      const actBtn = target.closest<HTMLElement>('[data-act]');
      if (actBtn) {
        const act = actBtn.dataset.act;
        moreOpen = false;
        syncMoreMenuDom();
        if (act === 'share') {
          const url = `https://cd.askbible.me/s/${bk.id.toLowerCase()}${ch}`;
          void bridge.call('sys.shareImage', { text: `${bk.name} 第 ${ch} 章查经预备：${url}` });
        } else if (act === 'field') {
          fieldMode = !fieldMode;
          try {
            localStorage.setItem('cd-field', fieldMode ? '1' : '0');
          } catch {
            /* ignore */
          }
          collapsedSteps.clear();
          if (!fieldMode && lesson?.flow) lesson.flow.forEach((_, i) => { if (i > 0) collapsedSteps.add(i); });
          render();
        } else if (act === 'fav') {
          const key = `${bk.id}#${ch}`;
          if (store.get('chapterFavs', key)) store.del('chapterFavs', key);
          else store.put('chapterFavs', key, { bookId: bk.id, bookName: bk.name, chapter: ch });
        } else if (act === 'mode') {
          const order: BibleMode[] = ['zh', 'both', 'en'];
          bibleMode = order[(order.indexOf(bibleMode) + 1) % order.length];
          try {
            localStorage.setItem('cd-bmode', bibleMode);
          } catch {
            /* ignore */
          }
          if (bibleMode !== 'zh' && enVerses.length === 0) {
            void repo
              .verses(bk.id, ch, 'web')
              .then((vs) => {
                enVerses = vs;
                render();
              })
              .catch(() => {});
          }
          render();
        } else if (act === 'size') {
          const sizes = [15, 17, 19, 21, 23];
          fontSize = sizes[(sizes.indexOf(fontSize) + 1) % sizes.length];
          try {
            localStorage.setItem('cd-fsize', String(fontSize));
          } catch {
            /* ignore */
          }
          container.querySelectorAll<HTMLElement>('.cd-para-text').forEach((el) => {
            el.style.fontSize = `${fontSize}px`;
          });
        }
        return;
      }

      const tabBtn = target.closest<HTMLElement>('[data-tab]');
      if (tabBtn) {
        const nextTab = tabBtn.dataset.tab as 'bible' | 'study';
        if (nextTab !== activeTab) {
          activeTab = nextTab;
          void bridge.call('shell.haptic', { style: 'light' });
          render();
        }
        return;
      }

      const verseEl = target.closest<HTMLElement>('.cd-verse-line');
      if (verseEl && (activeTab === 'bible' || !lesson)) {
        const v = Number(verseEl.dataset.v);
        if (!v) return;
        const k = store.vk(bk.id, ch, v);
        if (penOn) {
          const curColor = store.get('highlights', k)?.color as PenColor | undefined;
          verseEl.classList.remove('hl-yellow', 'hl-green', 'hl-blue', 'hl-pink');
          if (curColor === penColor) {
            store.del('highlights', k);
          } else {
            store.put('highlights', k, { key: { book: bk.id, chapter: ch, verse: v }, color: penColor });
            verseEl.classList.add(`hl-${penColor}`);
          }
          void bridge.call('shell.haptic', { style: 'light' });
        } else {
          openVerseSheet(bk, ch, v, zhVerses[v - 1] || '', store, bridge, render);
        }
      }
    },
    { signal: ac.signal },
  );

  render();
  void loadChapterTingdao(bk.id, ch, bridge).then((res) => {
    if (myMountSeq !== readerMountSeq) return;
    tdData = res;
    if (activeTab === 'study' && lesson && Object.keys(res.qClips || {}).length > 0) {
      const ae = document.activeElement?.tagName;
      if (ae !== 'INPUT' && ae !== 'TEXTAREA') render();
    }
    tdSlot.hidden = false;
    unmountTdBar = mountChapterTingdaoBar(tdSlot, {
      bookId: bk.id,
      bookName: bk.name,
      chapter: ch,
      data: res,
    });
  });
  cancelAdjacentPrefetch = repo.prefetchAdjacent(idx, bk, ch, bibleMode !== 'zh');
  if (routeOpts?.verse && (activeTab === 'bible' || !lesson)) {
    const targetV = bibleMode === 'en' ? routeOpts.verse : (primaryOfVerse.get(routeOpts.verse) ?? routeOpts.verse);
    const target = container.querySelector<HTMLElement>(`.cd-verse-line[data-v="${targetV}"]`);
    if (target) {
      target.scrollIntoView({ behavior: 'smooth', block: 'center' });
      target.classList.add('hl-yellow');
    }
  }
}

function openVerseSheet(
  bk: BookMeta,
  ch: number,
  v: number,
  text: string,
  store: UserStore,
  bridge: ChaDaoBridge,
  onUpdated: () => void
) {
  document.getElementById('sheet')?.remove();
  const k = store.vk(bk.id, ch, v);
  const hl = store.get('highlights', k)?.color as string | undefined;
  const fav = Boolean(store.get('favorites', k));
  const note = String(store.get('notes', k)?.text || '');

  const bd = document.createElement('div');
  bd.id = 'sheet';
  bd.innerHTML = `
    <div class="sh-bd"></div>
    <div class="sh">
      <div class="cd-header" style="margin:0 0 8px">
        <b>${esc(bk.name)} ${ch}:${v}</b>
        <button type="button" class="cd-btn cd-btn-ghost cd-inline-flex" data-fav>${icon(fav ? 'star-fill' : 'star', 15)}<span>${fav ? '已收藏' : '收藏'}</span></button>
      </div>
      <p class="cd-sub" style="margin:0 0 12px">${esc(text)}</p>
      <div class="cd-pill-row" style="margin-bottom:12px">
        ${(['yellow', 'green', 'blue', 'pink'] as const)
          .map(
            (c) =>
              `<button type="button" class="cd-btn cd-btn-ghost cd-inline-flex" data-hl="${c}">${hl === c ? icon('check', 14) : ''}<span>${
                { yellow: '黄', green: '绿', blue: '蓝', pink: '粉' }[c]
              }</span></button>`
          )
          .join('')}
        <button type="button" class="cd-btn cd-btn-ghost" data-hl="">清除</button>
      </div>
      <textarea class="cd-input" rows="3" placeholder="在这一节记一笔…">${esc(note)}</textarea>
      <div class="cd-pill-row" style="margin-top:12px;justify-content:flex-end">
        <button type="button" class="cd-btn" data-save>保存笔记</button>
      </div>
    </div>
  `;
  const close = () => bd.remove();
  bd.querySelector('.sh-bd')?.addEventListener('click', close);
  bd.querySelectorAll<HTMLElement>('[data-hl]').forEach((btn) => {
    btn.addEventListener('click', () => {
      const c = btn.dataset.hl || '';
      if (c) store.put('highlights', k, { key: { book: bk.id, chapter: ch, verse: v }, color: c });
      else store.del('highlights', k);
      void bridge.call('shell.haptic', { style: 'light' });
      close();
      onUpdated();
    });
  });
  bd.querySelector('[data-fav]')?.addEventListener('click', () => {
    if (store.get('favorites', k)) store.del('favorites', k);
    else store.put('favorites', k, { key: { book: bk.id, chapter: ch, verse: v } });
    void bridge.call('shell.haptic', { style: 'success' });
    close();
    onUpdated();
  });
  bd.querySelector('[data-save]')?.addEventListener('click', () => {
    const val = (bd.querySelector('textarea') as HTMLTextAreaElement).value.trim();
    if (val) store.put('notes', k, { key: { book: bk.id, chapter: ch, verse: v }, text: val });
    else store.del('notes', k);
    void bridge.call('shell.haptic', { style: 'success' });
    close();
    onUpdated();
  });
  document.body.appendChild(bd);
}
