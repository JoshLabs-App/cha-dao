#!/usr/bin/env node
/**
 * 查到（01查到）WebKit 原生壳全路由真渲染门禁（check-shell-webkit.mjs）
 *
 * 在手机竖屏 (390x844)、平板竖屏 (820x1180)、平板横屏 (1180x820) 3 视口下校验：
 *   1. A1 纯轻壳模式（data-pure-web-shell="1"）：
 *      - `pack.bootHealthy` 正常上报，`pack.bootFailed` 为 0；
 *      - `.cd-tabbar` 可见且渲染 5 槽位，零横向溢出 (`scrollWidth <= innerWidth + 1`)；
 *      - 巡检 #/、#/books、#/JHN/5、#/plans、#/me、#/search、#/book/JHN，零 JS pageerror、零本地 >=400；
 *      - `shell.openRoute` 通用深链跳 `/ROM/8` 生效；
 *      - 只读 `/data/index.json` HTTP 200 且合法 JSON；
 *      - 模拟一次懒分包加载 404 验证内核自愈不抛未处理死屏；
 *   2. 已上架老壳兼容模式（data-native="1" 无 data-pure-web-shell）：`.cd-tabbar` 保持隐藏。
 *
 * 用法：node scripts/check-shell-webkit.mjs [--dir cd-site/public]
 */
import http from 'node:http';
import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs';
import { homedir } from 'node:os';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, '..');

const argv = process.argv.slice(2);
const arg = (k, d) => {
  const i = argv.indexOf(k);
  return i >= 0 ? argv[i + 1] : d;
};
const PUBLIC_DIR = path.resolve(ROOT, arg('--dir', 'cd-site/public'));

const VIEWPORTS = [
  { name: 'iphone-portrait', width: 390, height: 844 },
  { name: 'ipad-portrait', width: 820, height: 1180 },
  { name: 'ipad-landscape', width: 1180, height: 820 },
];

const ROUTES = ['#/', '#/books', '#/JHN/5', '#/plans', '#/me', '#/search', '#/book/JHN'];

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.webmanifest': 'application/manifest+json',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.woff2': 'font/woff2',
};

function hasInstalledWebkitForPkg(pkgDir) {
  try {
    const browsers = JSON.parse(readFileSync(path.join(pkgDir, 'browsers.json'), 'utf8'));
    const wk = (browsers.browsers || []).find((b) => b.name === 'webkit');
    if (!wk?.revision) return false;
    const cacheDirs = [
      path.join(homedir(), 'Library/Caches/ms-playwright', `webkit-${wk.revision}`),
      path.join(homedir(), '.cache/ms-playwright', `webkit-${wk.revision}`),
    ];
    return cacheDirs.some((d) => existsSync(d));
  } catch {
    return false;
  }
}

function findPlaywrightCore() {
  const candidates = [
    path.join(ROOT, 'node_modules/playwright-core'),
    path.join(homedir(), '.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules/playwright-core'),
  ];
  const npxRoot = path.join(homedir(), '.npm/_npx');
  if (existsSync(npxRoot)) {
    for (const d of readdirSync(npxRoot)) {
      candidates.push(path.join(npxRoot, d, 'node_modules/playwright-core'));
    }
  }
  const existing = candidates.filter((dir) => existsSync(path.join(dir, 'index.mjs')));
  const matched = existing.find((dir) => hasInstalledWebkitForPkg(dir));
  if (matched) return path.join(matched, 'index.mjs');
  if (existing[0]) return path.join(existing[0], 'index.mjs');
  throw new Error('找不到 playwright-core，请先确认本地 Playwright WebKit 缓存');
}

