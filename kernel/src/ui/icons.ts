/**
 * 查到（01查到）苹果 SF Symbols 风格统一 SVG 图标库（唯一图标真源）
 *
 * 规范：
 * - 统一 24x24 视口，round 端点与圆角拐点，1.85 光学线宽，100% 继承 currentColor
 * - 零外链字体 / 零硬编码色值，浅色与深色模式自动适配，五端离线 0ms 渲染
 * - 与 iOS 原生壳 SF Symbols、01AskBible 及总项目图标规范 100% 同源
 */

export type IconName =
  | 'chevron-left'
  | 'chevron-right'
  | 'chevron-up'
  | 'chevron-down'
  | 'list'
  | 'pencil'
  | 'play'
  | 'pause'
  | 'ellipsis'
  | 'star'
  | 'star-fill'
  | 'plus'
  | 'plus-circle'
  | 'xmark'
  | 'check'
  | 'share'
  | 'search'
  | 'refresh'
  | 'sparkles'
  | 'cross'
  | 'book-open'
  | 'books'
  | 'calendar'
  | 'home'
  | 'sun'
  | 'user'
  | 'user-fill'
  | 'eye'
  | 'text-size'
  | 'note'
  | 'headphones'
  | 'doc-text'
  | 'arrow-up-right'
  | 'skip-back-15'
  | 'skip-fwd-30';

interface IconDef {
  body: string;
  filled?: boolean;
  strokeWidth?: number;
}

