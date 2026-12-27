#!/usr/bin/env node
/**
 * Git pre-commit 极速门禁（pre-commit-fast.mjs）：
 * 1. 拦截外置缓存软链目录与超大二进制产物误暂存；
 * 2. 校验 share.js 拆分模块构建同步（build-share.mjs --check）；
 * 3. 校验单一色彩真源与硬编码色值门禁（check-hardcoded-colors.mjs）；
 * 4. 校验全栈代码地图对齐（gen-code-map.mjs --check）。
 */
import { execFileSync } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const SCRIPT_DIR = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(SCRIPT_DIR, '..');

const FORBIDDEN_PREFIXES = [
  'android/.gradle',
  'android/build',
  'android/app/build',
  'worker/.wrangler',
  'cd-site/.wrangler',
  'cd-site/public',
  'web/shots',
];

function getStagedFiles() {
  const out = execFileSync('git', ['diff', '--cached', '--name-only', '--diff-filter=ACMR'], {
    cwd: ROOT,
    encoding: 'utf8',
  }).trim();
  return out ? out.split('\n').filter(Boolean) : [];
}

function runNodeGate(scriptRel, args = []) {
  execFileSync(process.execPath, [path.join(ROOT, scriptRel), ...args], {
    cwd: ROOT,
    stdio: 'inherit',
  });
}

function main() {
  const staged = getStagedFiles();
  if (staged.length === 0) return;

  for (const f of staged) {
    for (const prefix of FORBIDDEN_PREFIXES) {
      if (f === prefix || f.startsWith(prefix + '/')) {
        console.error(`[pre-commit] 严禁提交外置编译/产物目录：${f}`);
        process.exit(1);
      }
    }
  }

  const touchesCode = staged.some((f) =>
    f.startsWith('scripts/') ||
    f.startsWith('kernel/src/') ||
    f.startsWith('cd-site/') ||
    f.startsWith('worker/') ||
    f.startsWith('ios/ChaDao/Sources/') ||
    f.startsWith('android/app/src/main/java/') ||
    f === 'package.json' ||
    f === 'docs/CODE_MAP.md'
  );

  if (!touchesCode) return;

  runNodeGate('scripts/check-boundaries.mjs');
  runNodeGate('scripts/build-share.mjs', ['--check']);
  runNodeGate('scripts/check-hardcoded-colors.mjs');
  runNodeGate('scripts/gen-code-map.mjs', ['--check']);
}

main();
