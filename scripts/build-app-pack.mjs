#!/usr/bin/env node
/**
 * 查到（01查到）不死壳热更包清单生成器（build-app-pack.mjs）
 *
 * 扫描静态内核产物目录（默认 kernel/dist-pack），生成文件级 size + SHA-256 的
 * pack-manifest.json（携带 shellProtocolVersion: 1），供 iOS/Android PackStore 做增量无感热更。
 *
 * 用法：
 *   node scripts/build-app-pack.mjs [--dir kernel/dist-pack] [--check] [--sync-native]
 */
import crypto from 'node:crypto';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const SCRIPT_DIR = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(SCRIPT_DIR, '..');
const SHELL_PROTOCOL_VERSION = 1;
const DEFAULT_SIGNING_KEY_PATH = path.join(os.homedir(), '.config', 'chadao', 'pack-signing-key.pem');

export const PACK_SIGNING_PUBLIC_KEY_PEM = [
  '-----BEGIN PUBLIC KEY-----',
  'MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE38zAGG8F4WSf2ATzB7k+YbS7rw4Q',
  '/2evzmN+IiZ+4aT7p/TIgotxKl4nujtSgQEPGYlGjoWTHGY2sPSJnn8Y8Q==',
  '-----END PUBLIC KEY-----',
].join('\n');

export function canonicalManifestPayload(manifest) {
  const schemaVersion = Number(manifest?.schemaVersion ?? 1);
  const proto = Number(manifest?.shellProtocolVersion ?? manifest?.hostProtocol ?? 1);
  const bundleId = String(manifest?.bundleId ?? '');
  const entry = String(manifest?.entry || 'index.html');
  const files = manifest?.files && typeof manifest.files === 'object' ? manifest.files : {};
  const lines = [
    'chadao-pack-v2',
    `schema=${schemaVersion}`,
    `proto=${proto}`,
    `bundle=${bundleId}`,
    `entry=${entry}`,
  ];
  for (const rel of Object.keys(files).sort()) {
    const item = files[rel];
    lines.push(`${rel}:${Number(item?.size ?? 0)}:${String(item?.sha256 ?? '').toLowerCase()}`);
  }
  return `${lines.join('\n')}\n`;
}

export function verifyManifestSignature(manifest, publicKeyPem = PACK_SIGNING_PUBLIC_KEY_PEM) {
  const sig = typeof manifest?.signature === 'string' ? manifest.signature.trim() : '';
  if (!sig) return false;
  try {
    const payload = Buffer.from(canonicalManifestPayload(manifest), 'utf8');
    return crypto.verify('sha256', payload, publicKeyPem, Buffer.from(sig, 'base64'));
  } catch {
    return false;
  }
}

// Cloudflare 后台的密钥输入框是单行的，粘贴会丢掉 PEM 换行；这里按 64 字一行还原
function restorePemNewlines(pem) {
  const m = pem.match(/^-----BEGIN ([A-Z ]+)-----([\s\S]+?)-----END \1-----$/);
  if (!m) return pem;
  const body = m[2].replace(/\\n|\s/g, '');
  return `-----BEGIN ${m[1]}-----\n${body.match(/.{1,64}/g).join('\n')}\n-----END ${m[1]}-----\n`;
}

function resolveSigningPrivateKeyPem() {
  const fromEnv = (process.env.CHADAO_PACK_SIGNING_KEY_PEM || '').trim();
  if (fromEnv) return restorePemNewlines(fromEnv);
  if (fs.existsSync(DEFAULT_SIGNING_KEY_PATH)) {
    return fs.readFileSync(DEFAULT_SIGNING_KEY_PATH, 'utf8');
  }
  throw new Error(`缺少 ECDSA 私钥：请设置 CHADAO_PACK_SIGNING_KEY_PEM 或写入 ${DEFAULT_SIGNING_KEY_PATH}`);
}

function parseArgs(argv) {
  let dir = path.join(ROOT, 'kernel', 'dist-pack');
  let check = false;
  let syncNative = false;
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === '--dir' && argv[i + 1]) dir = path.resolve(argv[++i]);
    else if (argv[i] === '--check') check = true;
    else if (argv[i] === '--sync-native' || argv[i] === '--sync-shells') syncNative = true;
  }
  return { dir, check, syncNative };
}