const ICONS: Record<IconName, IconDef> = {
  // 导航与方向（SF Symbols: chevron.left / right / up / down）
  'chevron-left': {
    body: '<path d="M15 5.5 8.5 12 15 18.5"/>',
    strokeWidth: 2,
  },
  'chevron-right': {
    body: '<path d="M9 5.5 15.5 12 9 18.5"/>',
    strokeWidth: 2,
  },
  'chevron-up': {
    body: '<path d="M6 14.5 12 8.5l6 6"/>',
    strokeWidth: 2,
  },
  'chevron-down': {
    body: '<path d="M6 9.5 12 15.5l6-6"/>',
    strokeWidth: 2,
  },

  // 顶栏与阅读工具（SF Symbols: list.bullet / pencil / play.fill / pause.fill / ellipsis）
  list: {
    body: '<path d="M8.5 6.5h11M8.5 12h11M8.5 17.5h11"/><circle cx="4.5" cy="6.5" r="1" fill="currentColor" stroke="none"/><circle cx="4.5" cy="12" r="1" fill="currentColor" stroke="none"/><circle cx="4.5" cy="17.5" r="1" fill="currentColor" stroke="none"/>',
  },
  pencil: {
    body: '<path d="M16.86 3.94a2.25 2.25 0 0 1 3.18 3.18L8.4 18.76 4 20l1.24-4.4L16.86 3.94Z"/><path d="m14.5 6.3 3.2 3.2"/>',
  },
  play: {
    body: '<path d="M7.5 5.4c0-1.15 1.25-1.86 2.24-1.28l9.8 5.6c1 .57 1 2 0 2.56l-9.8 5.6c-.99.58-2.24-.13-2.24-1.28V5.4Z"/>',
    filled: true,
  },
  pause: {
    body: '<rect x="6" y="4.5" width="4.2" height="15" rx="1.4"/><rect x="13.8" y="4.5" width="4.2" height="15" rx="1.4"/>',
    filled: true,
  },
  ellipsis: {
    body: '<circle cx="5.5" cy="12" r="1.75"/><circle cx="12" cy="12" r="1.75"/><circle cx="18.5" cy="12" r="1.75"/>',
    filled: true,
  },

  // 收藏与标记（SF Symbols: star / star.fill / square.and.pencil / checkmark）
  star: {
    body: '<path d="m12 3.6 2.55 5.17 5.7.83-4.12 4.02.97 5.68L12 16.62 6.9 19.3l.97-5.68-4.12-4.02 5.7-.83L12 3.6Z"/>',
  },
  'star-fill': {
    body: '<path d="m12 3.2 2.7 5.47 6.03.88-4.36 4.25 1.03 6L12 16.97 6.6 19.8l1.03-6L3.27 9.55l6.03-.88L12 3.2Z"/>',
    filled: true,
  },
  note: {
    body: '<path d="M12 4.5H6.5a2 2 0 0 0-2 2v11a2 2 0 0 0 2 2h11a2 2 0 0 0 2-2V12"/><path d="M18.3 3.7a1.85 1.85 0 0 1 2.6 2.6L12.6 14.6l-3.4.8.8-3.4 8.3-8.3Z"/>',
  },
  check: {
    body: '<path d="M5 12.5 9.8 17.2 19 7.5"/>',
    strokeWidth: 2.1,
  },

  // 常用操作（SF Symbols: plus / plus.circle / xmark / square.and.arrow.up / arrow.clockwise）
  plus: {
    body: '<path d="M12 5v14M5 12h14"/>',
    strokeWidth: 2,
  },
  'plus-circle': {
    body: '<circle cx="12" cy="12" r="9"/><path d="M12 8v8M8 12h8"/>',
  },
  xmark: {
    body: '<path d="M6.5 6.5 17.5 17.5M17.5 6.5 6.5 17.5"/>',
    strokeWidth: 2,
  },
  share: {
    body: '<path d="M12 3.5v11M8 7.5 12 3.5l4 4"/><path d="M5.5 11.5v6.5a2 2 0 0 0 2 2h9a2 2 0 0 0 2-2v-6.5"/>',
  },
  search: {
    body: '<circle cx="11" cy="11" r="6.3"/><path d="m15.6 15.6 4.4 4.4"/>',
  },
  refresh: {
    body: '<path d="M19.5 12a7.5 7.5 0 1 1-2.2-5.3L19.5 9"/><path d="M19.5 4.5V9H15"/>',
  },

  // 语义装饰（SF Symbols: sparkles / cross / eye / textformat.size）
  sparkles: {
    body: '<path d="M12 3.5 13.7 8.8 19 10.5l-5.3 1.7L12 17.5l-1.7-5.3L5 10.5l5.3-1.7L12 3.5Z"/><path d="M18.5 15.5l.7 2.1 2.1.7-2.1.7-.7 2.1-.7-2.1-2.1-.7 2.1-.7.7-2.1Z"/>',
  },
  cross: {
    body: '<path d="M12 4v16M7 9.5h10"/>',
    strokeWidth: 2,
  },
  eye: {
    body: '<path d="M2.5 12s3.5-6.5 9.5-6.5S21.5 12 21.5 12s-3.5 6.5-9.5 6.5S2.5 12 2.5 12Z"/><circle cx="12" cy="12" r="2.7"/>',
  },
  'text-size': {
    body: '<path d="M4 17.5 8.2 6.5l4.2 11M5.5 14h5.4"/><path d="M14.5 17.5l2.7-7 2.7 7M15.4 15.2h3.6"/>',
  },

  // 底部 Tab 与个人页（SF Symbols: house / sun.max / books.vertical / book.pages / calendar / person.circle）
  home: {
    body: '<path d="M4 10.6 12 3.8l8 6.8v8.4a1.5 1.5 0 0 1-1.5 1.5h-4.2v-5.6H9.7v5.6H5.5A1.5 1.5 0 0 1 4 19v-8.4Z"/>',
  },
  sun: {
    body: '<circle cx="12" cy="12" r="4"/><path d="M12 3v2M12 19v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M3 12h2M19 12h2M4.93 19.07l1.41-1.41M17.66 6.34l1.41-1.41"/>',
  },
  books: {
    body: '<rect x="4" y="4.5" width="4" height="15" rx="1"/><rect x="10" y="4.5" width="4" height="15" rx="1"/><path d="m16.2 5.2 3.8 13.7"/>',
  },
  'book-open': {
    body: '<path d="M12 6.5c-1.8-1.3-4.6-1.8-7.5-1.5v13c2.9-.3 5.7.2 7.5 1.5m0-13c1.8-1.3 4.6-1.8 7.5-1.5v13c-2.9-.3-5.7.2-7.5 1.5m0-13v13"/>',
  },
  calendar: {
    body: '<rect x="3.5" y="5" width="17" height="15.5" rx="2.5"/><path d="M3.5 9.5h17M8 3.5v3M16 3.5v3"/>',
  },
  user: {
    body: '<circle cx="12" cy="12" r="9"/><circle cx="12" cy="9.5" r="2.8"/><path d="M6.8 18.4a6.2 6.2 0 0 1 10.4 0"/>',
  },
  'user-fill': {
    body: '<path fill-rule="evenodd" clip-rule="evenodd" d="M12 2.5a9.5 9.5 0 1 0 0 19 9.5 9.5 0 0 0 0-19Zm0 4.2a2.8 2.8 0 1 0 0 5.6 2.8 2.8 0 0 0 0-5.6Zm-5.1 10.8a7.4 7.4 0 0 0 10.2 0 5.8 5.8 0 0 0-10.2 0Z"/>',
    filled: true,
  },
  headphones: {
    body: '<path d="M4.5 14.5V12a7.5 7.5 0 0 1 15 0v2.5"/><rect x="3.5" y="13.5" width="3.5" height="6" rx="1.6"/><rect x="17" y="13.5" width="3.5" height="6" rx="1.6"/>',
  },
  'doc-text': {
    body: '<path d="M14 3.5H7a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-10L14 3.5Z"/><path d="M14 3.5v5h5M9 13h6M9 16.5h4"/>',
  },
  'arrow-up-right': {
    body: '<path d="M7 17 17 7M9.5 7H17v7.5"/>',
  },
  'skip-back-15': {
    body: '<path d="M4.2 12a7.8 7.8 0 1 0 2.6-5.8"/><path d="M4.2 4.2v4h4"/><text x="12" y="15.1" text-anchor="middle" font-size="7.2" font-weight="700" fill="currentColor" stroke="none">15</text>',
    strokeWidth: 1.75,
  },
  'skip-fwd-30': {
    body: '<path d="M19.8 12a7.8 7.8 0 1 1-2.6-5.8"/><path d="M19.8 4.2v4h-4"/><text x="12" y="15.1" text-anchor="middle" font-size="7.2" font-weight="700" fill="currentColor" stroke="none">30</text>',
    strokeWidth: 1.75,
  },
};

export function icon(name: IconName, size = 20, extraClass = ''): string {
  const def = ICONS[name];
  const cls = extraClass ? `cd-ico ${extraClass}` : 'cd-ico';
  if (def.filled) {
    return `<svg class="${cls}" width="${size}" height="${size}" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">${def.body}</svg>`;
  }
  const sw = def.strokeWidth ?? 1.85;
  return `<svg class="${cls}" width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="${sw}" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${def.body}</svg>`;
}
