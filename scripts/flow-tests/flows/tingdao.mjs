// 阅读页「听到」讲道播放条 + 迷你播放条。来源：353f9654（2026-12-16 迷你条点不动 / 播完续播只放两秒 / 出错后无法重试 / 底部被盖住）。
const CH = '/app/#/JHN/3';
const OTHER = '/app/#/JHN/4';

// 播放器用的是不在页面里的 new Audio()：开页前先把它登记下来，才能读到状态
const TRACK = () => {
  const O = window.Audio; window.__auds = [];
  window.Audio = function (...a) { const x = new O(...a); window.__auds.push(x); return x; };
  window.Audio.prototype = O.prototype;
};
async function audioOf(page) {
  return page.evaluate(() => { const a = (window.__auds || []).find((x) => x.src); return a ? { src: a.src, paused: a.paused, t: Math.round(a.currentTime * 10) / 10, ended: a.ended, err: !!a.error } : null; });
}
// 先在 JHN 3 点播放，再换到 JHN 4：迷你条就会浮出来
async function playThenLeave({ page, h, step, go }) {
  await page.addInitScript(TRACK);
  await go(CH);
  step('点「播放听到讲道」');
  await h.tap(page, '播放听到讲道');
  await h.waitFor(async () => (await audioOf(page))?.paused === false, '点播放后讲道没开始播');
  step('换到下一章（约翰福音 4）');
  await page.evaluate((u) => { location.hash = u.split('#')[1]; }, OTHER);
  await h.waitFor(() => h.hasButton(page, '关闭播放'), '换章后迷你播放条没出现');
}

export default [
  {
    id: 'td-mini-pause-holds',
    name: '听到迷你播放条：播放中按住「暂停」几秒再放开，真能暂停（不被重绘换掉）',
    async run(c) {
      const { page, h, step } = c;
      await playThenLeave(c);
      step('在迷你条「暂停」上按下，等 1.5 秒（播放中会不停刷新进度），再放开');
      await page.waitForTimeout(800); // 等迷你条滑入停稳，免得按在半路上
      const box = await page.getByRole('button', { name: '暂停', exact: true }).filter({ visible: true }).first().boundingBox();
      await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
      await page.mouse.down();
      await page.waitForTimeout(1500);
      await page.mouse.up();
      await h.waitFor(async () => (await audioOf(page))?.paused === true, '迷你条点「暂停」没反应（按下和抬起之间按钮被重绘换掉了，353f9654）');
      step('再点迷你条的「关闭播放」');
      await h.tap(page, '关闭播放');
      await h.waitFor(async () => !(await h.hasButton(page, '关闭播放')), '点「关闭播放」后迷你条还在（353f9654）');
    },
  },
  {
    id: 'td-mini-bottom-room',
    name: '听到迷你播放条出现时，页面底部多留空，最后几行不被盖住',
    async run(c) {
      const { page, step } = c;
      await playThenLeave(c);
      step('滚到页面最底');
      await page.evaluate(() => { window.scrollTo(0, document.documentElement.scrollHeight); document.querySelector('.cd-shell')?.scrollTo?.(0, 1e6); });
      await page.waitForTimeout(400);
      const r = await page.evaluate(() => {
        const shell = document.querySelector('.cd-shell');
        const mini = document.querySelector('.cd-td-mini');
        const kids = [...shell.querySelectorAll('*')].filter((e) => e.getBoundingClientRect().height > 0);
        const lastBottom = Math.max(...kids.map((e) => e.getBoundingClientRect().bottom));
        return { pad: parseFloat(getComputedStyle(shell).paddingBottom), miniTop: mini.getBoundingClientRect().top, lastBottom, tag: document.body.dataset.tdMini };
      });
      if (r.tag !== '1') throw new Error(`迷你条出现时页面没标记留空（data-td-mini=${r.tag}，353f9654）`);
      if (r.pad < 100) throw new Error(`迷你条出现时页面底部只留 ${r.pad}px，最后几行会被盖住（353f9654）`);
    },
  },
  {
    id: 'td-resume-from-end',
    name: '听到：上次停在结尾附近，再点播放从头播，不是只放两秒就结束',
    async run({ page, ctx, h, step, go }) {
      await page.addInitScript(TRACK);
      step('预先写入旧版残留的「结尾续播点」');
      await go(CH);
      const keys = await page.evaluate(async () => {
        const d = await (await fetch('/data/tingdao/JHN.json')).json();
        return d.chapters['3'].ls.map((x) => x.k);
      });
      await page.evaluate((keys) => {
        const k = 'cd-td-prog-v1';
        const o = {}; for (const id of keys) o[id] = { t: 29, u: Date.now() };
        localStorage.setItem(k, JSON.stringify(o));
      }, keys);
      await page.reload({ waitUntil: 'load' });
      step('点「播放听到讲道」');
      await h.tap(page, '播放听到讲道');
      const a = await h.waitFor(async () => { const x = await audioOf(page); return x && !x.paused && x; }, '点播放后没开始播');
      await page.waitForTimeout(1200);
      const b = await audioOf(page);
      if (b.t > 10) throw new Error(`从结尾 ${b.t}s 处续播，一点就快放完（应该从头，353f9654）`);
    },
  },
  {
    id: 'td-error-retry',
    name: '听到：第一次加载讲道失败后，再点播放能重新加载',
    async run({ page, ctx, h, step, go }) {
      await page.addInitScript(TRACK);
      let hits = 0;
      // 后挂的优先：讲道音频第一次请求直接失败，之后放行给默认假音频
      await ctx.route(/td-audio\.askbible\.me/, (route) => {
        hits += 1;
        if (hits === 1) return route.abort('failed');
        return route.fallback();
      });
      await go(CH);
      step('点「播放听到讲道」（第一次会失败）');
      await h.tap(page, '播放听到讲道');
      await page.waitForTimeout(1200);
      step('再点一次播放');
      await h.tap(page, '播放听到讲道');
      await h.waitFor(async () => (await audioOf(page))?.paused === false, '加载失败后再点播放没重新加载，一直卡住（353f9654）', 8000);
    },
  },
];
