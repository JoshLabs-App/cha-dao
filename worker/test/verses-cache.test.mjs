// 版权译本代理的缓存规则（体检 2026-12-23 P1-2）：
// 只有「整段都取成功」的经文才进 30 天缓存；上游限流 / 报错 / 断网时取回来的残缺经文不缓存、不当成功返回。
// 跑法：npm run test:worker（Node 自带测试器，直接加载 worker/src/index.ts，不装依赖、不碰线上）。
import assert from 'node:assert/strict';
import { registerHooks } from 'node:module';
import { beforeEach, test } from 'node:test';

// worker 源码按打包器习惯写 `from "./mcp"`（不带后缀），这里补上 .ts 让 Node 能直接加载
registerHooks({
  resolve(specifier, context, nextResolve) {
    if (/^\.\.?\//.test(specifier) && !/\.[cm]?[jt]s$/.test(specifier)) {
      return nextResolve(`${specifier}.ts`, context);
    }
    return nextResolve(specifier, context);
  },
});

const THIRTY_DAYS = 60 * 60 * 24 * 30;
const realFetch = globalThis.fetch;

/** 假的边缘缓存：记下每一次写入 */
function installCache() {
  const store = new Map();
  const puts = [];
  globalThis.caches = {
    default: {
      async match(req) {
        const hit = store.get(typeof req === 'string' ? req : req.url);
        return hit ? hit.clone() : undefined;
      },
      async put(req, res) {
        const url = typeof req === 'string' ? req : req.url;
        puts.push({ url, cacheControl: res.headers.get('Cache-Control') });
        store.set(url, res.clone());
      },
    },
  };
  return { store, puts };
}

/** 假的 YouVersion：plan(节号, 第几次请求这一节) → 状态码 | 'throw' | 'badjson' | { text } */
function installUpstream(plan) {
  const calls = [];
  const seen = new Map();
  globalThis.fetch = async (input) => {
    const url = String(typeof input === 'string' ? input : input.url);
    const m = url.match(/passages\/[^.]+\.\d+\.(\d+)\?/);
    if (!m) throw new Error(`测试没料到的上游地址 ${url}`);
    const verse = Number(m[1]);
    const attempt = (seen.get(verse) || 0) + 1;
    seen.set(verse, attempt);
    calls.push(verse);
    const r = plan(verse, attempt);
    if (r === 'throw') throw new TypeError('fetch failed');
    if (r === 'badjson') return new Response('<html>upstream error</html>', { status: 200 });
    if (typeof r === 'number') return new Response(JSON.stringify({ message: 'x' }), { status: r });
    return new Response(JSON.stringify({ content: r?.text ?? `verse ${verse}` }), { status: 200 });
  };
  return { calls };
}

async function ask(query) {
  const { default: worker } = await import('../src/index.ts');
  const pending = [];
  const ctx = { waitUntil: (p) => pending.push(p), passThroughOnException() {} };
  const res = await worker.fetch(
    new Request(`https://chadao-bible.joshlabs.app/v1/verses?${query}`),
    { YVP_APP_KEY: 'test-key' },
    ctx,
  );
  await Promise.all(pending);
  const body = await res.clone().json();
  return { res, body };
}

let cache;
beforeEach(() => {
  cache = installCache();
  globalThis.fetch = realFetch;
});

test('中间一节被上游限流（429）：不当成功返回，也不进缓存；上游恢复后再取到完整的才缓存', async () => {
  let limited = true;
  installUpstream((v) => (v === 3 && limited ? 429 : { text: `v${v}` }));

  const bad = await ask('v=niv&book=JHN&ch=3&from=1&to=5');
  assert.notEqual(bad.res.status, 200, '残缺的一段不能当 200 返回（客户端会把它当成完整的一章）');
  assert.equal(bad.res.headers.get('Cache-Control'), 'no-store');
  assert.equal(cache.puts.length, 0, '残缺经文不许写进边缘缓存');

  limited = false;
  const good = await ask('v=niv&book=JHN&ch=3&from=1&to=5');
  assert.equal(good.res.status, 200);
  assert.deepEqual(good.body.verses, ['v1', 'v2', 'v3', 'v4', 'v5']);
  assert.equal(cache.puts.length, 1);
  assert.equal(cache.puts[0].cacheControl, `public, max-age=${THIRTY_DAYS}`);
});

