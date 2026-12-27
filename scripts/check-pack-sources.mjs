#!/usr/bin/env node
/**
 * 热更包「各来源必须同一个版本号」门禁（体检 2026-12-23 P1-3）。
 *
 * 来源清单不在这里另写一份：直接读两端壳里写死的地址（iOS PackStoreCore.prodBases、
 * 安卓 PackStoreEngine.PROD_BASES），两端必须一致，再逐个取线上清单核对：
 *   1. 每个来源都取得到清单、签名验得过；
 *   2. 版本号是统一格式，且内容哈希那一段与清单里的文件对得上；
 *   3. 所有来源的版本号完全相同；
 *   4. 带 --expect-local 时，还必须等于本机刚构建的 kernel/dist-pack/pack-manifest.json。
 * 任何一条不过就退出 1。
 *
 * 用法：node scripts/check-pack-sources.mjs [--expect-local] [--expect-id <版本号>]
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { bundleIdProblems, verifyManifestSignature } from './build-app-pack.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const IOS_CORE = 'ios/ChaDao/Sources/PackStoreCore/PackStoreCore.swift';
const ANDROID_ENGINE = 'android/app/src/main/java/app/joshlabs/chadao/PackStoreEngine.kt';

/** 从壳源码里抠出来源清单：`<marker> … [ 或 ( … ] 或 )` 之间的 https 地址。 */
export function parseBases(source, marker) {
  const at = source.indexOf(marker);
  if (at < 0) return [];
  const open = source.slice(at).search(/[[(]/);
  if (open < 0) return [];
  const rest = source.slice(at + open + 1);
  const close = rest.search(/[\])]/);
  return [...rest.slice(0, close < 0 ? undefined : close).matchAll(/"(https:\/\/[^"]+)"/g)].map((m) => m[1]);
}

export function readShellBases(root = ROOT) {
  const ios = parseBases(fs.readFileSync(path.join(root, IOS_CORE), 'utf8'), 'static let prodBases');
  const android = parseBases(fs.readFileSync(path.join(root, ANDROID_ENGINE), 'utf8'), 'val PROD_BASES');
  return { ios, android };
}

/**
 * 纯判断：给每个来源取回来的结果，说出哪里不过。
 * results: [{ base, manifest? , error? }]；返回问题列表（空 = 通过）。
 */
export function judgeSources(results, { expectId = '' } = {}) {
  const problems = [];
  if (results.length < 2) problems.push(`来源只有 ${results.length} 个，至少要 2 个才谈得上一致`);
  const ids = new Map();
  for (const r of results) {
    if (r.error || !r.manifest) {
      problems.push(`${r.base} 取不到清单：${r.error || '空'}`);
      continue;
    }
    const id = String(r.manifest.bundleId ?? '');
    for (const p of bundleIdProblems(id, r.manifest.files)) problems.push(`${r.base} ${p}`);
    if (!verifyManifestSignature(r.manifest)) problems.push(`${r.base} 清单签名验不过（${id}）`);
    ids.set(id, [...(ids.get(id) || []), r.base]);
  }
  if (ids.size > 1) {
    const lines = [...ids].map(([id, bases]) => `    ${id}  ← ${bases.join('、')}`);
    problems.push(`各来源版本号不一致（${ids.size} 个不同的号）：\n${lines.join('\n')}`);
  }
  if (expectId) {
    for (const [id, bases] of ids) {
      if (id !== expectId) problems.push(`线上是 ${id}（${bases.join('、')}），本次应为 ${expectId}`);
    }
  }
  return problems;
}

async function fetchManifest(base) {
  const url = `${base}pack-manifest.json?t=${Date.now()}`;
  let last = '';
  for (let i = 0; i < 3; i++) {
    try {
      const res = await fetch(url, { headers: { 'Cache-Control': 'no-cache' }, redirect: 'follow' });
      if (res.status !== 200) throw new Error(`HTTP ${res.status}`);
      let m = await res.json();
      if (typeof m.payload === 'string') m = JSON.parse(m.payload);
      return { base, manifest: m };
    } catch (e) {
      last = String(e?.message || e);
      await new Promise((r) => setTimeout(r, 800 * (i + 1)));
    }
  }
  return { base, error: last };
}

async function main() {
  const argv = process.argv.slice(2);
  const { ios, android } = readShellBases();
  if (!ios.length || JSON.stringify(ios) !== JSON.stringify(android)) {
    console.error(`[check:pack:same] 两端壳的来源清单不一致或读不到：\n  iOS    ${JSON.stringify(ios)}\n  安卓   ${JSON.stringify(android)}`);
    process.exit(1);
  }

  let expectId = '';
  const at = argv.indexOf('--expect-id');
  if (at >= 0) expectId = String(argv[at + 1] || '');
  if (argv.includes('--expect-local')) {
    const local = path.join(ROOT, 'kernel', 'dist-pack', 'pack-manifest.json');
    if (!fs.existsSync(local)) {
      console.error(`[check:pack:same] 带了 --expect-local 但本机没有 ${local}（先 npm run build:kernel）`);
      process.exit(1);
    }
    expectId = String(JSON.parse(fs.readFileSync(local, 'utf8')).bundleId || '');
  }

  const results = await Promise.all(ios.map(fetchManifest));
  for (const r of results) console.log(`[check:pack:same] ${r.base}  ${r.manifest ? r.manifest.bundleId : `取不到（${r.error}）`}`);
  const problems = judgeSources(results, { expectId });
  if (problems.length) {
    console.error(`\n[check:pack:same] 不通过（${problems.length} 项）：`);
    for (const p of problems) console.error(`  × ${p}`);
    console.error(
      '\n怎么对齐：前 3 个来源由热更包上传（ship:pack / ship:all）更新，最后一个 v2-static 随整站发布更新。\n' +
        '在同一个提交上把两边都发一遍即可——直接跑 npm run ship:all；或先推 cloud-release 发整站，再在同一提交跑 npm run ship:pack。',
    );
    process.exit(1);
  }
  console.log(`[check:pack:same] 通过：${results.length} 个来源版本号一致 ${results[0].manifest.bundleId}${expectId ? '（等于本次构建）' : ''}`);
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main().catch((e) => {
    console.error(`[check:pack:same] ${e?.message || e}`);
    process.exit(1);
  });
}