function startStaticServer(rootDir) {
  return new Promise((resolve, reject) => {
    const srv = http.createServer((req, res) => {
      const urlPath = decodeURIComponent((req.url || '/').split('?')[0]);
      let rel = urlPath.replace(/^\/+/, '');
      if (!rel || rel.endsWith('/')) rel += 'index.html';
      let full = path.join(rootDir, rel);
      if (!full.startsWith(rootDir)) {
        res.writeHead(403).end();
        return;
      }
      if (!existsSync(full) || statSync(full).isDirectory()) {
        if (existsSync(full + '.html')) full += '.html';
        else {
          res.writeHead(404).end('not found');
          return;
        }
      }
      const ext = path.extname(full).toLowerCase();
      res.writeHead(200, {
        'Content-Type': MIME[ext] || 'application/octet-stream',
        'Access-Control-Allow-Origin': '*',
        'Cache-Control': 'no-store',
      });
      res.end(readFileSync(full));
    });
    srv.on('error', reject);
    srv.listen(0, '127.0.0.1', () => {
      const addr = srv.address();
      resolve({ srv, base: `http://127.0.0.1:${addr.port}` });
    });
  });
}

function bridgeInitScript() {
  return (isPure) => {
    window.__cdShellProbe = {
      bootHealthyCalls: 0,
      bootFailedCalls: [],
      methods: [],
    };
    function applyAttrs() {
      const root = document.documentElement;
      if (!root) return false;
      root.setAttribute('data-native', '1');
      if (isPure) root.setAttribute('data-pure-web-shell', '1');
      root.style.setProperty('--cd-safe-top', '44px');
      root.style.setProperty('--cd-safe-bottom', '20px');
      return true;
    }
    if (!applyAttrs()) {
      document.addEventListener('DOMContentLoaded', applyAttrs, { once: true });
    }

    window.__CHADAO_NATIVE__ = {
      platform: 'ios',
      version: '1.0.5',
      pureWebShell: isPure,
      shellProtocolVersion: 1,
      siteBase: location.origin,
    };

    window.webkit = {
      messageHandlers: {
        chadaoBridge: {
          postMessage(msg) {
            const { id, method, payload } = msg || {};
            window.__cdShellProbe.methods.push(method);
            if (method === 'pack.bootHealthy') window.__cdShellProbe.bootHealthyCalls += 1;
            if (method === 'pack.bootFailed') window.__cdShellProbe.bootFailedCalls.push(payload?.reason || 'unknown');
            let res = { ok: true };
            if (method === 'pack.status') {
              res = {
                platform: 'ios',
                bundleId: 'webkit_gate_probe',
                builtinId: 'webkit_gate_probe',
                channel: 'stable',
                verified: true,
                shellProtocolVersion: 1,
              };
            } else if (method === 'auth.getSession') {
              res = { signedIn: false };
            } else if (method === 'content.listPacks') {
              res = { packs: [{ id: 'cuv', name: '和合本（简体）', installed: true }] };
            }
            queueMicrotask(() => {
              window.__chadaoNativeResolve?.(id, true, JSON.stringify(res));
            });
          },
        },
      },
    };
  };
}

