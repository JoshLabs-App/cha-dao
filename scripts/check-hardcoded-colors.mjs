#!/usr/bin/env node
/**
 * 查到（01查到）全站色彩门禁（check-hardcoded-colors.mjs）
 *
 * 规则：
 * 1. `scripts/tokens.css` 是全站唯一系统色彩真源（定义 `--cd-*` 浅色/深色令牌）。
 * 2. 新增或已重构的前端文件对野生 `#hex` / `rgb()` / `rgba()` / `hsl()` / `hsla()` 零容忍（上限 = 0）。
 * 3. 历史遗留文件受 `scripts/legacy-color-budgets.json` 冻结上限约束：只减不增，超标即报错阻断。
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const SCRIPT_DIR = path.dirname(fileURLToPath(import.meta.url));
const DEFAULT_ROOT = path.resolve(SCRIPT_DIR, '..');

function parseArgs(argv) {
  let root = DEFAULT_ROOT;
  let updateBudgets = false;
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === '--root' && argv[i + 1]) {
      root = path.resolve(argv[++i]);
    } else if (argv[i] === '--update-budgets') {
      updateBudgets = true;
    }
  }
  return { root, updateBudgets };
}

const SCAN_DIRS = ['scripts', 'cd-site/functions'];
const EXTENSIONS = new Set(['.css', '.js', '.mjs']);

const EXEMPT_FILES = new Set([
  'scripts/tokens.css',               // 单一色彩真源
  'scripts/share/03-canvas-card.js',  // 离线导出暖米色实体长图 Canvas（免疫暗色模式）
  'scripts/check-hardcoded-colors.mjs',
]);

function stripComments(src, ext) {
  let out = src.replace(/\/\*[\s\S]*?\*\//g, (m) => m.replace(/[^\n]/g, ' '));
  if (ext !== '.css') {
    out = out.replace(/(^|[^:\\])\/\/[^\n]*/gm, '$1');
  }
  return out;
}

function findColorLiterals(content, ext) {
  const cleaned = stripComments(content, ext);
  const lines = cleaned.split('\n');
  const hits = [];
  const hexRe = /#(?:[0-9a-fA-F]{3,4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})\b/g;
  const fnRe = /\b(?:rgba?|hsla?)\s*\(/gi;

  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    let m;
    hexRe.lastIndex = 0;
    while ((m = hexRe.exec(line)) !== null) {
      const idx = m.index;
      const prev = idx > 0 ? line[idx - 1] : '';
      // 排除 HTML 实体 &#x... 或 URL 锚点中的非色值引用
      if (prev === '&' || prev === '/' || /[a-zA-Z0-9_-]/.test(prev)) continue;
      hits.push({ line: i + 1, token: m[0] });
    }
    fnRe.lastIndex = 0;
    while ((m = fnRe.exec(line)) !== null) {
      hits.push({ line: i + 1, token: m[0].replace(/\s*\($/, '(') + '...)' });
    }
  }
  return hits;
}

function walkFiles(baseDir, relDir, results = []) {
  const absDir = path.join(baseDir, relDir);
  if (!fs.existsSync(absDir)) return results;
  for (const entry of fs.readdirSync(absDir, { withFileTypes: true })) {
    if (entry.name.startsWith('.')) continue;
    const relPath = path.posix.join(relDir.split(path.sep).join('/'), entry.name);
    if (entry.isDirectory()) {
      walkFiles(baseDir, relPath, results);
    } else if (entry.isFile() && EXTENSIONS.has(path.extname(entry.name))) {
      results.push(relPath);
    }
  }
  return results;
}

function main() {
  const { root, updateBudgets } = parseArgs(process.argv.slice(2));
  const tokensPath = path.join(root, 'scripts/tokens.css');
  if (!fs.existsSync(tokensPath)) {
    console.error('[check:colors] 缺少单一色彩真源文件 scripts/tokens.css');
    process.exit(1);
  }
  const tokensText = fs.readFileSync(tokensPath, 'utf8');
  if (!tokensText.includes('--cd-ground:') || !tokensText.includes('prefers-color-scheme: dark')) {
    console.error('[check:colors] scripts/tokens.css 未包含完整的浅/深色 --cd-* 令牌定义');
    process.exit(1);
  }

  const budgetPath = path.join(root, 'scripts/legacy-color-budgets.json');
  let budgets = {};
  if (fs.existsSync(budgetPath)) {
    const parsed = JSON.parse(fs.readFileSync(budgetPath, 'utf8'));
    budgets = parsed.files || {};
  }

  const files = [];
  for (const dir of SCAN_DIRS) {
    walkFiles(root, dir, files);
  }
  files.sort();

  const currentCounts = {};
  const violations = [];
  let scannedCount = 0;

  for (const rel of files) {
    if (EXEMPT_FILES.has(rel)) continue;
    scannedCount++;
    const abs = path.join(root, rel);
    const content = fs.readFileSync(abs, 'utf8');
    const hits = findColorLiterals(content, path.extname(rel));
    if (hits.length > 0) {
      currentCounts[rel] = hits.length;
    }
    const allowed = Object.prototype.hasOwnProperty.call(budgets, rel) ? budgets[rel] : 0;
    if (hits.length > allowed) {
      violations.push({ rel, count: hits.length, allowed, sample: hits.slice(0, 5) });
    }
  }

  if (updateBudgets) {
    const sortedFiles = {};
    for (const k of Object.keys(currentCounts).sort()) {
      sortedFiles[k] = currentCounts[k];
    }
    const payload = {
      comment: '历史遗留硬编码色值冻结上限（只减不增；不在本表中的文件一律零容忍 = 0）',
      tokenSource: 'scripts/tokens.css',
      files: sortedFiles,
    };
    fs.writeFileSync(budgetPath, JSON.stringify(payload, null, 2) + '\n', 'utf8');
    console.log(`[check:colors] 已更新遗留色值预算表 → scripts/legacy-color-budgets.json (${Object.keys(sortedFiles).length} 个历史文件)`);
    return;
  }

  if (violations.length > 0) {
    console.error('[check:colors] 发现超出预算的硬编码色值（请改用 scripts/tokens.css 中的 var(--cd-*)）：');
    for (const v of violations) {
      const sampleStr = v.sample.map((h) => `L${h.line}:${h.token}`).join(', ');
      console.error(`  ✗ ${v.rel}: 实际 ${v.count} 处 > 允许上限 ${v.allowed} 处 (${sampleStr})`);
    }
    process.exit(1);
  }

  const legacyTotal = Object.values(currentCounts).reduce((a, b) => a + b, 0);
  console.log(`[check:colors] 通过 · 扫描 ${scannedCount} 个文件 · 新增野生色值 0 · 遗留冻结文件 ${Object.keys(currentCounts).length} 个（共 ${legacyTotal} 处未超上限）`);
}

main();
