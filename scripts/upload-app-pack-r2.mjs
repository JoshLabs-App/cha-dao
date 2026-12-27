#!/usr/bin/env node
/**
 * 将 kernel/dist-pack/ 极速增量原子上传至 Cloudflare R2 (chadao-media/v2/pack/)：
 * - 双轨物理隔离：
 *     --track v2         （默认）写入 v2/pack/（A1 终极不死壳专用，携带 shellProtocolVersion）
 *     --track pack       已为已上架旧版 iOS/Android 永久冻结，必须显式附带 --unlock-legacy-pack 才允许写入
 * - 两阶段灰度通道：
 *     --channel stable   （默认）写入 <prefix>/pack-manifest.json
 *     --channel preview  仅写入 <prefix>/pack-manifest-preview.json（真机先验，不波及全量）
 *     --promote-preview  零重构秒切：校验线上 pack-manifest-preview.json 并原子晋升为 pack-manifest.json
 *     --dry-run          只演练清单与差异统计，不写入 R2
 * - 先拉取线上 manifest，对 size + sha256 一致的文件 0ms 跳过；
 * - 8 路并发上传变更文件，最后原子写入目标清单，确保客户端绝不会拉到半截清单。
 */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { bundleIdProblems, verifyManifestSignature } from './build-app-pack.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const DIST_DIR = path.join(ROOT, 'kernel', 'dist-pack');
const ACCOUNT_ID = process.env.CLOUDFLARE_ACCOUNT_ID || 'YOUR_CLOUDFLARE_ACCOUNT_ID';
const BUCKET = 'chadao-media';
const CONCURRENCY = 8;

const argv = process.argv.slice(2);
const arg = (k, d) => {
  const i = argv.indexOf(k);
  return i >= 0 ? argv[i + 1] : d;
};
const TRACK = (arg('--track', 'v2') || 'v2').trim().toLowerCase();
const UNLOCK_LEGACY_PACK = argv.includes('--unlock-legacy-pack');
const CHANNEL = (arg('--channel', 'stable') || 'stable').trim().toLowerCase();
const PROMOTE_PREVIEW = argv.includes('--promote-preview');
const DRY_RUN = argv.includes('--dry-run');

if (TRACK !== 'v2' && TRACK !== 'pack') {
  console.error(`❌ 无效 --track=${TRACK}，仅支持 v2 或 pack`);
  process.exit(2);
}
if (TRACK === 'pack' && !UNLOCK_LEGACY_PACK) {
  console.error(
    '❌ 拒绝写入：旧轨道 pack/ 已为已上架旧版 iOS/Android 永久冻结，严禁日常发布覆写（必须显式传递 --unlock-legacy-pack 才允许操作）。',
  );
  process.exit(2);
}
if (CHANNEL !== 'stable' && CHANNEL !== 'preview') {
  console.error(`❌ 无效 --channel=${CHANNEL}，仅支持 stable 或 preview`);
  process.exit(2);
}

const REMOTE_PREFIX = TRACK === 'v2' ? 'v2/pack' : 'pack';
const REMOTE_BASE = `https://cd.askbible.me/${REMOTE_PREFIX}`;

function resolveToken() {
  if (process.env.CLOUDFLARE_API_TOKEN) return process.env.CLOUDFLARE_API_TOKEN.trim();
  const tokenPath = path.join(os.homedir(), '.config', 'cloudflare', 'token');
  if (fs.existsSync(tokenPath)) {
    return fs.readFileSync(tokenPath, 'utf8').trim();
  }
  return '';
}

function contentTypeFor(relPath) {
  const ext = path.extname(relPath).toLowerCase();
  if (ext === '.html' || ext === '.htm') return 'text/html; charset=utf-8';
  if (ext === '.js' || ext === '.mjs') return 'application/javascript; charset=utf-8';
  if (ext === '.css') return 'text/css; charset=utf-8';
  if (ext === '.webmanifest') return 'application/manifest+json; charset=utf-8';
  if (ext === '.json') return 'application/json; charset=utf-8';
  if (ext === '.png') return 'image/png';
  if (ext === '.jpg' || ext === '.jpeg') return 'image/jpeg';
  if (ext === '.webp') return 'image/webp';
  if (ext === '.avif') return 'image/avif';
  if (ext === '.svg') return 'image/svg+xml';
  if (ext === '.woff2') return 'font/woff2';
  if (ext === '.ttf') return 'font/ttf';
  if (ext === '.otf') return 'font/otf';
  return 'application/octet-stream';
}