async function runViewport(browser, base, vp) {
  const ctx = await browser.newContext({
    viewport: { width: vp.width, height: vp.height },
    deviceScaleFactor: 2,
  });
  const page = await ctx.newPage();
  const pageErrors = [];
  const localHttpErrors = [];

  page.on('pageerror', (err) => pageErrors.push(err.message));
  page.on('response', (resp) => {
    const u = resp.url();
    if (u.endsWith('/sw.js') || u.endsWith('/manifest.webmanifest') || u.includes('simulate-404')) return;
    if (u.startsWith(base) && resp.status() >= 400) {
      localHttpErrors.push(`${resp.status()} ${u}`);
    }
  });

  // 将 /local-content/* 映射回本地静态站 /data/* & /bible/* 模拟原生直读
  await page.route(`${base}/local-content/**`, async (route) => {
    const u = new URL(route.request().url());
    const sub = u.pathname.replace(/^\/local-content/, '');
    const mapped = `${base}${sub.startsWith('/data/') || sub.startsWith('/bible') ? sub : `/data${sub}`}`;
    const res = await fetch(mapped);
    const body = Buffer.from(await res.arrayBuffer());
    await route.fulfill({
      status: res.status,
      headers: {
        'Content-Type': res.headers.get('content-type') || 'application/json',
        'Access-Control-Allow-Origin': '*',
      },
      body,
    });
  });

  // 屏蔽公网请求，保证完全离线可执行（支持 credentials: include 的同源回显）
  await page.route('https://**/*', async (route) => {
    const reqOrigin = route.request().headers()['origin'] || base;
    await route.fulfill({
      status: 200,
      headers: {
        'Content-Type': 'application/json',
        'Access-Control-Allow-Origin': reqOrigin,
        'Access-Control-Allow-Credentials': 'true',
      },
      body: '{}',
    });
  });

  await page.addInitScript(bridgeInitScript(), true);
  await page.goto(`${base}/web/#/`, { waitUntil: 'networkidle' });
  await page.waitForTimeout(350);

  const boot = await page.evaluate(() => ({
    probe: window.__cdShellProbe,
    tabbarDisplay: getComputedStyle(document.querySelector('.cd-tabbar')).display,
    tabCount: document.querySelectorAll('.cd-tabbar a').length,
    stageTextLen: (document.getElementById('cd-stage')?.innerText || '').trim().length,
  }));

  if (boot.probe.bootHealthyCalls < 1) {
    throw new Error(`[${vp.name}] 未上报 pack.bootHealthy (methods=${boot.probe.methods.join(',')}, pageErrors=${pageErrors.join('|')}, httpErrs=${localHttpErrors.join('|')}, text=${boot.stageTextLen})`);
  }
  if (boot.probe.bootFailedCalls.length > 0) {
    throw new Error(`[${vp.name}] 意外触发 pack.bootFailed: ${boot.probe.bootFailedCalls.join(',')}`);
  }
  if (boot.tabbarDisplay === 'none' || boot.tabCount !== 5) {
    throw new Error(`[${vp.name}] A1 纯轻壳底栏异常: display=${boot.tabbarDisplay}, count=${boot.tabCount}`);
  }
  if (boot.stageTextLen < 10) {
    throw new Error(`[${vp.name}] 首页首屏内容过短 (${boot.stageTextLen})`);
  }

  for (const r of ROUTES) {
    await page.evaluate((hash) => { location.hash = hash; }, r);
    await page.waitForTimeout(260);
    const check = await page.evaluate(() => ({
      overflow: document.documentElement.scrollWidth - window.innerWidth,
      len: (document.getElementById('cd-stage')?.innerText || '').trim().length,
    }));
    if (check.overflow > 1) {
      throw new Error(`[${vp.name}] 路由 ${r} 存在横向溢出: ${check.overflow}px`);
    }
    if (check.len < 5) {
      throw new Error(`[${vp.name}] 路由 ${r} 出现白屏`);
    }
  }

  // 测试通用深链 shell.openRoute（含 /study 与 /s/ 短链）与根路由返回 shell.exitApp
  await page.evaluate(() => {
    window.__chadaoEmit?.('shell.openRoute', { route: '/study/ROM/8' });
  });
  await page.waitForTimeout(260);
  const hashAfterRoute = await page.evaluate(() => location.hash);
  if (!hashAfterRoute.startsWith('#/ROM/8')) {
    throw new Error(`[${vp.name}] shell.openRoute 路由映射失败: ${hashAfterRoute}`);
  }

  await page.evaluate(() => {
    window.__chadaoEmit?.('shell.openRoute', { route: '/s/jhn5/live' });
  });
  await page.waitForTimeout(260);
  const hashAfterShort = await page.evaluate(() => location.hash);
  if (!hashAfterShort.startsWith('#/JHN/5')) {
    throw new Error(`[${vp.name}] /s/jhn5/live 短链路由映射失败: ${hashAfterShort}`);
  }

  await page.evaluate(() => { location.hash = '#/'; });
  await page.waitForTimeout(220);
  await page.evaluate(() => {
    window.__chadaoEmit?.('shell.backPressed', {});
  });
  await page.waitForTimeout(150);
  const hasExitApp = await page.evaluate(() => window.__cdShellProbe.methods.includes('shell.exitApp'));
  if (!hasExitApp) {
    throw new Error(`[${vp.name}] 根路由下 shell.backPressed 未调用 shell.exitApp`);
  }

  // 验证 /data/index.json 只读契约
  const idxStatus = await page.evaluate(async () => {
    const r = await fetch('/data/index.json');
    const j = await r.json();
    return { status: r.status, books: Array.isArray(j.books) ? j.books.length : 0 };
  });
  if (idxStatus.status !== 200 || idxStatus.books < 60) {
    throw new Error(`[${vp.name}] /data/index.json 异常: status=${idxStatus.status}, books=${idxStatus.books}`);
  }

  if (pageErrors.length) {
    throw new Error(`[${vp.name}] 存在未捕获 pageerror: ${pageErrors.join(' | ')}`);
  }
  if (localHttpErrors.length) {
    throw new Error(`[${vp.name}] 存在本地 HTTP>=400 请求: ${localHttpErrors.join(' | ')}`);
  }

  await ctx.close();
}

