#!/usr/bin/env node
/**
 * 查到（01查到）全栈代码地图自动生成器（gen-code-map.mjs）
 *
 * 用法：
 *   npm run map        # 扫描仓库源码并重写 docs/CODE_MAP.md
 *   npm run map:check  # 校验 docs/CODE_MAP.md 是否与当前源码完全对齐（CI / pre-commit 门禁）
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const SCRIPT_DIR = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(SCRIPT_DIR, '..');
const OUT_FILE = path.join(ROOT, 'docs/CODE_MAP.md');

const ROUTE_TABLE = [
  ['`/`', '`scripts/site_builder/index_and_cuv.py#build_index_pages`', '网站介绍首页（含 App 下载入口与 `/app/` 预览框）'],
  ['`/app/` (`#/<BOOK>/<CH>`)', '`scripts/app/app.js` + `scripts/app/app.css`', '网页版阅读器外壳（左经文右查经、重点笔记、计划名册）'],
  ['`/study/` · `/study/<book>/`', '`scripts/site_builder/index_and_cuv.py#build_index_pages`', '66 卷查经目录与单卷课程列表'],
  ['`/study/<book>/<c>`', '`scripts/build-web.py` → `scripts/site_builder/lessons_patch.py#patch_common`', '小组查经主讲义页'],
  ['`/study/<book>/<c>/live`', '`scripts/build-flow.py` → `scripts/site_builder/lessons_patch.py#patch_common`', '聚会一题一屏现场版'],
  ['`/study/<book>/<c>/split`', '`scripts/build-split.py` → `scripts/site_builder/lessons_patch.py#patch_split`', '左经文右讲义并排版'],
  ['`/bible/` · `/cuv/<book>/<c>`', '`scripts/site_builder/index_and_cuv.py#build_bible_page` / `#build_cuv_pages`', '和合本单页锚点阅读与按章静态 SEO 页'],
  ['`/method/` · `/method/<id>`', '`scripts/build_method_web.py`', '查经理念与方法论公开页（源自 `docs/00–09`）'],
  ['`/share/` · `/s/<book><c>`', '`scripts/share/*.js` + `cd-site/functions/s/[[slug]].js`', '组长短链与组员无剧透问题长图分享'],
  ['`/account`', '`scripts/site_builder/app_and_meta.py#ACCOUNT_PAGE` + `scripts/site.js`', 'askbible-sync 邮件确认登录 + /v1/sync/chadao 同账号同步'],
  ['`/download` · `/version.json`', '`cd-site/functions/[[path]].js`', 'Cloudflare Pages Functions 代理 R2 安装包与版本清单'],
];

function countLines(absPath) {
  const txt = fs.readFileSync(absPath, 'utf8');
  if (!txt) return 0;
  return txt.endsWith('\n') ? txt.split('\n').length - 1 : txt.split('\n').length;
}

function extractFirstSummary(absPath) {
  const txt = fs.readFileSync(absPath, 'utf8');
  const lines = txt.split('\n').slice(0, 14);
  for (const raw of lines) {
    const line = raw.trim();
    if (!line || line.startsWith('#!') || line.includes('coding:')) continue;
    let m = line.match(/^"""\s*(.+?)(?:"""|$)/);
    if (m && m[1].trim()) return m[1].trim();
    m = line.match(/^\/\*\*?\s*(.+?)(?:\*\/|$)/);
    if (m && m[1].trim() && m[1].trim() !== '*') return m[1].replace(/^\*\s*/, '').trim();
    m = line.match(/^\*\s+(.+)/);
    if (m && m[1].trim() && !m[1].startsWith('@')) return m[1].trim();
    m = line.match(/^(?:\/\/|#)\s*(.+)/);
    if (m && m[1].trim() && !/^[-=─═]+$/.test(m[1].trim())) return m[1].trim();
  }
  return '模块实现文件';
}

function cleanCell(s) {
  return String(s || '')
    .replace(/\|/g, '\\|')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, 68);
}

function scanDirFiles(relDir, exts) {
  const absDir = path.join(ROOT, relDir);
  if (!fs.existsSync(absDir)) return [];
  const entries = fs.readdirSync(absDir, { withFileTypes: true })
    .filter((e) => e.isFile() && !e.name.startsWith('.') && exts.includes(path.extname(e.name)))
    .map((e) => path.posix.join(relDir, e.name))
    .sort();
  return entries.map((rel) => {
    const abs = path.join(ROOT, rel);
    return {
      rel,
      lines: countLines(abs),
      summary: cleanCell(extractFirstSummary(abs)),
    };
  });
}