function cacheControlFor(relPath) {
  if (/^assets\/.*-[A-Za-z0-9_-]{8,}\.(?:js|css|woff2?|png|webp|avif|svg)$/.test(relPath)) {
    return 'public, max-age=31536000, immutable';
  }
  return 'no-cache';
}

async function fetchManifestDoc(filename) {
  try {
    const res = await fetch(`${REMOTE_BASE}/${filename}?t=${Date.now()}`, { cache: 'no-store' });
    if (!res.ok) return null;
    return await res.json();
  } catch {
    return null;
  }
}

async function fetchRemoteFilesMap(channel) {
  const stableDoc = await fetchManifestDoc('pack-manifest.json');
  const files = { ...(stableDoc?.files && typeof stableDoc.files === 'object' ? stableDoc.files : {}) };
  if (channel === 'preview') {
    const previewDoc = await fetchManifestDoc('pack-manifest-preview.json');
    if (previewDoc?.files && typeof previewDoc.files === 'object') {
      Object.assign(files, previewDoc.files);
    }
  }
  return files;
}

async function putR2Object(token, objectKey, buf, contentType, cacheControl = 'no-cache') {
  const url = `https://api.cloudflare.com/client/v4/accounts/${ACCOUNT_ID}/r2/buckets/${BUCKET}/objects/${objectKey}`;
  for (let pass = 1; pass <= 3; pass++) {
    try {
      const res = await fetch(url, {
        method: 'PUT',
        headers: {
          Authorization: `Bearer ${token}`,
          'Content-Type': contentType,
          'Cache-Control': cacheControl,
        },
        body: buf,
      });
      if (res.ok) return;
      if (pass === 3) {
        const body = await res.text().catch(() => '');
        throw new Error(`HTTP ${res.status} ${body.slice(0, 120)}`);
      }
    } catch (err) {
      if (pass === 3) throw err;
      await new Promise((r) => setTimeout(r, pass * 800));
    }
  }
}

// 上传 / 晋升前的最后一道：版本号必须是统一格式且与包内文件对得上，签名必须真能验过（体检 2026-12-23 P1-3）
function assertReleasableManifest(manifest, label) {
  const problems = bundleIdProblems(manifest?.bundleId, manifest?.files);
  if (problems.length) throw new Error(`${label}：${problems.join('；')}，禁止发布（请重新运行 npm run build:kernel）`);
  if (!verifyManifestSignature(manifest)) throw new Error(`${label}：签名验不过，禁止发布`);
}

async function promotePreview(token) {
  const doc = await fetchManifestDoc('pack-manifest-preview.json');
  if (
    !doc ||
    !doc.bundleId ||
    !doc.entry ||
    !doc.files ||
    !doc.files[doc.entry] ||
    !Number.isInteger(doc.shellProtocolVersion) ||
    doc.shellProtocolVersion < 1 ||
    typeof doc.signature !== 'string' ||
    !doc.signature.trim()
  ) {
    throw new Error('线上 pack-manifest-preview.json 不存在、缺少 shellProtocolVersion/signature 或格式无效，无法晋升为 stable');
  }
  assertReleasableManifest(doc, '线上 pack-manifest-preview.json');
  const entryUrl = `${REMOTE_BASE}/${doc.entry}`;
  const head = await fetch(entryUrl, { method: 'HEAD', cache: 'no-store' });
  if (!head.ok) {
    throw new Error(`预览入口文件抽检失败 (${entryUrl} -> HTTP ${head.status})`);
  }
  if (DRY_RUN) {
    console.log(
      `[dry-run] 拟将 ${REMOTE_PREFIX} preview bundleId=${doc.bundleId} (${Object.keys(doc.files).length} 文件) 晋升为 stable (pack-manifest.json)`,
    );
    return;
  }
  if (!token) {
    throw new Error('缺少 CLOUDFLARE_API_TOKEN，无法写入 R2');
  }
  const raw = Buffer.from(JSON.stringify(doc, null, 2) + '\n', 'utf8');
  await putR2Object(token, `${REMOTE_PREFIX}/pack-manifest.json`, raw, 'application/json; charset=utf-8', 'no-cache');
  console.log(`✅ 已将 ${REMOTE_PREFIX} preview (bundleId=${doc.bundleId}) 零重构秒切为全量 stable (pack-manifest.json)`);
}

