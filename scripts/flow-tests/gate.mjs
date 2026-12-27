#!/usr/bin/env node
// 发布门禁入口（npm run test:flows）：现建当前源码 → 起本机服务 → 跑全部流程剧本 → 收掉服务。没过 exit 1。
// 参数原样传给 run.mjs（如 --only td-error-retry）；--base <地址> 则直接测那个地址、不起服务（如线上）。
import { spawn, spawnSync } from 'node:child_process';
import { createServer } from 'node:net';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
const args = process.argv.slice(2);
if (args.includes('--base')) {
  process.exit(spawnSync('node', [join(HERE, 'run.mjs'), ...args], { stdio: 'inherit' }).status ?? 1);
}
const port = await new Promise((ok) => { const s = createServer().listen(0, '127.0.0.1', () => { const p = s.address().port; s.close(() => ok(p)); }); });
const srv = spawn('node', [join(HERE, 'serve.mjs'), '--port', String(port)], { stdio: ['ignore', 'pipe', 'inherit'] });
const stop = () => { try { srv.kill(); } catch { /* 已退出 */ } };
process.on('exit', stop);
await new Promise((ok, no) => {
  srv.stdout.on('data', (d) => { if (String(d).includes('flow-serve')) ok(); });
  srv.on('exit', (c) => no(new Error(`起服务失败（退出码 ${c}），多半是 kernel 现建没过`)));
}).catch((e) => { console.error(e.message); process.exit(1); });
const r = spawnSync('node', [join(HERE, 'run.mjs'), '--base', `http://127.0.0.1:${port}`, ...args], { stdio: 'inherit' });
stop();
process.exit(r.status ?? 1);
