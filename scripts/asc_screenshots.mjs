// 把截图传到 App Store Connect：node scripts/asc_screenshots.mjs <locId> <displayType> <file...>
// 流程是苹果规定的四步：建 set → 建 screenshot（拿到分片上传指令）→ 按分片 PUT → 标记 uploaded
import fs from "node:fs";
import crypto from "node:crypto";
import { asc, token } from "./asc.mjs";

const [locId, displayType, ...files] = process.argv.slice(2);

async function setFor(type) {
  const list = await asc("GET", `/v1/appStoreVersionLocalizations/${locId}/appScreenshotSets`);
  const found = list.json?.data?.find((s) => s.attributes.screenshotDisplayType === type);
  if (found) return found.id;
  const made = await asc("POST", "/v1/appScreenshotSets", {
    data: {
      type: "appScreenshotSets",
      attributes: { screenshotDisplayType: type },
      relationships: { appStoreVersionLocalization: { data: { type: "appStoreVersionLocalizations", id: locId } } },
    },
  });
  if (made.status !== 201) throw new Error("建 set 失败 " + made.status + " " + made.text.slice(0, 300));
  return made.json.data.id;
}

async function upload(setId, file) {
  const buf = fs.readFileSync(file);
  const name = file.split("/").pop();
  const made = await asc("POST", "/v1/appScreenshots", {
    data: {
      type: "appScreenshots",
      attributes: { fileSize: buf.length, fileName: name },
      relationships: { appScreenshotSet: { data: { type: "appScreenshotSets", id: setId } } },
    },
  });
  if (made.status !== 201) throw new Error("建 screenshot 失败 " + made.status + " " + made.text.slice(0, 300));
  const id = made.json.data.id;
  for (const op of made.json.data.attributes.uploadOperations) {
    const part = buf.subarray(op.offset, op.offset + op.length);
    const headers = Object.fromEntries((op.requestHeaders || []).map((h) => [h.name, h.value]));
    const res = await fetch(op.url, { method: op.method, headers, body: part });
    if (!res.ok) throw new Error("分片上传失败 " + res.status);
  }
  const md5 = crypto.createHash("md5").update(buf).digest("hex");
  const done = await asc("PATCH", `/v1/appScreenshots/${id}`, {
    data: { type: "appScreenshots", id, attributes: { uploaded: true, sourceFileChecksum: md5 } },
  });
  if (done.status !== 200) throw new Error("标记失败 " + done.status + " " + done.text.slice(0, 200));
  return name;
}

const setId = await setFor(displayType);
for (const f of files) console.log("已传", await upload(setId, f));
