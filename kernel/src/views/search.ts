/**
 * 全站搜索页（对齐《03听到》搜索交互：支持搜书卷名、1,189 课课题与 66 卷和合本经文）
 */
import type { ContentRepo, IndexData } from '../data/content-repo';
import { icon } from '../ui/icons';
import { fetchSermons, type SermonItem } from '../data/sermon-suggest';

function esc(s: string): string {
  return String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]!));
}

type CuvWhole = Record<string, string[][]>;
let cuvCache: CuvWhole | null = null;
let cuvLoading: Promise<CuvWhole | null> | null = null;

async function ensureCuvWhole(repo: ContentRepo): Promise<CuvWhole | null> {
  if (cuvCache) return cuvCache;
  if (!cuvLoading) {
    cuvLoading = repo
      .fullCuv()
      .then((d) => {
        if (d) cuvCache = d;
        return d;
      })
      .catch(() => null);
  }
  return cuvLoading;
}

export function mountSearchView(container: HTMLElement, idx: IndexData, repo: ContentRepo, initialQuery = '') {
  let query = initialQuery.trim();
  let loadingVerses = false;
  let seq = 0;
  let debounceTimer: number | null = null;
  let composing = false;
  let sermons: SermonItem[] = [];
  let sermonTotal = 0;
  let sermonState: 'idle' | 'loading' | 'error' | 'done' = 'idle';
  let sermonTimer: number | null = null;
  let sermonAbort: AbortController | null = null;

  container.innerHTML = `
    <div class="cd-search-field">
      ${icon('search', 18)}
      <input type="search" id="cd-search-input" placeholder="搜书卷、查经课题或经文字句…" value="${esc(query)}" autocomplete="off" />
      <button type="button" class="cd-search-clear" id="cd-search-clear" aria-label="清除" ${query ? '' : 'hidden'}>${icon('xmark', 12)}</button>
    </div>
    <div id="cd-search-results"></div>
  `;

  const input = container.querySelector<HTMLInputElement>('#cd-search-input')!;
  const clearBtn = container.querySelector<HTMLButtonElement>('#cd-search-clear')!;
  const resEl = container.querySelector<HTMLElement>('#cd-search-results')!;

  function renderResults() {
    const q = query.trim();
    clearBtn.hidden = !q;
    if (!q) {
      const starters = ['GEN.1', 'PSA.23', 'LUK.15', 'JHN.5', 'ROM.8', 'PHP.4'];
      const rows = starters
        .map((key) => {
          const [bid, chStr] = key.split('.');
          const bk = idx.books.find((b) => b.id === bid);
          if (!bk) return '';
          const title = idx.t[key] || `${bk.name} 第 ${chStr} 章`;
          return `<a class="cd-row" href="#/${esc(bid)}/${chStr}?tab=study">
            <div class="cd-row__lead">${icon('book-open', 19)}</div>
            <div class="cd-row__main">
              <div class="cd-row__title"><span>${esc(bk.name)} 第 ${chStr} 章</span></div>
              <div class="cd-row__caption">${esc(title)}</div>
            </div>
            <span class="cd-chevron">${icon('chevron-right', 15)}</span>
          </a>`;
        })
        .filter(Boolean)
        .join('');
      resEl.innerHTML = `
        <h2 class="cd-section-title">常用查经章节</h2>
        <div class="cd-group-card">${rows}</div>
      `;
      return;
    }

    const qLower = q.toLowerCase();
    const bookHits = idx.books.filter(
      (b) => b.name.includes(q) || (b.short && b.short.includes(q)) || b.id.toLowerCase() === qLower,
    );

    const lessonHits: Array<{ bookId: string; bookName: string; ch: number; title: string }> = [];
    for (const [k, title] of Object.entries(idx.t || {})) {
      if (lessonHits.length >= 20) break;
      const [bid, chStr] = k.split('.');
      const bk = idx.books.find((b) => b.id === bid);
      if (!bk) continue;
      const fullLabel = `${bk.name} ${chStr} ${title}`;
      if (title.toLowerCase().includes(qLower) || fullLabel.toLowerCase().includes(qLower)) {
        lessonHits.push({ bookId: bid, bookName: bk.name, ch: Number(chStr), title });
      }
    }

    const verseHits: Array<{ bookId: string; bookName: string; ch: number; v: number; text: string }> = [];
    if (cuvCache && q.length >= 2) {
      outer: for (const bk of idx.books) {
        const chs = cuvCache[bk.id];
        if (!chs) continue;
        for (let ci = 0; ci < chs.length; ci++) {
          const vs = chs[ci];
          for (let vi = 0; vi < vs.length; vi++) {
            if (vs[vi].includes(q)) {
              verseHits.push({ bookId: bk.id, bookName: bk.name, ch: ci + 1, v: vi + 1, text: vs[vi] });
              if (verseHits.length >= 30) break outer;
            }
          }
        }
      }
    }

    let html = '';
    if (bookHits.length) {
      html += `<h2 class="cd-section-title">书卷（${bookHits.length}）</h2><div class="cd-group-card">${bookHits
        .slice(0, 8)
        .map(
          (b) => `<a class="cd-row" href="#/book/${esc(b.id)}">
            <div class="cd-row__lead">${icon('books', 19)}</div>
            <div class="cd-row__main">
              <div class="cd-row__title"><span>${esc(b.name)}</span></div>
              <div class="cd-row__caption">共 ${b.chapters} 章 · ${b.les.length} 课归纳查经</div>
            </div>
            <span class="cd-chevron">${icon('chevron-right', 15)}</span>
          </a>`,
        )
        .join('')}</div>`;
    }

    if (q.length >= 2 && sermonState !== 'idle') html += sermonHtml();

    if (lessonHits.length) {
      html += `<h2 class="cd-section-title">查经课题（${lessonHits.length}）</h2><div class="cd-group-card">${lessonHits
        .map(
          (h) => `<a class="cd-row" href="#/${esc(h.bookId)}/${h.ch}?tab=study">
            <div class="cd-row__lead">${icon('book-open', 19)}</div>
            <div class="cd-row__main">
              <div class="cd-row__title"><span>${esc(h.title)}</span></div>
              <div class="cd-row__caption">${esc(h.bookName)} 第 ${h.ch} 章</div>
            </div>
            <span class="cd-chevron">${icon('chevron-right', 15)}</span>
          </a>`,
        )
        .join('')}</div>`;
    }

    if (verseHits.length) {
      html += `<h2 class="cd-section-title">经文（前 ${verseHits.length} 处）</h2><div class="cd-group-card">${verseHits
        .map(
          (v) => `<a class="cd-row" href="#/${esc(v.bookId)}/${v.ch}?v=${v.v}">
            <div class="cd-row__main">
              <div class="cd-row__title"><span>${esc(v.bookName)} ${v.ch}:${v.v}</span></div>
              <div class="cd-row__caption cd-row__caption--wrap">${esc(v.text)}</div>
            </div>
            <span class="cd-chevron">${icon('chevron-right', 15)}</span>
          </a>`,
        )
        .join('')}</div>`;
    } else if (loadingVerses && q.length >= 2) {
      html += `<p class="cd-empty-hint">正在检索全本经文…</p>`;
    }

    if (!html) {
      html = `<p class="cd-empty-hint">未找到与「${esc(q)}」匹配的书卷、课题或经文</p>`;
    }
    resEl.innerHTML = html;
  }

  function hl(it: SermonItem): string {
    const r = it.hl && it.hl[0];
    if (!r) return esc(it.t);
    return `${esc(it.t.slice(0, r[0]))}<mark>${esc(it.t.slice(r[0], r[1]))}</mark>${esc(it.t.slice(r[1]))}`;
  }

  function sermonHtml(): string {
    let h = '';
    if (sermons.length) {
      h += `<h2 class="cd-section-title">讲道（${sermonTotal}）</h2><div class="cd-group-card">${sermons
        .map(
          (it) => `<a class="cd-row" href="${esc(it.url)}" target="_blank" rel="noopener">
            <div class="cd-row__lead">${icon(it.audio ? 'headphones' : 'book-open', 19)}</div>
            <div class="cd-row__main">
              <div class="cd-row__title"><span>${hl(it)}</span></div>
              <div class="cd-row__caption">${esc([it.s, it.b, it.d].filter(Boolean).join(' · '))}</div>
            </div>
            <span class="cd-chevron">${icon('chevron-right', 15)}</span>
          </a>`,
        )
        .join('')}</div>`;
      if (sermons.length < sermonTotal) {
        h += `<button type="button" class="cd-search-more" id="cd-sermon-more">${sermonState === 'loading' ? '加载中…' : '更多讲道'}</button>`;
      }
    } else if (sermonState === 'loading') {
      h += `<p class="cd-empty-hint">正在搜索讲道…</p>`;
    } else if (sermonState === 'error') {
      h += `<p class="cd-empty-hint">讲道搜索暂时不可用</p>`;
    }
    return h;
  }

  function loadSermons(q: string, append: boolean) {
    sermonAbort?.abort();
    const ac = new AbortController();
    sermonAbort = ac;
    sermonState = 'loading';
    if (!append) { sermons = []; sermonTotal = 0; }
    renderResults();
    fetchSermons(q, append ? sermons.length : 0, ac.signal)
      .then((r) => {
        if (ac.signal.aborted) return;
        sermons = append ? sermons.concat(r.items) : r.items;
        sermonTotal = r.total;
        sermonState = 'done';
        renderResults();
      })
      .catch(() => {
        if (ac.signal.aborted) return;
        sermonState = 'error';
        renderResults();
      });
  }

  function scheduleSermons(q: string) {
    if (sermonTimer !== null) window.clearTimeout(sermonTimer);
    sermonTimer = null;
    sermonAbort?.abort();
    q = q.trim();
    if (q.length < 2) {
      sermons = [];
      sermonState = 'idle';
      return;
    }
    sermonTimer = window.setTimeout(() => {
      sermonTimer = null;
      loadSermons(q, false);
    }, 350);
  }

  resEl.addEventListener('click', (e) => {
    if ((e.target as HTMLElement).closest('#cd-sermon-more') && sermonState === 'done') loadSermons(query.trim(), true);
  });

  function triggerSearch(val: string) {
    query = val;
    scheduleSermons(val);
    const mySeq = ++seq;
    if (query.trim().length >= 2 && !cuvCache) {
      loadingVerses = true;
      renderResults();
      void ensureCuvWhole(repo).then(() => {
        if (mySeq !== seq) return;
        loadingVerses = false;
        renderResults();
      });
    } else {
      renderResults();
    }
  }

  function scheduleSearch(val: string, immediate = false) {
    if (debounceTimer !== null) {
      window.clearTimeout(debounceTimer);
      debounceTimer = null;
    }
    clearBtn.hidden = !val.trim();
    if (immediate || !val.trim()) {
      triggerSearch(val);
      return;
    }
    debounceTimer = window.setTimeout(() => {
      debounceTimer = null;
      triggerSearch(input.value);
    }, 120);
  }

  input.addEventListener('compositionstart', () => {
    composing = true;
  });
  input.addEventListener('compositionend', () => {
    composing = false;
    scheduleSearch(input.value, true);
  });
  input.addEventListener('input', () => {
    if (composing) return;
    scheduleSearch(input.value);
  });
  input.addEventListener('keydown', (e) => {
    if (e.key === 'Enter') scheduleSearch(input.value, true);
  });
  clearBtn.addEventListener('click', () => {
    input.value = '';
    scheduleSearch('', true);
    input.focus();
  });

  if (query.length >= 2 && !cuvCache) triggerSearch(query);
  else renderResults();
  setTimeout(() => input.focus(), 40);
}
