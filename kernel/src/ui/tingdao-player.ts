/**
 * 查到 × 听到（03听到）全局单例内联音频播放器与章节伴听组件
 */
import {
  buildTingdaoBookUrl,
  buildTingdaoLessonUrl,
  type ChapterTingdaoResult,
  type TingdaoLesson,
  type TingdaoQuestionClip,
} from '../data/tingdao-audio';
import { icon } from './icons';

const RATES = [1, 1.25, 1.5, 2, 0.75] as const;
const RATE_KEY = 'cd-td-rate';
const PROG_KEY = 'cd-td-prog-v1';

interface SavedProg {
  t: number;
  u: number;
}

interface ActiveTrack {
  lesson: TingdaoLesson;
  bookId: string;
  bookName: string;
  chapter: number;
}

function esc(s: string): string {
  return String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]!));
}

function fmtClock(sec: number): string {
  if (!Number.isFinite(sec) || sec < 0) return '0:00';
  const s = Math.floor(sec);
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const r = s % 60;
  const pad = (n: number) => String(n).padStart(2, '0');
  return h > 0 ? `${h}:${pad(m)}:${pad(r)}` : `${m}:${pad(r)}`;
}

function readRate(): number {
  try {
    const r = Number(localStorage.getItem(RATE_KEY));
    if (RATES.includes(r as (typeof RATES)[number])) return r;
  } catch { /* ignore */ }
  return 1;
}

function writeRate(r: number): void {
  try { localStorage.setItem(RATE_KEY, String(r)); } catch { /* ignore */ }
}

function readProgMap(): Record<string, SavedProg> {
  try {
    const parsed = JSON.parse(localStorage.getItem(PROG_KEY) || '{}') as Record<string, SavedProg>;
    return parsed && typeof parsed === 'object' ? parsed : {};
  } catch {
    return {};
  }
}

function getSavedTime(lessonKey: string): number {
  const entry = readProgMap()[lessonKey];
  return entry && entry.t > 3 ? entry.t : 0;
}

function saveLessonTime(lessonKey: string, timeSec: number): void {
  if (!lessonKey || !Number.isFinite(timeSec) || timeSec < 2) return;
  try {
    const map = readProgMap();
    map[lessonKey] = { t: Math.floor(timeSec), u: Date.now() };
    const entries = Object.entries(map).sort((a, b) => (b[1]?.u || 0) - (a[1]?.u || 0)).slice(0, 30);
    localStorage.setItem(PROG_KEY, JSON.stringify(Object.fromEntries(entries)));
  } catch { /* ignore */ }
}

function clearLessonTime(lessonKey: string): void {
  if (!lessonKey) return;
  try {
    const map = readProgMap();
    if (!(lessonKey in map)) return;
    delete map[lessonKey];
    localStorage.setItem(PROG_KEY, JSON.stringify(map));
  } catch { /* ignore */ }
}

const audio = new Audio();
audio.preload = 'metadata';

let current: ActiveTrack | null = null;
let playing = false;
let loading = false;
let loadError = '';
let rate = readRate();
let pendingSeekSec: number | null = null;
let pendingSeekIsResume = false;
let lastSaveAt = 0;
let activeReaderKey = '';

const subscribers = new Set<() => void>();
const playStartCallbacks = new Set<() => void>();

function notify(): void {
  subscribers.forEach((fn) => {
    try { fn(); } catch { /* ignore */ }
  });
}

function updateMediaSession(): void {
  if (!('mediaSession' in navigator) || !current) return;
  try {
    navigator.mediaSession.metadata = new MediaMetadata({
      title: current.lesson.t,
      artist: current.lesson.s ? `${current.lesson.s} · 听到` : '听到',
      album: `${current.bookName} 第 ${current.chapter} 章`,
    });
    navigator.mediaSession.playbackState = playing ? 'playing' : 'paused';
    navigator.mediaSession.setActionHandler('play', () => {
      if (current) void toggleLessonPlay(current.lesson, current.bookId, current.bookName, current.chapter);
    });
    navigator.mediaSession.setActionHandler('pause', () => pauseTingdaoIfPlaying());
    navigator.mediaSession.setActionHandler('seekbackward', () => skipBy(-15));
    navigator.mediaSession.setActionHandler('seekforward', () => skipBy(30));
  } catch { /* ignore */ }
}