async function runLegacyShellCompatibilityCheck(browser, base) {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 2 });
  const page = await ctx.newPage();
  await page.route(`${base}/local-content/**`, async (route) => {
    const u = new URL(route.request().url());
    const sub = u.pathname.replace(/^\/local-content/, '');
    const res = await fetch(`${base}${sub.startsWith('/data/') || sub.startsWith('/bible') ? sub : `/data${sub}`}`);
    await route.fulfill({ status: res.status, headers: { 'Content-Type': 'application/json' }, body: Buffer.from(await res.arrayBuffer()) });
  });
  await page.addInitScript(bridgeInitScript(), false);
  await page.goto(`${base}/web/#/`, { waitUntil: 'networkidle' });
  await page.waitForTimeout(250);
  const legacyTabbar = await page.evaluate(() => getComputedStyle(document.querySelector('.cd-tabbar')).display);
  if (legacyTabbar !== 'none') {
    throw new Error(`[legacy-compat] 老壳模式下网页底栏未保持隐藏: display=${legacyTabbar}`);
  }
  await ctx.close();
}

async function runAndroidBridgeCheck(browser, base) {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 2 });
  const page = await ctx.newPage();
  await page.route(`${base}/local-content/**`, async (route) => {
    const u = new URL(route.request().url());
    const sub = u.pathname.replace(/^\/local-content/, '');
    const res = await fetch(`${base}${sub.startsWith('/data/') || sub.startsWith('/bible') ? sub : `/data${sub}`}`);
    await route.fulfill({ status: res.status, headers: { 'Content-Type': 'application/json' }, body: Buffer.from(await res.arrayBuffer()) });
  });
  await page.route('https://**/*', async (route) => {
    const reqOrigin = route.request().headers()['origin'] || base;
    await route.fulfill({
      status: 200,
      headers: { 'Content-Type': 'application/json', 'Access-Control-Allow-Origin': reqOrigin, 'Access-Control-Allow-Credentials': 'true' },
      body: '{}',
    });
  });
  await page.addInitScript(() => {
    window.__androidBootCalls = 0;
    function applyAttrs() {
      const r = document.documentElement;
      if (!r) return false;
      r.setAttribute('data-native', '1');
      r.setAttribute('data-pure-web-shell', '1');
      return true;
    }
    if (!applyAttrs()) document.addEventListener('DOMContentLoaded', applyAttrs, { once: true });
    window.__CHADAO_NATIVE__ = { platform: 'android', version: '1.0.15', pureWebShell: true, shellProtocolVersion: 1 };
    window.ChaDaoAndroid = {
      invoke(id, method) {
        if (method === 'pack.bootHealthy') window.__androidBootCalls += 1;
        queueMicrotask(() => window.__chadaoNativeResolve?.(id, true, JSON.stringify({ ok: true, bundleId: 'android_probe' })));
      },
    };
  });
  await page.goto(`${base}/web/#/`, { waitUntil: 'networkidle' });
  await page.waitForTimeout(300);
  const res = await page.evaluate(() => ({
    boot: window.__androidBootCalls,
    tabbar: getComputedStyle(document.querySelector('.cd-tabbar')).display,
  }));
  if (res.boot < 1 || res.tabbar === 'none') {
    throw new Error(`[android-bridge] 校验失败: boot=${res.boot}, tabbar=${res.tabbar}`);
  }
  await ctx.close();
}

