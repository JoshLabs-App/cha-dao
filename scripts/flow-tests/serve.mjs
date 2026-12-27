#!/usr/bin/env node
// 流程剧本用的本机静态服务：当前源码现建的 kernel 放在 /app/，其余（/data /bible 等）取 cd-site/public。
// 用法：node scripts/flow-tests/serve.mjs [--port 4290] [--dist <已建好的 kernel 目录>]   （没给 --dist 就现建到临时目录）
import http from 'node:http';
import { readFileSync, existsSync, statSync, mkdtempSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { join, dirname, extname, normalize } from 'node:path';
import { fileURLToPath } from 'node:url';
import { tmpdir } from 'node:os';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '../..');
const arg = (k, d) => { const i = process.argv.indexOf(k); return i >= 0 ? process.argv[i + 1] : d; };
const port = Number(arg('--port', 4290));
let dist = arg('--dist', '');
if (!dist) {
  dist = mkdtempSync(join(tmpdir(), 'chadao-flow-'));
  execFileSync('npx', ['vite', 'build', '--outDir', dist, '--emptyOutDir', '--logLevel', 'error'], { cwd: join(ROOT, 'kernel'), stdio: 'inherit' });
}
const SITE = join(ROOT, 'cd-site/public');
const MIME = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.css': 'text/css', '.json': 'application/json', '.webmanifest': 'application/json', '.svg': 'image/svg+xml', '.png': 'image/png', '.woff2': 'font/woff2', '.webp': 'image/webp' };
function resolve(url) {
  const p = decodeURIComponent(url.split('?')[0].split('#')[0]);
  const m = /^\/(?:app|web)(\/.*)?$/.exec(p);
  const base = m ? dist : SITE;
  let rel = normalize(m ? m[1] || '/' : p).replace(/^(\.\.[/\\])+/, '');
  let f = join(base, rel);
  if (existsSync(f) && statSync(f).isDirectory()) f = join(f, 'index.html');
  return existsSync(f) ? f : null;
}
// 本机没有生成好的站点数据（干净 worktree / 只发热更包）时，/data /bible 这类只读内容回源线上
const REMOTE = 'https://cd.askbible.me';
http.createServer(async (req, res) => {
  const f = resolve(req.url);
  if (!f) {
    if (req.method === 'GET' && /^\/(data|bible|bible-en|cuv)\//.test(req.url)) {
      try {
        const r = await fetch(REMOTE + req.url);
        res.writeHead(r.status, { 'content-type': r.headers.get('content-type') || 'application/json' });
        return res.end(Buffer.from(await r.arrayBuffer()));
      } catch { /* 落到 404 */ }
    }
    res.writeHead(404); return res.end('not found');
  }
  res.writeHead(200, { 'content-type': MIME[extname(f)] || 'application/octet-stream' });
  res.end(readFileSync(f));
}).listen(port, '127.0.0.1', () => console.log(`flow-serve http://127.0.0.1:${port}/app/`));
