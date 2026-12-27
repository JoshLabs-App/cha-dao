// 阅读页经文显示。来源：0e09b9ac（2026-12-07 和合本「并于上节」整行显示出来、节号没合并成区间）。
export default [
  {
    id: 'reader-merged-verses',
    name: '读西番雅书 2 章：看不到「并于上节」，第 1-2 节合成一个区间',
    async run({ page, h, step, go }) {
      step('打开西番雅书 2 章');
      await go('/app/#/ZEP/2');
      await h.waitFor(() => page.locator('.cd-verse-line').count(), '经文没有显示出来', 10000);
      const r = await page.evaluate(() => ({
        text: document.querySelector('.cd-shell')?.innerText || '',
        sups: [...document.querySelectorAll('.cd-verse-line sup')].slice(0, 3).map((e) => e.textContent.trim()),
      }));
      if (/[并並併][于於]上[节節]/.test(r.text)) throw new Error('页面上还显示着「并于上节」整行（0e09b9ac）');
      if (!r.sups.includes('1-2')) throw new Error(`第 1、2 节没合成「1-2」（现在节号是 ${r.sups.join('、')}，0e09b9ac）`);
    },
  },
];