audio.addEventListener('playing', () => {
  playing = true;
  loading = false;
  loadError = '';
  updateMediaSession();
  notify();
});

audio.addEventListener('pause', () => {
  playing = false;
  loading = false;
  // 播完时浏览器先发 pause 再发 ended，这里不能把结尾位置记成续播点
  if (current && !audio.ended) saveLessonTime(current.lesson.k, audio.currentTime);
  updateMediaSession();
  notify();
});

audio.addEventListener('waiting', () => {
  if (playing || loading) {
    loading = true;
    notify();
  }
});

audio.addEventListener('loadedmetadata', () => {
  if (pendingSeekSec != null && Number.isFinite(audio.duration) && audio.duration > 0) {
    // 记下的位置已在结尾附近（旧版播完没清进度）时从头播，避免一点播放就只放两秒便结束
    const target =
      pendingSeekIsResume && pendingSeekSec >= audio.duration - 5
        ? 0
        : Math.min(Math.max(0, pendingSeekSec), Math.max(0, audio.duration - 2));
    try { audio.currentTime = target; } catch { /* ignore */ }
    pendingSeekSec = null;
  }
  audio.playbackRate = rate;
  notify();
});

audio.addEventListener('timeupdate', () => {
  if (current && Date.now() - lastSaveAt > 4000) {
    lastSaveAt = Date.now();
    saveLessonTime(current.lesson.k, audio.currentTime);
  }
  notify();
});

audio.addEventListener('ended', () => {
  playing = false;
  loading = false;
  if (current) clearLessonTime(current.lesson.k);
  notify();
});

audio.addEventListener('error', () => {
  playing = false;
  loading = false;
  loadError = '音频加载失败，可稍后重试或去「听到」打开';
  notify();
});

let activeClipKey: string | null = null;

export function onTingdaoPlayStart(fn: () => void): () => void {
  playStartCallbacks.add(fn);
  return () => playStartCallbacks.delete(fn);
}

export function subscribeTingdaoState(fn: () => void): () => void {
  subscribers.add(fn);
  return () => subscribers.delete(fn);
}

export function getTingdaoPlayState(): { key: string; clipKey: string | null; playing: boolean } {
  return {
    key: current?.lesson.k || '',
    clipKey: activeClipKey,
    playing,
  };
}

export function pauseTingdaoIfPlaying(): void {
  if (!audio.paused) audio.pause();
}

export function stopAndDismissTingdao(): void {
  audio.pause();
  audio.removeAttribute('src');
  audio.load();
  current = null;
  activeClipKey = null;
  playing = false;
  loading = false;
  loadError = '';
  notify();
}

function skipBy(delta: number): void {
  if (!current || !Number.isFinite(audio.duration) || audio.duration <= 0) return;
  audio.currentTime = Math.max(0, Math.min(audio.duration, audio.currentTime + delta));
  saveLessonTime(current.lesson.k, audio.currentTime);
  notify();
}

function seekRatio(ratio: number): void {
  if (!current || !Number.isFinite(audio.duration) || audio.duration <= 0) return;
  const clamped = Math.min(1, Math.max(0, ratio));
  audio.currentTime = clamped * audio.duration;
  saveLessonTime(current.lesson.k, audio.currentTime);
  notify();
}

function cycleRate(): void {
  rate = RATES[(RATES.indexOf(rate as (typeof RATES)[number]) + 1) % RATES.length];
  writeRate(rate);
  audio.playbackRate = rate;
  notify();
}

