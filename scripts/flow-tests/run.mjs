#!/usr/bin/env node
// 用户流程剧本：像真人一样点按钮，查「点一串之后状态不对」的 bug。公用库 ~/bin/flow-test-lib.mjs；本项目只写 flows/*.mjs。
// 说明 docs/verification/flow-tests.md。用法：node scripts/flow-tests/run.mjs --base http://127.0.0.1:4290 [--only id,id] [--json]
// 本机没有地址时用 `npm run test:flows`（自带起服务）。
import { homedir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
const lib = await import(pathToFileURL(join(homedir(), 'bin/flow-test-lib.mjs')).href);
await lib.runFlowTests({ flowsDir: join(HERE, 'flows') });
