#!/usr/bin/env node
/**
 * 安装本地 Git pre-commit 钩子（指向 scripts/pre-commit-fast.mjs）。
 * 在 CI 或无 .git 目录环境下静默跳过。
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const SCRIPT_DIR = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(SCRIPT_DIR, '..');
const GIT_DIR = path.join(ROOT, '.git');

function resolveHooksDir() {
  if (!fs.existsSync(GIT_DIR)) return null;
  const stat = fs.statSync(GIT_DIR);
  if (stat.isDirectory()) return path.join(GIT_DIR, 'hooks');
  // 支持 git worktree (.git 为文本指针文件)
  const ptr = fs.readFileSync(GIT_DIR, 'utf8').trim();
  const m = ptr.match(/^gitdir:\s*(.+)$/);
  if (!m) return null;
  const resolved = path.resolve(ROOT, m[1]);
  return path.join(resolved, 'hooks');
}

function main() {
  if (process.env.CI) return;
  const hooksDir = resolveHooksDir();
  if (!hooksDir) return;
  fs.mkdirSync(hooksDir, { recursive: true });
  const hookPath = path.join(hooksDir, 'pre-commit');
  const script = [
    '#!/bin/sh',
    '# Auto-installed by scripts/install-git-hooks.mjs (01查到)',
    'exec node "$(git rev-parse --show-toplevel)/scripts/pre-commit-fast.mjs"',
    '',
  ].join('\n');
  fs.writeFileSync(hookPath, script, { encoding: 'utf8', mode: 0o755 });
  fs.chmodSync(hookPath, 0o755);
  console.log('[hooks:install] 已安装 .git/hooks/pre-commit → scripts/pre-commit-fast.mjs');
}

main();