function toggleLessonPlay(lesson: TingdaoLesson, bookId: string, bookName: string, chapter: number): void {
  if (!lesson.u) return;
  playStartCallbacks.forEach((cb) => {
    try { cb(); } catch { /* ignore */ }
  });

  // 上次加载出错时不算同一首，走重新加载，否则再点播放永远卡在出错状态
  const isSame = current?.lesson.k === lesson.k && audio.src === lesson.u && !audio.error;
  if (isSame) {
    if (!audio.paused) {
      audio.pause();
    } else {
      loading = true;
      loadError = '';
      audio.playbackRate = rate;
      const p = audio.play();
      if (p) {
        p.catch(() => {
          playing = false;
          loading = false;
          loadError = '无法直接播放，请点右侧「听到」打开';
          notify();
        });
      }
      notify();
    }
    return;
  }

  if (current) saveLessonTime(current.lesson.k, audio.currentTime);
  activeClipKey = null;
  current = { lesson, bookId: bookId.toUpperCase(), bookName, chapter };
  loadError = '';
  loading = true;
  const saved = getSavedTime(lesson.k);
  pendingSeekSec = saved > 3 ? saved : lesson.st && lesson.st > 0 ? lesson.st : null;
  pendingSeekIsResume = saved > 3;
  audio.src = lesson.u;
  audio.playbackRate = rate;
  const p = audio.play();
  if (p) {
    p.catch(() => {
      playing = false;
      loading = false;
      loadError = '无法直接播放，请点右侧「听到」打开';
      notify();
    });
  }
  updateMediaSession();
  notify();
}

export function playTingdaoClip(
  clip: TingdaoQuestionClip,
  bookId: string,
  bookName: string,
  chapter: number,
  clipKey?: string,
): void {
  if (!clip.u) return;
  playStartCallbacks.forEach((cb) => {
    try { cb(); } catch { /* ignore */ }
  });

  const resolvedClipKey = clipKey || `${bookId.toUpperCase()}.${chapter}:${clip.k}:${clip.sec ?? 'start'}`;
  const isSameUrl = current?.lesson.k === clip.k && audio.src === clip.u && !audio.error;
  if (isSameUrl) {
    if (activeClipKey === resolvedClipKey) {
      if (!audio.paused) {
        audio.pause();
      } else {
        loading = true;
        loadError = '';
        audio.playbackRate = rate;
        const p = audio.play();
        if (p) {
          p.catch(() => {
            playing = false;
            loading = false;
            loadError = '无法直接播放，请点右侧「听到」打开';
            notify();
          });
        }
        notify();
      }
      return;
    }

    activeClipKey = resolvedClipKey;
    loadError = '';
    if (typeof clip.sec === 'number' && clip.sec >= 0) {
      if (Number.isFinite(audio.duration) && audio.duration > 0) {
        const target = Math.min(Math.max(0, clip.sec), Math.max(0, audio.duration - 2));
        try { audio.currentTime = target; } catch { /* ignore */ }
        pendingSeekSec = null;
      } else {
        pendingSeekSec = clip.sec;
        pendingSeekIsResume = false;
      }
    }
    audio.playbackRate = rate;
    if (audio.paused) {
      loading = true;
      const p = audio.play();
      if (p) {
        p.catch(() => {
          playing = false;
          loading = false;
          loadError = '无法直接播放，请点右侧「听到」打开';
          notify();
        });
      }
    }
    notify();
    return;
  }

  if (current) saveLessonTime(current.lesson.k, audio.currentTime);
  activeClipKey = resolvedClipKey;
  const lesson: TingdaoLesson = {
    k: clip.k,
    t: clip.t,
    s: clip.s,
    u: clip.u,
    ...(clip.en ? { en: clip.en } : {}),
  };
  current = { lesson, bookId: bookId.toUpperCase(), bookName, chapter };
  loadError = '';
  loading = true;
  pendingSeekSec = typeof clip.sec === 'number' && clip.sec >= 0 ? clip.sec : null;
  pendingSeekIsResume = false;
  audio.src = clip.u;
  audio.playbackRate = rate;
  const p = audio.play();
  if (p) {
    p.catch(() => {
      playing = false;
      loading = false;
      loadError = '无法直接播放，请点右侧「听到」打开';
      notify();
    });
  }
  updateMediaSession();
  notify();
}