test('末尾两节断网：不能被截成「这章只有 3 节」再缓存 30 天', async () => {
  installUpstream((v) => (v >= 4 ? 'throw' : { text: `v${v}` }));
  const { res } = await ask('v=niv&book=JHN&ch=3&from=1&to=5');
  assert.notEqual(res.status, 200);
  assert.equal(res.headers.get('Cache-Control'), 'no-store');
  assert.equal(cache.puts.length, 0);
});

test('上游 5xx、返回的不是 JSON：同样不缓存', async () => {
  installUpstream((v) => (v === 1 ? 503 : v === 2 ? 'badjson' : { text: `v${v}` }));
  const { res } = await ask('v=niv&book=JHN&ch=3&from=1&to=3');
  assert.notEqual(res.status, 200);
  assert.equal(cache.puts.length, 0);
});

test('临时失败重试一次就好了：返回完整经文并正常缓存 30 天', async () => {
  installUpstream((v, attempt) => (v === 2 && attempt === 1 ? 429 : { text: `v${v}` }));
  const { res, body } = await ask('v=niv&book=JHN&ch=3&from=1&to=4');
  assert.equal(res.status, 200);
  assert.deepEqual(body.verses, ['v1', 'v2', 'v3', 'v4']);
  assert.equal(cache.puts.length, 1);
  assert.equal(res.headers.get('Cache-Control'), `public, max-age=${THIRTY_DAYS}`);
});

test('整段都失败：重试有上限，一次请求打上游不超过 46 次（免费档上限 50）', async () => {
  const up = installUpstream(() => 500);
  const { res } = await ask('v=niv&book=PSA&ch=119&from=1&to=40');
  assert.notEqual(res.status, 200);
  assert.equal(cache.puts.length, 0);
  assert.ok(up.calls.length <= 46, `打了上游 ${up.calls.length} 次`);
});

test('老规矩不变：章末尾没有的节（404）截掉，完整的一段照常缓存', async () => {
  installUpstream((v) => (v > 3 ? 404 : { text: `v${v}` }));
  const { res, body } = await ask('v=niv&book=JHN&ch=3&from=1&to=5');
  assert.equal(res.status, 200);
  assert.deepEqual(body.verses, ['v1', 'v2', 'v3']);
  assert.equal(cache.puts.length, 1);
});

test('老规矩不变：译本本来就没有的中间节（404）留空占位，照常缓存', async () => {
  installUpstream((v) => (v === 2 ? 404 : { text: `v${v}` }));
  const { res, body } = await ask('v=niv&book=MAT&ch=17&from=1&to=3');
  assert.equal(res.status, 200);
  assert.deepEqual(body.verses, ['v1', '', 'v3']);
  assert.equal(cache.puts.length, 1);
});

test('老规矩不变：整段都没有（全 404）回 404，不缓存', async () => {
  installUpstream(() => 404);
  const { res } = await ask('v=niv&book=JHN&ch=3&from=41&to=45');
  assert.equal(res.status, 404);
  assert.equal(cache.puts.length, 0);
});

test('修复前已经缓存下来的旧条目（可能是残缺的）不再被读到', async () => {
  const oldKey = 'https://chadao-bible.joshlabs.app/v1/verses?v=niv&book=JHN&ch=3&from=1&to=3';
  cache.store.set(oldKey, new Response(JSON.stringify({ verses: ['v1', '', ''] }), { status: 200 }));
  installUpstream((v) => ({ text: `v${v}` }));
  const { res, body } = await ask('v=niv&book=JHN&ch=3&from=1&to=3');
  assert.equal(res.status, 200);
  assert.deepEqual(body.verses, ['v1', 'v2', 'v3']);
});
