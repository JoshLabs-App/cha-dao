#!/usr/bin/env node
/**
 * 安全区（刘海 / 灵动岛）门禁 · 生成模板源
 *
 * 背景（2026-12-26）：讲义版 .top 吸顶顶栏漏写顶部安全区，1189 页返回键
 * 在全屏打开时压在灵动岛下。壳内主站有 --cd-safe-top 令牌体系，但独立
 * 生成页模板（scripts/build-*.py 等）不走主站 CSS，没人扫。
 *
 * 本门禁扫模板源里所有 position:sticky + top:0 的栏：自身必须含
 * safe-area-inset-top 或 --cd-safe-top，否则失败。例外必须登记在
 * ALLOW 并写明理由（如栏在内部滚动容器里、或内层包装器已预留）。
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

// 例外登记：文件 → 选择器 → 理由
const ALLOW = {
  'scripts/build-index.py': {
    '.bar': '内层 .bar .wrap 已 padding-top:max(12px,env(safe-area-inset-top))',
  },
  'scripts/build-bundle.py': {
    '.bnav': '在左栏内部滚动容器 .col>.body 里吸顶，top:0 相对容器非视口，上方已有安全区顶栏',
  },
  'scripts/build-split.py': {
    '.bnav': '在左栏内部滚动容器 .col>.body 里吸顶，top:0 相对容器非视口，上方已有安全区顶栏',
  },
};

// 关键栏逐条断言：文件 → 选择器 → 必须含的令牌
const MUST_HAVE = {
  'scripts/build-web.py': { '.top': ['safe-area-inset-top', '--cd-safe-top'] },
  'scripts/app/app.css': { '.inst': ['safe-area-inset-top', '--cd-safe-top'] },
  'scripts/build-index.py': { '.bar .wrap': ['safe-area-inset-top'] },
};

function listFiles() {
  const out = [];
  for (const name of fs.readdirSync(path.join(ROOT, 'scripts'))) {
    if (/^build-.*\.py$/.test(name) || /^build_.*\.py$/.test(name)) out.push(`scripts/${name}`);
  }
  const sb = path.join(ROOT, 'scripts/site_builder');
  if (fs.existsSync(sb)) {
    for (const name of fs.readdirSync(sb)) {
      if (name.endsWith('.py')) out.push(`scripts/site_builder/${name}`);
    }
  }
  const app = path.join(ROOT, 'scripts/app');
  if (fs.existsSync(app)) {
    for (const name of fs.readdirSync(app)) {
      if (name.endsWith('.css')) out.push(`scripts/app/${name}`);
    }
  }
  return out;
}

function parseBlocks(text) {
  const css = text.replace(/\/\*[\s\S]*?\*\//g, '');
  const blocks = [];
  const re = /([^{}]+)\{([^{}]*)\}/g;
  let m;
  while ((m = re.exec(css))) {
    blocks.push({
      selector: m[1].replace(/\s+/g, ' ').trim().split(';').pop().trim(),
      body: m[2].replace(/\s+/g, ''),
    });
  }
  return blocks;
}

const offenders = [];
const missing = [];
for (const file of listFiles()) {
  const blocks = parseBlocks(fs.readFileSync(path.join(ROOT, file), 'utf8'));
  for (const b of blocks) {
    const stickyTop = b.body.includes('position:sticky') && /(^|;)top:0(;|$)/.test(b.body);
    if (!stickyTop) continue;
    const hasSafe = b.body.includes('safe-area-inset-top') || b.body.includes('--cd-safe-top');
    if (hasSafe) continue;
    const cls = (b.selector.match(/\.[A-Za-z][\w-]*/) || [b.selector])[0];
    if (ALLOW[file] && ALLOW[file][cls]) continue;
    offenders.push(`${file} :: ${b.selector}`);
  }
  for (const [sel, tokens] of Object.entries(MUST_HAVE[file] || {})) {
    for (const token of tokens) {
      const hit = blocks.find((b) => b.selector.includes(sel) && b.body.includes(token));
      if (!hit) missing.push(`${file} :: ${sel} 缺 ${token}`);
    }
  }
}

if (offenders.length || missing.length) {
  console.error('安全区门禁失败：以下吸顶栏贴屏幕顶部却没预留刘海/灵动岛安全区，栏内按键会被挡住点不到：');
  for (const o of offenders) console.error('  - ' + o);
  for (const o of missing) console.error('  - ' + o);
  console.error('处理：给该栏加 padding-top:max(env(safe-area-inset-top,0px),var(--cd-safe-top,0px))；');
  console.error('确属内部滚动容器/内层已预留的，登记进 scripts/check-safe-area.mjs 的 ALLOW 并写明理由。');
  process.exit(1);
}
console.log('安全区门禁通过（生成模板源吸顶栏均含顶部安全区）');
