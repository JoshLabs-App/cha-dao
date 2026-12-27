// App Store Connect API 小工具：node scripts/asc.mjs <METHOD> <PATH> [jsonBody]
// 凭据在 ~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8（不进仓库）
import fs from "node:fs";
import crypto from "node:crypto";

const KEY_ID = process.env.ASC_API_KEY_ID;
const ISSUER = process.env.ASC_API_KEY_ISSUER_ID;
const KEY_PATH = process.env.ASC_API_KEY_PATH || `${process.env.HOME}/.appstoreconnect/private_keys/AuthKey_${KEY_ID}.p8`;

function b64url(s) { return Buffer.from(s).toString("base64url"); }
export function token() {
  const header = b64url(JSON.stringify({ alg: "ES256", kid: KEY_ID, typ: "JWT" }));
  const now = Math.floor(Date.now() / 1000);
  const payload = b64url(JSON.stringify({ iss: ISSUER, iat: now, exp: now + 1200, aud: "appstoreconnect-v1" }));
  const data = `${header}.${payload}`;
  const sig = crypto.createSign("SHA256").update(data).sign({ key: fs.readFileSync(KEY_PATH, "utf8"), dsaEncoding: "ieee-p1363" });
  return `${data}.${Buffer.from(sig).toString("base64url")}`;
}

export async function asc(method, path, body) {
  const res = await fetch(`https://api.appstoreconnect.apple.com${path}`, {
    method,
    headers: { Authorization: `Bearer ${token()}`, "Content-Type": "application/json" },
    body: body ? (typeof body === "string" ? body : JSON.stringify(body)) : undefined,
  });
  const text = await res.text();
  let json = null;
  try { json = JSON.parse(text); } catch {}
  return { status: res.status, json, text };
}

if (process.argv[1]?.endsWith("asc.mjs")) {   // 路径里有中文时 import.meta.url 对不上，直接看文件名
  const [method, path, body] = process.argv.slice(2);
  const r = await asc(method || "GET", path, body);
  console.log(r.status);
  console.log(r.json ? JSON.stringify(r.json, null, 1).slice(0, 5000) : r.text.slice(0, 2000));
}