async function main() {
  const token = resolveToken();
  if (PROMOTE_PREVIEW) {
    await promotePreview(token);
    return;
  }

  const manifestFilePath = path.join(DIST_DIR, 'pack-manifest.json');
  if (!fs.existsSync(manifestFilePath)) {
    throw new Error(`缺少 ${manifestFilePath}，请先运行 npm run build:kernel`);
  }
  const localManifestRaw = fs.readFileSync(manifestFilePath);
  const localManifest = JSON.parse(localManifestRaw.toString('utf8'));
  if (!Number.isInteger(localManifest?.shellProtocolVersion) || localManifest.shellProtocolVersion < 1) {
    throw new Error(`本地 pack-manifest.json 缺少有效的 shellProtocolVersion (${localManifest?.shellProtocolVersion})`);
  }
  if (!localManifest?.entry || !localManifest?.files?.[localManifest.entry]) {
    throw new Error('本地 pack-manifest.json 缺少入口文件登记，禁止上传');
  }
  if (!localManifest.files['shell-tabs.json']) {
    throw new Error('本地 pack-manifest.json 缺少 shell-tabs.json，禁止上传');
  }
  if (typeof localManifest.signature !== 'string' || !localManifest.signature.trim()) {
    throw new Error('本地 pack-manifest.json 缺少 ECDSA 签名 signature，请重新运行 npm run build:kernel');
  }
  assertReleasableManifest(localManifest, '本地 pack-manifest.json');

  const localFiles = localManifest.files || {};
  const remoteFiles = await fetchRemoteFilesMap(CHANNEL);

  const toUpload = [];
  let skipped = 0;
  for (const [rel, meta] of Object.entries(localFiles)) {
    const r = remoteFiles[rel];
    if (r && r.size === meta.size && r.sha256 === meta.sha256) {
      skipped += 1;
    } else {
      toUpload.push(rel);
    }
  }

  const manifestName = CHANNEL === 'preview' ? 'pack-manifest-preview.json' : 'pack-manifest.json';
  if (DRY_RUN) {
    console.log(
      `[dry-run] track=${REMOTE_PREFIX} channel=${CHANNEL} bundleId=${localManifest.bundleId}：拟上传 ${toUpload.length} 个文件，复用跳过 ${skipped} 个文件，目标清单 ${REMOTE_PREFIX}/${manifestName}`,
    );
    return;
  }

  if (!token) {
    throw new Error('未检测到 CLOUDFLARE_API_TOKEN 或 ~/.config/cloudflare/token，无法上传 R2');
  }

  let idx = 0;
  const workers = Array.from({ length: Math.min(CONCURRENCY, Math.max(1, toUpload.length)) }, async () => {
    while (idx < toUpload.length) {
      const rel = toUpload[idx++];
      const buf = fs.readFileSync(path.join(DIST_DIR, rel));
      await putR2Object(token, `${REMOTE_PREFIX}/${rel}`, buf, contentTypeFor(rel), cacheControlFor(rel));
    }
  });
  await Promise.all(workers);

  await putR2Object(token, `${REMOTE_PREFIX}/${manifestName}`, localManifestRaw, 'application/json; charset=utf-8', 'no-cache');
  console.log(
    `✅ 已发布 ${REMOTE_PREFIX}/${manifestName} (bundleId=${localManifest.bundleId}, 上传=${toUpload.length}, 复用=${skipped})`,
  );
}

main().catch((err) => {
  console.error(`❌ [upload-app-pack-r2] ${err instanceof Error ? err.message : err}`);
  process.exit(1);
});
