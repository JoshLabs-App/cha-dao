// cd.askbible.me/mcp 统一入口：
// - 浏览器访问 GET /mcp（Accept 含 text/html）→ 展示人类接入说明页 /mcp/index.html
// - MCP 客户端访问 GET / POST / OPTIONS /mcp → 透明代理至 chadao-bible Worker /mcp（保留鉴权与会话头）
const WORKER_MCP = 'https://chadao-bible.joshlabs.app/mcp';

const MCP_CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, HEAD, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type, Accept, Authorization, Mcp-Session-Id, Mcp-Protocol-Version',
};

export async function onRequest({ request, next }) {
  if (request.method === 'OPTIONS') {
    return new Response(null, { status: 204, headers: MCP_CORS });
  }
  const accept = request.headers.get('accept') || '';
  if ((request.method === 'GET' || request.method === 'HEAD') && !accept.includes('application/json') && !accept.includes('text/event-stream')) {
    return next();
  }
  const headers = new Headers();
  for (const name of ['content-type', 'accept', 'authorization', 'mcp-session-id', 'mcp-protocol-version']) {
    const v = request.headers.get(name);
    if (v) headers.set(name, v);
  }
  headers.set('user-agent', 'ChaDao-Pages-MCP/2.0');
  const init = { method: request.method, headers };
  if (request.method !== 'GET' && request.method !== 'HEAD' && request.method !== 'OPTIONS') {
    init.body = request.body;
  }
  const upstream = await fetch(WORKER_MCP, init);
  if (upstream.status === 403) {
    return new Response(null, {
      status: 307,
      headers: {
        ...MCP_CORS,
        Location: WORKER_MCP,
        'Access-Control-Expose-Headers': 'Location',
      },
    });
  }
  return upstream;
}
