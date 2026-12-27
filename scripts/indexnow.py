#!/usr/bin/env python3
"""发布后通知 Bing 等搜索引擎（IndexNow 协议）：把 sitemap 里的网址一次推过去，几分钟内就会来抓。

用法（wrangler 发布之后跑）：python3 scripts/indexnow.py
Google 不收 IndexNow，它照旧读 Search Console 里提交的 sitemap。
钥匙不是密钥：协议要求它公开放在 /<KEY>.txt，build_site.py 每次出站都会写这个文件。
"""
import json, re, urllib.request

KEY = __import__("os").environ.get("INDEXNOW_KEY", "YOUR_INDEXNOW_KEY")
HOST = "cd.askbible.me"

if __name__ == "__main__":
    ua = {"User-Agent": "chadao-indexnow/1.0 (+https://cd.askbible.me/)"}   # 默认的 Python-urllib 会被 403
    xml = urllib.request.urlopen(urllib.request.Request(f"https://{HOST}/sitemap.xml", headers=ua)).read().decode()
    urls = re.findall(r"<loc>([^<]+)</loc>", xml)
    body = json.dumps({"host": HOST, "key": KEY, "keyLocation": f"https://{HOST}/{KEY}.txt", "urlList": urls[:10000]}).encode()
    req = urllib.request.Request("https://api.indexnow.org/indexnow", body, {"Content-Type": "application/json; charset=utf-8", **ua})
    with urllib.request.urlopen(req) as r:
        print(f"IndexNow：推了 {len(urls)} 个网址 → HTTP {r.status}")
