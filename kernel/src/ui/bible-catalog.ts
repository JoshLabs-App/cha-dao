/**
 * 圣经目录（全系列共用组件，正本在 01AskBible components/shared/bible-catalog，寻到 D-392）。
 * 这里只接数据和去处：样子、书卷、分类色、文案都在 kernel/src/shared/bible-catalog，不要在本仓库改。
 */
import '../shared/bible-catalog/bible-catalog-colors.css';
import '../shared/bible-catalog/bible-catalog.css';
import '../styles/bible-catalog-theme.css';
import type { ChaDaoBridge } from '../bridge/contract';
import { openBibleCatalog } from '../shared/bible-catalog/bible-catalog';
import { BIBLE_CATALOG_SECTIONS } from '../shared/bible-catalog/bible-catalog-data';
import { bibleCatalogLabels } from '../shared/bible-catalog/bible-catalog-labels';
import { clearOverlay, closeOverlay, setOverlay } from './overlay';

export interface CatalogPosition {
  bookId: string;
  chapter: number;
}

const WIDE = '(min-width: 860px)';
/** 书目页上次选中的书卷：读完一章返回书目时还停在那里 */
let lastSelected: string | undefined;

const goTo = (bookId: string, chapter: number) => {
  lastSelected = bookId;
  location.hash = `#/${bookId}/${chapter}`;
};
const haptic = (bridge: ChaDaoBridge) => () => {
  void bridge.call('shell.haptic', { style: 'selection' }).catch(() => {});
};

/** 书目页：目录直接铺在页面里 */
export function mountCatalogPage(host: HTMLElement, reading: CatalogPosition | null, bridge: ChaDaoBridge, bookId?: string): void {
  if (bookId) lastSelected = bookId;
  openBibleCatalog(host, {
    sections: BIBLE_CATALOG_SECTIONS,
    currentBookId: reading?.bookId ?? '',
    currentChapter: reading?.chapter ?? 0,
    selectedBookId: lastSelected ?? reading?.bookId,
    layout: 'narrow',
    embedded: true,
    labels: bibleCatalogLabels(),
    onSelect: (id) => {
      lastSelected = id;
    },
    onPick: goTo,
    onClosed: () => {},
    onHaptic: haptic(bridge),
  });
}

/** 阅读页顶部书名：弹层目录，手机从底部升起、宽屏是居中小面板 */
export function openCatalogSheet(reading: CatalogPosition, bridge: ChaDaoBridge): void {
  closeOverlay();
  const media = window.matchMedia(WIDE);
  const layout = () => (media.matches ? 'wide' : 'narrow') as 'wide' | 'narrow';
  const onResize = () => handle.update({ layout: layout() });
  const handle = openBibleCatalog(document.body, {
    sections: BIBLE_CATALOG_SECTIONS,
    currentBookId: reading.bookId,
    currentChapter: reading.chapter,
    layout: layout(),
    labels: bibleCatalogLabels(),
    onPick: (bookId, chapter) => {
      closeOverlay();
      goTo(bookId, chapter);
    },
    onClosed: () => {
      media.removeEventListener('change', onResize);
      clearOverlay(handle.close);
    },
    onHaptic: haptic(bridge),
  });
  media.addEventListener('change', onResize);
  setOverlay(handle.close);
}