export interface ChapterBarMountOpts {
  bookId: string;
  bookName: string;
  chapter: number;
  data: ChapterTingdaoResult;
}

export function mountChapterTingdaoBar(slot: HTMLElement, opts: ChapterBarMountOpts): () => void {
  const { bookId, bookName, chapter, data } = opts;
  const lessons = data.lessons;
  let drawerOpen = false;
  let listExpanded = false;
  let dragging = false;

  const isThisChapterTrack = () =>
    Boolean(current && current.bookId === bookId.toUpperCase() && current.chapter === chapter);

  const renderScrubber = () => {
    const dur = Number.isFinite(audio.duration) && audio.duration > 0 ? audio.duration : current?.lesson.d || 0;
    const cur = Number.isFinite(audio.currentTime) ? audio.currentTime : 0;
    const pct = dur > 0 ? Math.min(100, Math.max(0, (cur / dur) * 100)) : 0;
    return `
      <div class="cd-td-bar">
        <div class="cd-td-scrub">
          <span class="cd-td-time" data-td-cur>${fmtClock(cur)}</span>
          <div class="cd-td-track" role="slider" tabindex="0" aria-label="音频进度" aria-valuemin="0" aria-valuemax="100" aria-valuenow="${Math.round(pct)}" data-td-track>
            <div class="cd-td-fill" style="width:${pct}%"></div>
            <div class="cd-td-thumb" style="left:${pct}%"></div>
          </div>
          <span class="cd-td-time" data-td-dur>${dur > 0 ? fmtClock(dur) : '--:--'}</span>
        </div>
        <div class="cd-td-ctrls">
          <button type="button" class="cd-td-rate" data-td-rate aria-label="播放倍速">${rate}x</button>
          <button type="button" class="cd-td-ctrl" data-td-back aria-label="后退 15 秒">${icon('skip-back-15', 22)}</button>
          <button type="button" class="cd-td-ctrl is-main" data-td-toggle-cur aria-label="${playing ? '暂停' : '播放'}">${icon(playing ? 'pause' : 'play', 17)}</button>
          <button type="button" class="cd-td-ctrl" data-td-fwd aria-label="前进 30 秒">${icon('skip-fwd-30', 22)}</button>
          <a class="cd-td-ext" href="${esc(buildTingdaoLessonUrl(current!.lesson, bookId, chapter, cur))}" target="_blank" rel="noopener">
            <span>听到</span>${icon('arrow-up-right', 13)}
          </a>
        </div>
        ${loadError ? `<p class="cd-td-err">${esc(loadError)}</p>` : ''}
      </div>
    `;
  };

  const updateProgressOnly = () => {
    if (dragging) return;
    const curEl = slot.querySelector<HTMLElement>('[data-td-cur]');
    const durEl = slot.querySelector<HTMLElement>('[data-td-dur]');
    const fill = slot.querySelector<HTMLElement>('.cd-td-fill');
    const thumb = slot.querySelector<HTMLElement>('.cd-td-thumb');
    const track = slot.querySelector<HTMLElement>('[data-td-track]');
    if (!curEl || !fill || !thumb || !track) return false;
    const dur = Number.isFinite(audio.duration) && audio.duration > 0 ? audio.duration : current?.lesson.d || 0;
    const cur = Number.isFinite(audio.currentTime) ? audio.currentTime : 0;
    const pct = dur > 0 ? Math.min(100, Math.max(0, (cur / dur) * 100)) : 0;
    curEl.textContent = fmtClock(cur);
    if (durEl && dur > 0) durEl.textContent = fmtClock(dur);
    fill.style.width = `${pct}%`;
    thumb.style.left = `${pct}%`;
    track.setAttribute('aria-valuenow', String(Math.round(pct)));
    return true;
  };

  let lastSig = '';
  const draw = () => {
    if (!slot.isConnected) return;
    if (data.mode === 'none' || !lessons.length) {
      const searchUrl = buildTingdaoBookUrl(data.bookKey, bookName, bookId, chapter);
      const sig = `none:${searchUrl}`;
      if (sig === lastSig) return;
      lastSig = sig;
      slot.innerHTML = `
        <a class="cd-td-card is-empty" href="${esc(searchUrl)}" target="_blank" rel="noopener">
          <span class="cd-td-empty-ico">${icon('headphones', 16)}</span>
          <span class="cd-td-empty-txt">去「听到」查找 ${esc(bookName)} 讲道</span>
          ${icon('arrow-up-right', 14)}
        </a>
      `;
      return;
    }

    const activeInList = isThisChapterTrack() ? current!.lesson : lessons[0];
    const isThisPlaying = isThisChapterTrack() && playing;
    const isThisLoading = isThisChapterTrack() && loading;
    const sig = `${data.mode}|${activeInList.k}|${isThisChapterTrack()}|${isThisPlaying}|${isThisLoading}|${drawerOpen}|${listExpanded}|${rate}|${loadError}`;

    if (sig === lastSig && isThisChapterTrack() && updateProgressOnly()) {
      return;
    }
    lastSig = sig;

    const headLabel =
      data.mode === 'chapter'
        ? `听到 · 本章讲道 · ${data.total} 篇`
        : `听到 · ${bookName}本卷讲道 · ${lessons.length} 篇`;
    const visibleLessons = listExpanded ? lessons : lessons.slice(0, 4);
    const bookUrl = buildTingdaoBookUrl(activeInList.en ? data.enBookKey || data.bookKey : data.bookKey, bookName, bookId, chapter);

    slot.innerHTML = `
      <div class="cd-td-card${isThisChapterTrack() ? ' is-active' : ''}">
        <div class="cd-td-compact">
          <button type="button" class="cd-td-playbtn${isThisPlaying ? ' is-playing' : ''}" data-td-primary aria-label="${isThisPlaying ? '暂停听到讲道' : '播放听到讲道'}">
            ${icon(isThisPlaying ? 'pause' : 'play', 15)}
          </button>
          <button type="button" class="cd-td-info" data-td-expand aria-expanded="${drawerOpen}">
            <span class="cd-td-kicker">${icon('headphones', 12)}<span>${esc(headLabel)}${isThisLoading ? ' · 加载中…' : ''}</span></span>
            <span class="cd-td-title">${esc(activeInList.t)}${activeInList.s ? ` · ${esc(activeInList.s)}` : ''}</span>
          </button>
          <button type="button" class="cd-td-chev" data-td-expand aria-label="${drawerOpen ? '收起讲道列表' : '展开讲道列表'}">
            ${icon(drawerOpen ? 'chevron-up' : 'chevron-down', 16)}
          </button>
        </div>
        ${isThisChapterTrack() ? renderScrubber() : ''}
        ${
          drawerOpen
            ? `<div class="cd-td-drawer">
                ${visibleLessons
                  .map((item) => {
                    const itemCur = current?.lesson.k === item.k;
                    const itemPlay = itemCur && playing;
                    const meta = [item.s, item.b, item.d ? fmtClock(item.d) : '', item.ts ? '附文稿' : ''].filter(Boolean);
                    return `
                      <div class="cd-td-row${itemCur ? ' is-cur' : ''}">
                        <button type="button" class="cd-td-row-play" data-td-pick="${esc(item.k)}" aria-label="${itemPlay ? '暂停' : '播放'} ${esc(item.t)}">
                          ${icon(itemPlay ? 'pause' : 'play', 13)}
                        </button>
                        <button type="button" class="cd-td-row-main" data-td-pick="${esc(item.k)}">
                          <span class="cd-td-row-t">${esc(item.t)}</span>
                          ${meta.length ? `<span class="cd-td-row-m">${esc(meta.join(' · '))}</span>` : ''}
                        </button>
                        <a class="cd-td-row-doc" href="${esc(buildTingdaoLessonUrl(item, bookId, chapter, itemCur ? audio.currentTime : 0))}" target="_blank" rel="noopener" aria-label="在听到打开文稿与详情" title="在听到打开">
                          ${icon(item.ts ? 'doc-text' : 'arrow-up-right', 15)}
                        </a>
                      </div>
                    `;
                  })
                  .join('')}
                <div class="cd-td-foot">
                  ${
                    lessons.length > 4
                      ? `<button type="button" class="cd-td-foot-btn" data-td-more>${listExpanded ? '收起' : `展开其余 ${lessons.length - 4} 篇`}</button>`
                      : '<span></span>'
                  }
                  <a class="cd-td-foot-link" href="${esc(bookUrl)}" target="_blank" rel="noopener">
                    <span>在「听到」看本卷全部</span>${icon('arrow-up-right', 13)}
                  </a>
                </div>
              </div>`
            : ''
        }
      </div>
    `;
  };

  const onClick = (ev: Event) => {
    const target = ev.target as HTMLElement | null;
    if (!target) return;
    if (target.closest('[data-td-primary]')) {
      toggleLessonPlay(isThisChapterTrack() ? current!.lesson : lessons[0], bookId, bookName, chapter);
      return;
    }
    if (target.closest('[data-td-expand]')) {
      drawerOpen = !drawerOpen;
      draw();
      return;
    }
    const pick = target.closest<HTMLElement>('[data-td-pick]');
    if (pick?.dataset.tdPick) {
      const hit = lessons.find((x) => x.k === pick.dataset.tdPick);
      if (hit) toggleLessonPlay(hit, bookId, bookName, chapter);
      return;
    }
    if (target.closest('[data-td-more]')) {
      listExpanded = !listExpanded;
      draw();
      return;
    }
    if (target.closest('[data-td-toggle-cur]') && current) {
      toggleLessonPlay(current.lesson, current.bookId, current.bookName, current.chapter);
      return;
    }
    if (target.closest('[data-td-back]')) { skipBy(-15); return; }
    if (target.closest('[data-td-fwd]')) { skipBy(30); return; }
    if (target.closest('[data-td-rate]')) { cycleRate(); return; }
  };

  const calcRatio = (track: HTMLElement, clientX: number) => {
    const rect = track.getBoundingClientRect();
    return rect.width > 0 ? Math.min(1, Math.max(0, (clientX - rect.left) / rect.width)) : 0;
  };

  const onPointerDown = (ev: PointerEvent) => {
    const track = (ev.target as HTMLElement | null)?.closest<HTMLElement>('[data-td-track]');
    if (!track || !Number.isFinite(audio.duration) || audio.duration <= 0) return;
    dragging = true;
    try { track.setPointerCapture(ev.pointerId); } catch { /* ignore */ }
    const r = calcRatio(track, ev.clientX);
    const fill = track.querySelector<HTMLElement>('.cd-td-fill');
    const thumb = track.querySelector<HTMLElement>('.cd-td-thumb');
    if (fill) fill.style.width = `${r * 100}%`;
    if (thumb) thumb.style.left = `${r * 100}%`;
  };

  const onPointerMove = (ev: PointerEvent) => {
    if (!dragging) return;
    const track = slot.querySelector<HTMLElement>('[data-td-track]');
    if (!track) return;
    const r = calcRatio(track, ev.clientX);
    const fill = track.querySelector<HTMLElement>('.cd-td-fill');
    const thumb = track.querySelector<HTMLElement>('.cd-td-thumb');
    const curEl = slot.querySelector<HTMLElement>('[data-td-cur]');
    if (fill) fill.style.width = `${r * 100}%`;
    if (thumb) thumb.style.left = `${r * 100}%`;
    if (curEl && Number.isFinite(audio.duration)) curEl.textContent = fmtClock(r * audio.duration);
  };

  const onPointerUp = (ev: PointerEvent) => {
    if (!dragging) return;
    dragging = false;
    const track = slot.querySelector<HTMLElement>('[data-td-track]');
    if (track) seekRatio(calcRatio(track, ev.clientX));
  };

  slot.addEventListener('click', onClick);
  slot.addEventListener('pointerdown', onPointerDown);
  slot.addEventListener('pointermove', onPointerMove);
  slot.addEventListener('pointerup', onPointerUp);
  slot.addEventListener('pointercancel', () => { dragging = false; });

  subscribers.add(draw);
  draw();

  return () => {
    subscribers.delete(draw);
    slot.removeEventListener('click', onClick);
    slot.removeEventListener('pointerdown', onPointerDown);
    slot.removeEventListener('pointermove', onPointerMove);
    slot.removeEventListener('pointerup', onPointerUp);
  };
}