// ── 热更包版本号：唯一生成处（体检 2026-12-23 P1-3）──
// 版本号 = 提交当天（UTC）- 提交号前 8 位 - 内容哈希前 10 位。
// 三段都只由「哪个提交 + 包里有什么」决定，同一个提交在本机、云端、哪天构建，出来的都是同一个号。
// 以前用「构建当天 + git 自己决定长度的短提交号」：云端浅克隆给 7 位、本机给 8 位，同内容出了两个号。
export const BUNDLE_ID_RE = /^(\d{8})-([0-9a-f]{8})-([0-9a-f]{10})$/;

export function makeBundleId({ commitSha, commitUnixSeconds, contentHash }) {
  const sha = String(commitSha || '').trim().toLowerCase();
  if (!/^[0-9a-f]{40}$/.test(sha)) throw new Error(`版本号需要完整的 40 位提交号，拿到的是「${commitSha}」`);
  const secs = Number(commitUnixSeconds);
  if (!Number.isInteger(secs) || secs <= 0) throw new Error(`版本号需要提交时间（秒），拿到的是「${commitUnixSeconds}」`);
  const day = new Date(secs * 1000).toISOString().slice(0, 10).replace(/-/g, '');
  const id = `${day}-${sha.slice(0, 8)}-${contentHash}`;
  if (!BUNDLE_ID_RE.test(id)) throw new Error(`生成的版本号不合规：${id}`);
  return id;
}

/** 版本号有什么问题（没问题返回空数组）。给了 files 就顺带核对内容哈希那一段。 */
export function bundleIdProblems(bundleId, files) {
  const m = BUNDLE_ID_RE.exec(String(bundleId ?? ''));
  if (!m) return [`版本号「${bundleId}」不是「8 位日期-8 位提交号-10 位内容哈希」`];
  if (files && typeof files === 'object' && m[3] !== computeContentHash(files)) {
    return [`版本号「${bundleId}」的内容哈希与包内文件不符（应为 ${computeContentHash(files)}）`];
  }
  return [];
}

function readHeadCommit() {
  try {
    const out = execFileSync('git', ['show', '-s', '--format=%H %ct', 'HEAD'], { cwd: ROOT, encoding: 'utf8' }).trim();
    const [commitSha, ct] = out.split(/\s+/);
    return { commitSha, commitUnixSeconds: Number(ct) };
  } catch (e) {
    throw new Error(`取不到当前提交（git show HEAD 失败），无法生成版本号：${String(e?.message || e).split('\n')[0]}`);
  }
}

function walkFiles(baseDir, relDir = '', out = []) {
  const abs = relDir ? path.join(baseDir, relDir) : baseDir;
  for (const entry of fs.readdirSync(abs, { withFileTypes: true })) {
    if (entry.name.startsWith('.')) continue;
    const rel = relDir ? `${relDir}/${entry.name}` : entry.name;
    if (entry.isDirectory()) {
      walkFiles(baseDir, rel, out);
    } else if (entry.isFile() && rel !== 'pack-manifest.json') {
      out.push(rel);
    }
  }
  return out;
}

function computeFilesMap(dir) {
  const relFiles = walkFiles(dir).sort();
  const files = {};
  for (const rel of relFiles) {
    const buf = fs.readFileSync(path.join(dir, rel));
    const sha256 = crypto.createHash('sha256').update(buf).digest('hex');
    files[rel] = { size: buf.length, sha256 };
  }
  return files;
}

export function computeContentHash(files) {
  const h = crypto.createHash('sha256');
  for (const k of Object.keys(files).sort()) {
    const v = files[k];
    h.update(`${k}:${v.size}:${v.sha256}\n`);
  }
  return h.digest('hex').slice(0, 10);
}

function syncToNativeDir(srcDir, dstDir) {
  fs.rmSync(dstDir, { recursive: true, force: true });
  fs.mkdirSync(dstDir, { recursive: true });
  fs.cpSync(srcDir, dstDir, { recursive: true });
}