async function runChunk404RecoveryCheck(browser, base) {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 2 });
  const page = await ctx.newPage();
  await page.route(`${base}/local-content/**`, async (route) => {
    const u = new URL(route.request().url());
    const sub = u.pathname.replace(/^\/local-content/, '');
    const mapped = `${base}${sub.startsWith('/data/') || sub.startsWith('/bible') ? sub : `/data${sub}`}`;
    const res = await fetch(mapped);
    await route.fulfill({
      status: res.status,
      headers: {
        'Content-Type': res.headers.get('content-type') || 'application/json',
        'Access-Control-Allow-Origin': '*',
      },
      body: Buffer.from(await res.arrayBuffer()),
    });
  });
  await page.route('https://**/*', async (route) => {
    const reqOrigin = route.request().headers()['origin'] || base;
    await route.fulfill({
      status: 200,
      headers: { 'Content-Type': 'application/json', 'Access-Control-Allow-Origin': reqOrigin, 'Access-Control-Allow-Credentials': 'true' },
      body: '{}',
    });
  });

  // 懒分包 404 自愈验证：首次请求 plans-*.js 模拟 404 后，boot-guard 应自动 location.reload() 并渲染 #/plans
  let injected404 = false;
  await page.route(`${base}/web/assets/plans-*.js`, async (route) => {
    if (!injected404) {
      injected404 = true;
      await route.fulfill({ status: 404, body: 'not found' });
      return;
    }
    await route.continue();
  });

  await page.addInitScript(bridgeInitScript(), true);
  await page.goto(`${base}/web/#/`, { waitUntil: 'networkidle' });
  await page.waitForTimeout(250);
  await page.evaluate(() => {
    window.__cdBeforeReloadMark = 'first-load';
    location.hash = '#/plans';
  });

  await page.waitForFunction(
    () =>
      !window.__cdBeforeReloadMark &&
      location.hash === '#/plans' &&
      (document.getElementById('cd-stage')?.innerText || '').trim().length > 10 &&
      !document.body.innerText.includes('页面暂时未加载完成'),
    undefined,
    { timeout: 10_000 },
  );
  if (!injected404) {
    throw new Error('[chunk-404] 未能拦截到 plans-*.js 请求，自愈测试未生效');
  }
  const probe = await page.evaluate(() => window.__cdShellProbe);
  if (!probe || probe.bootHealthyCalls < 1) {
    throw new Error(`[chunk-404] 重载恢复后未上报 pack.bootHealthy`);
  }
  await ctx.close();
}

async function main() {
  if (!existsSync(path.join(PUBLIC_DIR, 'web', 'index.html'))) {
    throw new Error(`缺少 ${PUBLIC_DIR}/web/index.html，请先构建内核并运行 python3 scripts/build_site.py`);
  }
  const pwEntry = findPlaywrightCore();
  const { webkit } = await import(pathToFileURL(pwEntry).href);
  const { srv, base } = await startStaticServer(PUBLIC_DIR);
  const browser = await webkit.launch({ headless: true });

  try {
    for (const vp of VIEWPORTS) {
      await runViewport(browser, base, vp);
    }
    await runChunk404RecoveryCheck(browser, base);
    await runAndroidBridgeCheck(browser, base);
    await runLegacyShellCompatibilityCheck(browser, base);
    console.log(`[check:shell] PASS: WebKit 3 视口（A1 纯轻壳 7 路由 + 懒分包404自愈 + Android桥接 + shell.openRoute + 老壳隐藏兼容）全部通过`);
  } finally {
    await browser.close();
    srv.close();
  }
}

main().catch((err) => {
  console.error(`❌ [check:shell] ${err instanceof Error ? err.message : err}`);
  process.exit(1);
});