let miniEl: HTMLElement | null = null;
let miniInited = false;
let miniSig = '';

export function setActiveReaderChapter(bookId?: string, chapter?: number): void {
  activeReaderKey = bookId && chapter ? `${bookId.toUpperCase()}.${chapter}` : '';
  renderMiniBar();
}

function renderMiniBar(): void {
  if (!miniEl) return;
  const curKey = current ? `${current.bookId}.${current.chapter}` : '';
  if (!current || curKey === activeReaderKey) {
    if (miniSig !== '') {
      miniSig = '';
      miniEl.hidden = true;
      miniEl.innerHTML = '';
      delete document.body.dataset.tdMini;
    }
    return;
  }
  // 播放中 timeupdate 每秒触发数次：内容没变就不重绘，否则按下与抬起之间按钮被换掉，暂停/关闭点不动
  const sig = `${curKey}|${current.lesson.k}|${playing}`;
  if (sig === miniSig) return;
  miniSig = sig;
  miniEl.hidden = false;
  document.body.dataset.tdMini = '1';
  miniEl.innerHTML = `
    <div class="cd-td-mini-inner">
      <button type="button" class="cd-td-playbtn${playing ? ' is-playing' : ''}" data-mini-toggle aria-label="${playing ? '暂停' : '播放'}">
        ${icon(playing ? 'pause' : 'play', 14)}
      </button>
      <a class="cd-td-mini-meta" href="#/${esc(current.bookId)}/${current.chapter}">
        <span class="cd-td-mini-k">${esc(current.bookName)} ${current.chapter} · 听到</span>
        <span class="cd-td-mini-t">${esc(current.lesson.t)}</span>
      </a>
      <button type="button" class="cd-td-mini-close" data-mini-close aria-label="关闭播放">${icon('xmark', 15)}</button>
    </div>
  `;
}

export function initTingdaoMiniBar(): void {
  if (miniInited) return;
  miniInited = true;
  miniEl = document.createElement('div');
  miniEl.className = 'cd-td-mini';
  miniEl.hidden = true;
  miniEl.setAttribute('role', 'region');
  miniEl.setAttribute('aria-label', '正在播放的听到讲道');
  document.body.appendChild(miniEl);
  miniEl.addEventListener('click', (ev) => {
    const t = ev.target as HTMLElement | null;
    if (t?.closest('[data-mini-toggle]') && current) {
      toggleLessonPlay(current.lesson, current.bookId, current.bookName, current.chapter);
    } else if (t?.closest('[data-mini-close]')) {
      stopAndDismissTingdao();
    }
  });
  subscribers.add(renderMiniBar);
  renderMiniBar();
}