function collectNavAnchors() {
  const targets = [
    'scripts/site.js',
    ...scanDirFiles('scripts/share', ['.js']).map((x) => x.rel),
  ];
  const anchors = [];
  const seen = new Set();
  const re = /data-cd-nav-id["',\s:=]+([a-z0-9-]+)/gi;
  for (const rel of targets) {
    const abs = path.join(ROOT, rel);
    if (!fs.existsSync(abs)) continue;
    const lines = fs.readFileSync(abs, 'utf8').split('\n');
    lines.forEach((line, idx) => {
      re.lastIndex = 0;
      let m;
      while ((m = re.exec(line)) !== null) {
        const id = m[1];
        const key = `${id}@${rel}`;
        if (seen.has(key)) continue;
        seen.add(key);
        anchors.push({ id, rel, line: idx + 1 });
      }
    });
  }
  return anchors.sort((a, b) => a.id.localeCompare(b.id) || a.rel.localeCompare(b.rel));
}

function renderTable(headers, rows) {
  const head = `| ${headers.join(' | ')} |`;
  const sep = `| ${headers.map(() => '---').join(' | ')} |`;
  const body = rows.map((r) => `| ${r.join(' | ')} |`).join('\n');
  return [head, sep, body].filter(Boolean).join('\n');
}

function generateMarkdown() {
  const webAssets = [
    ...scanDirFiles('scripts', ['.css', '.js', '.mjs']).filter(
      (f) => !f.rel.endsWith('supabase.min.js')
    ),
    ...scanDirFiles('scripts/app', ['.css', '.js']),
    ...scanDirFiles('scripts/share', ['.js']),
  ];

  const pyBuilders = [
    ...scanDirFiles('scripts', ['.py', '.sh']),
    ...scanDirFiles('scripts/site_builder', ['.py']),
  ];
  const edgeFiles = [
    ...scanDirFiles('cd-site/functions', ['.js']),
    ...scanDirFiles('cd-site/functions/s', ['.js']),
    ...scanDirFiles('worker/src', ['.ts', '.js']),
  ];
  const iosFiles = scanDirFiles('ios/ChaDao/Sources', ['.swift']);
  const androidFiles = scanDirFiles('android/app/src/main/java/app/joshlabs/chadao', ['.kt']);
  const navAnchors = collectNavAnchors();

  const sections = [];
  sections.push('# 查到（01查到）全栈代码地图 `CODE_MAP.md`');
  sections.push('');
  sections.push('> 本文档由 `npm run map` (`scripts/gen-code-map.mjs`) 自动扫描生成，并受 `pre-commit` 与 GitHub Actions CI (`npm run map:check`) 强制校验，请勿手工编辑。');
  sections.push('> 架构契约见 `docs/ARCHITECTURE.md`；交接现状见 `docs/HANDOFF.md`。');
  sections.push('');

  sections.push('## 1. 网站路由与源码映射（`cd.askbible.me`）');
  sections.push('');
  sections.push(renderTable(['URL 路由', '构建/运行入口', '职责说明'], ROUTE_TABLE));
  sections.push('');

  sections.push('## 2. 界面定位探针锚点（`data-cd-nav-id`）');
  sections.push('');
  sections.push(
    renderTable(
      ['定位锚点 ID', '源码位置'],
      navAnchors.map((a) => [`\`${a.id}\``, `\`${a.rel}\``])
    )
  );
  sections.push('');

  sections.push(`## 3. 网站前端、色彩令牌与工程门禁脚本（共 ${webAssets.length} 个文件）`);
  sections.push('');
  sections.push(
    renderTable(
      ['文件路径', '职责摘要'],
      webAssets.map((f) => [`\`${f.rel}\``, f.summary])
    )
  );
  sections.push('');

  sections.push(`## 4. 课程编译与出站管线脚本（共 ${pyBuilders.length} 个文件）`);
  sections.push('');
  sections.push(
    renderTable(
      ['文件路径', '职责摘要'],
      pyBuilders.map((f) => [`\`${f.rel}\``, f.summary])
    )
  );
  sections.push('');

  sections.push(`## 5. 边缘函数与 Worker 接口（共 ${edgeFiles.length} 个文件）`);
  sections.push('');
  sections.push(
    renderTable(
      ['文件路径', '职责摘要'],
      edgeFiles.map((f) => [`\`${f.rel}\``, f.summary])
    )
  );
  sections.push('');

  sections.push(`## 6. 原生双端源码概览（iOS ${iosFiles.length} Swift · Android ${androidFiles.length} Kotlin）`);
  sections.push('');
  sections.push('### iOS (`ios/ChaDao/Sources/`)');
  sections.push('');
  sections.push(
    renderTable(
      ['Swift 文件', '职责摘要'],
      iosFiles.map((f) => [`\`${path.basename(f.rel)}\``, f.summary])
    )
  );
  sections.push('');
  sections.push('### Android (`android/app/src/main/java/app/joshlabs/chadao/`)');
  sections.push('');
  sections.push(
    renderTable(
      ['Kotlin 文件', '职责摘要'],
      androidFiles.map((f) => [`\`${path.basename(f.rel)}\``, f.summary])
    )
  );
  sections.push('');

  return sections.join('\n');
}

function main() {
  const checkOnly = process.argv.includes('--check');
  const nextContent = generateMarkdown();

  if (checkOnly) {
    if (!fs.existsSync(OUT_FILE)) {
      console.error('[map:check] 缺少 docs/CODE_MAP.md，请运行 npm run map 生成');
      process.exit(1);
    }
    const curContent = fs.readFileSync(OUT_FILE, 'utf8');
    if (curContent !== nextContent) {
      console.error('[map:check] docs/CODE_MAP.md 与当前源码不一致，请运行 `npm run map` 更新并一并提交');
      process.exit(1);
    }
    console.log('[map:check] 通过 · docs/CODE_MAP.md 与源码 100% 对齐');
    return;
  }

  fs.mkdirSync(path.dirname(OUT_FILE), { recursive: true });
  fs.writeFileSync(OUT_FILE, nextContent, 'utf8');
  console.log(`[map] 已生成 docs/CODE_MAP.md `);
}

main();