function main() {
  const { dir, check, syncNative } = parseArgs(process.argv.slice(2));
  if (!fs.existsSync(dir)) {
    console.error(`[build-app-pack] 目录不存在: ${dir}`);
    process.exit(1);
  }
  const entryPath = path.join(dir, 'index.html');
  if (!fs.existsSync(entryPath)) {
    console.error(`[build-app-pack] 缺少入口文件: ${entryPath}`);
    process.exit(1);
  }

  const files = computeFilesMap(dir);
  const manifestPath = path.join(dir, 'pack-manifest.json');
  const contentHash = computeContentHash(files);

  if (check) {
    if (!fs.existsSync(manifestPath)) {
      console.error(`[build-app-pack] 缺少 ${manifestPath}`);
      process.exit(1);
    }
    const existing = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));
    if (existing.schemaVersion !== 1 || existing.entry !== 'index.html') {
      console.error('[build-app-pack] pack-manifest.json schemaVersion 或 entry 无效');
      process.exit(1);
    }
    if (!Number.isInteger(existing.shellProtocolVersion) || existing.shellProtocolVersion < 1) {
      console.error('[build-app-pack] pack-manifest.json 缺少有效的 shellProtocolVersion');
      process.exit(1);
    }
    if (!existing.files?.['shell-tabs.json']) {
      console.error('[build-app-pack] pack-manifest.json 缺少 shell-tabs.json');
      process.exit(1);
    }
    if (JSON.stringify(existing.files) !== JSON.stringify(files)) {
      console.error('[build-app-pack] pack-manifest.json 与 dist-pack 文件内容不一致，请重新生成');
      process.exit(1);
    }
    const idProblems = bundleIdProblems(existing.bundleId, files);
    if (idProblems.length) {
      console.error(`[build-app-pack] ${idProblems.join('；')}，请重新生成`);
      process.exit(1);
    }
    if (!verifyManifestSignature(existing)) {
      console.error('[build-app-pack] pack-manifest.json 缺少有效的 ECDSA P-256 签名或验签失败');
      process.exit(1);
    }
    console.log(
      `[build-app-pack] PASS: ${Object.keys(files).length} 个文件 SHA-256 + ECDSA 签名全部一致 (${existing.bundleId}, proto=${existing.shellProtocolVersion})`
    );
    return;
  }

  const manifest = {
    schemaVersion: 1,
    shellProtocolVersion: SHELL_PROTOCOL_VERSION,
    hostProtocol: SHELL_PROTOCOL_VERSION,
    bundleId: makeBundleId({ ...readHeadCommit(), contentHash }),
    builtAt: new Date().toISOString(),
    entry: 'index.html',
    files,
  };
  const privKeyPem = resolveSigningPrivateKeyPem();
  const sig = crypto
    .sign('sha256', Buffer.from(canonicalManifestPayload(manifest), 'utf8'), privKeyPem)
    .toString('base64');
  manifest.signature = sig;
  if (!verifyManifestSignature(manifest)) {
    console.error('[build-app-pack] 私钥与内置 PACK_SIGNING_PUBLIC_KEY_PEM 不匹配，自检失败');
    process.exit(1);
  }
  fs.writeFileSync(manifestPath, JSON.stringify(manifest, null, 2) + '\n', 'utf8');
  console.log(
    `[build-app-pack] 已生成并签名 ${manifestPath} (${Object.keys(files).length} files, bundleId=${manifest.bundleId}, proto=${SHELL_PROTOCOL_VERSION})`
  );

  if (syncNative) {
    const iosWebPack = path.join(ROOT, 'ios', 'ChaDao', 'Resources', 'WebPack');
    const androidWebPack = path.join(ROOT, 'android', 'app', 'src', 'main', 'assets', 'webpack');
    syncToNativeDir(dir, iosWebPack);
    syncToNativeDir(dir, androidWebPack);
    console.log('[build-app-pack] 已同步内置 WebPack -> ios/ChaDao/Resources/WebPack & android/app/src/main/assets/webpack');
  }
}

const isDirectMain = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isDirectMain) {
  main();
}
