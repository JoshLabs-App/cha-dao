#!/usr/bin/env node
/**
 * ChaDao-TEMP 临时快照与过期垃圾自动清理脚本
 *
 * 原则：只清超过阈值（默认 7 天）的临时快照与日志，严禁删除活跃软链目录与增量构建缓存：
 * - 永久保护：android-gradle（.gradle 增量缓存）、android-build、android-app-build、
 *             cd-site-public、worker-wrangler/state、cd-site-wrangler/state、node_modules、.cache
 *             （web/shots 商店截图已迁出至 ../商店截图）
 * - 自动清理：ChaDao-TEMP 下 >7 天的临时快照（tmp-* / *.tmp / *.log / stale .worktrees / wrangler tmp/*）
 *
 * 用法：
 *   node scripts/clean-temp.mjs            # 默认清理超过 7 天的临时快照
 *   node scripts/clean-temp.mjs --days=3   # 自定义过期天数
 *   node scripts/clean-temp.mjs --dry-run  # 仅预览不删除
 */
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';

const ROOT = path.resolve(import.meta.dirname, '..');
const DEFAULT_TEMP_ROOT = path.resolve(ROOT, '../../../TEMP/ChaDao-TEMP');
const args = process.argv.slice(2);
const dryRun = args.includes('--dry-run');
const daysArg = args.find((a) => a.startsWith('--days='));
const parsedDays = daysArg ? Number(daysArg.slice('--days='.length)) : 7;
const MAX_AGE_DAYS = Number.isFinite(parsedDays) && parsedDays >= 0 ? parsedDays : 7;
const CUTOFF_MS = Date.now() - MAX_AGE_DAYS * 24 * 60 * 60 * 1000;

const PROTECTED_TOP_DIRS = new Set([
  'android-gradle',
  'android-build',
  'android-app-build',
  'worker-wrangler',
  'cd-site-wrangler',
  'cd-site-public',
  'node_modules',
  '.cache',
  '.worktrees',
]);

const TEMP_SNAPSHOT_RE = /^(?:tmp[-_].*|snapshot[-_].*|sim[-_].*|ios-build.*|npm-debug\.log.*|.*\.(?:tmp|log))$/i;
const removed = [];

function safeRealpath(p) {
  try {
    return fs.realpathSync(p);
  } catch {
    return null;
  }
}

function resolveTempRoot() {
  for (const probe of ['cd-site/public', 'android/.gradle']) {
    const real = safeRealpath(path.join(ROOT, probe));
    if (real) {
      const parent = path.dirname(real);
      if (path.basename(parent) === 'ChaDao-TEMP') return parent;
    }
  }
  return fs.existsSync(DEFAULT_TEMP_ROOT) ? DEFAULT_TEMP_ROOT : null;
}

function getActiveWorktreePaths() {
  const active = new Set();
  try {
    const out = execFileSync('git', ['worktree', 'list', '--porcelain'], {
      cwd: ROOT,
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'ignore'],
    });
    let current = null;
    let prunable = false;
    const flush = () => {
      if (current && !prunable) {
        active.add(path.resolve(current));
        const real = safeRealpath(current);
        if (real) active.add(real);
      }
      current = null;
      prunable = false;
    };
    for (const line of out.split('\n')) {
      if (line.startsWith('worktree ')) {
        flush();
        current = line.slice('worktree '.length).trim();
      } else if (line.startsWith('prunable')) {
        prunable = true;
      } else if (line.trim() === '') {
        flush();
      }
    }
    flush();
  } catch {
    // ignore if git unavailable
  }
  return active;
}

function removeExpired(fullPath, label) {
  try {
    const st = fs.lstatSync(fullPath);
    if (st.mtimeMs >= CUTOFF_MS) return;
    if (dryRun) {
      removed.push(`[dry-run] ${label}`);
      return;
    }
    fs.rmSync(fullPath, { recursive: true, force: true });
    removed.push(label);
  } catch {
    // never block builds
  }
}

// 1. Prune stale git worktree metadata
try {
  if (!dryRun) {
    execFileSync('git', ['worktree', 'prune'], { cwd: ROOT, stdio: 'ignore' });
  }
} catch {
  // ignore
}

const tempRoot = resolveTempRoot();
if (tempRoot && fs.existsSync(tempRoot)) {
  // 2. Clean ChaDao-TEMP top-level temporary snapshots > MAX_AGE_DAYS (protecting .gradle & symlinked dirs)
  for (const ent of fs.readdirSync(tempRoot, { withFileTypes: true })) {
    if (ent.name === '.DS_Store' || PROTECTED_TOP_DIRS.has(ent.name)) continue;
    const full = path.join(tempRoot, ent.name);
    if (TEMP_SNAPSHOT_RE.test(ent.name) || ent.isDirectory()) {
      removeExpired(full, `ChaDao-TEMP/${ent.name}`);
    }
  }

  // 3. Clean stale wrangler tmp/* sub-snapshots > MAX_AGE_DAYS while keeping wrangler state/cache
  for (const wrDir of ['worker-wrangler', 'cd-site-wrangler']) {
    const tmpSub = path.join(tempRoot, wrDir, 'tmp');
    if (!fs.existsSync(tmpSub)) continue;
    for (const ent of fs.readdirSync(tmpSub, { withFileTypes: true })) {
      if (ent.name === '.DS_Store') continue;
      removeExpired(path.join(tmpSub, ent.name), `ChaDao-TEMP/${wrDir}/tmp/${ent.name}`);
    }
  }

  // 4. Clean inactive .worktrees/* > MAX_AGE_DAYS
  for (const wtBase of [path.join(ROOT, '.worktrees'), path.join(tempRoot, '.worktrees')]) {
    const wtReal = safeRealpath(wtBase);
    if (!wtReal || !fs.existsSync(wtReal)) continue;
    const active = getActiveWorktreePaths();
    for (const ent of fs.readdirSync(wtReal, { withFileTypes: true })) {
      if (ent.name === '.DS_Store') continue;
      const full = path.join(wtReal, ent.name);
      const linked = path.join(wtBase, ent.name);
      if (active.has(full) || active.has(linked)) continue;
      removeExpired(full, `.worktrees/${ent.name}`);
    }
  }
}

if (removed.length > 0) {
  console.log(`🧹 clean-temp: cleaned ${removed.length} expired item(s): ${removed.join(', ')}`);
} else {
  console.log(`🧹 clean-temp: clean (0 expired items, threshold ${MAX_AGE_DAYS}d, .gradle protected)`);
}
