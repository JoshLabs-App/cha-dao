#!/usr/bin/env node
// 发布后正式站核对（2026-12-15 沿用 AskBible release-verify 门禁）：
// 线上 build-info.json 的 commit 必须是本次发布提交、关键页面活着。不过 = 发布失败。
// 构建：python3 scripts/build_site.py 会把 git HEAD 写进 cd-site/public/build-info.json（Cloudflare 构建环境 = 触发发布的提交）。
// 用法：node scripts/release-verify.mjs [--base https://cd.askbible.me] [--expect-id <提交SHA>]
//       （不带 --expect-id 默认本地 HEAD；正常流程「合进 main 后推 cloud-release」时两者一致）
import { execFileSync } from 'node:child_process';

const arg = (k, d) => { const i = process.argv.indexOf(k); return i > 0 ? process.argv[i + 1] : d; };
const BASE = String(arg('--base', 'https://cd.askbible.me')).replace(/\/$/, '');
let EXPECT_ID = String(arg('--expect-id', ''));
if (!EXPECT_ID) {
  try { EXPECT_ID = execFileSync('git', ['rev-parse', 'HEAD'], { encoding: 'utf8' }).trim(); } catch { EXPECT_ID = ''; }
}

const fails = [];
const ok = (name, detail) => console.log(`[发布核对] ${name}  通过${detail ? `（${detail}）` : ''}`);
const bad = (name, why) => { fails.push(`${name}：${why}`); console.log(`[发布核对] ${name}  不通过（${why}）`); };
const NO_CACHE = { headers: { 'cache-control': 'no-cache' } };

// 1. 版本号：线上必须是本次发布的提交
try {
  const res = await fetch(`${BASE}/build-info.json`, NO_CACHE);
  if (!res.ok) bad('版本号', `HTTP ${res.status}——若 404，说明线上还没有 build-info.json（本次改动尚未部署），部署后此检查生效`);
  else {
    const j = await res.json();
    const commit = String(j.commit || '');
    if (!commit) bad('版本号', '线上 build-info.json 里没有 commit（构建环境取不到 git HEAD，查 chadao-publisher 构建命令）');
    else if (EXPECT_ID && commit !== EXPECT_ID) bad('版本号', `线上是 ${commit.slice(0, 7)}，本次发布的是 ${EXPECT_ID.slice(0, 7)}`);
    else ok('版本号', commit.slice(0, 7));
  }
} catch (e) { bad('版本号', String(e).slice(0, 200)); }

// 2. 关键页面活着（返回真 HTML，防被错误页/空壳顶掉）
for (const [name, path] of [['首页', '/'], ['查经目录', '/study/']]) {
  try {
    const res = await fetch(BASE + path, { ...NO_CACHE, redirect: 'follow' });
    const html = await res.text();
    if (res.status >= 400) bad(name, `HTTP ${res.status}`);
    else if (!/<!doctype html|<html/i.test(html.slice(0, 500))) bad(name, '返回的不是 HTML 页面');
    else ok(name, `${res.status}`);
  } catch (e) { bad(name, String(e).slice(0, 200)); }
}

if (fails.length) {
  console.log('\n正式站核对：不通过。先回滚/排查，不要当发布成功收尾。');
  for (const f of fails) console.log(`  × ${f}`);
  process.exit(1);
}
console.log(`\n正式站核对：全部通过${EXPECT_ID ? `，线上确为本次提交 ${EXPECT_ID.slice(0, 7)}` : ''}。`);
