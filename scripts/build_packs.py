#!/usr/bin/env python3
"""把经文 / 课件打成「内容包」，传到 R2，供 App 下载导入。

为什么要有内容包（2026-09-23 Josh 定）：
  1. App 本身是**通用研读工具**，内容不进二进制 —— 包从 ~40MB 降到几 MB；
  2. 内容由用户自己从网址下载导入。

包格式：**gzip 过的一个 JSON**（两端都好解：iOS 用 zlib，安卓用 GZIPInputStream）
    {"id": "...", "name": "...", "version": 1, "files": {"cuv/GEN.json": "<原文>", ...}}
导入时按 files 的键写进 Documents/content/，App 原来的按文件懒加载逻辑完全不用改。

用法：python3 scripts/build_packs.py [--upload]
"""
import gzip
import json
import hashlib
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, 'ios/ChaDao/Resources')
OUT = os.path.join(ROOT, 'build/packs')
BUCKET = 'chadao-media'
BASE_URL = f'https://{BUCKET}.joshlabs.app/packs'


def read(path: str) -> str:
    with open(path, encoding='utf-8') as f:
        return f.read()


def collect(patterns: list[tuple[str, str]]) -> dict[str, str]:
    """[(相对目录, 相对键前缀)] → {键: 内容}"""
    files: dict[str, str] = {}
    for rel, prefix in patterns:
        p = os.path.join(RES, rel)
        if os.path.isfile(p):
            files[prefix] = read(p)
        elif os.path.isdir(p):
            for name in sorted(os.listdir(p)):
                if name.endswith('.json'):
                    files[f'{prefix}/{name}'] = read(os.path.join(p, name))
    return files


def content_hash(files: dict[str, str]) -> str:
    """内容指纹。**内容改了它就变**，App 拿它和装着的那份比，不相等就提示「有更新」。

    不用递增的 version 号：那要人记得手动加，改一句参考答案忘记加号的事一定会发生。
    指纹是算出来的，改了就一定变。
    """
    h = hashlib.sha256()
    for k in sorted(files):
        h.update(k.encode()); h.update(b"\0")
        h.update(files[k].encode()); h.update(b"\0")
    return h.hexdigest()[:16]


def write_pack(pack_id: str, name: str, detail: str, files: dict[str, str]) -> dict:
    os.makedirs(OUT, exist_ok=True)
    body = json.dumps({'id': pack_id, 'name': name, 'version': 1,
                           'hash': content_hash(files), 'files': files},
                      ensure_ascii=False, separators=(',', ':')).encode('utf-8')
    path = os.path.join(OUT, f'{pack_id}.json.gz')
    with gzip.open(path, 'wb', compresslevel=9) as f:
        f.write(body)
    size = os.path.getsize(path)
    print(f'{pack_id:16} {name:12} {len(files):5} 个文件  {size/1024/1024:5.1f} MB')
    return {'id': pack_id, 'name': name, 'detail': detail, 'files': len(files),
            'bytes': size, 'version': 1, 'hash': content_hash(files), 'url': f'{BASE_URL}/{pack_id}.json.gz'}


def main() -> int:
    packs = []
    packs.append(write_pack(
        'text-zh', '和合本圣经', '中文正文与书目（67 卷）',
        collect([('cuv', 'cuv')])))
    packs.append(write_pack(
        'text-en', '英文对照 WEB', '英文经文对照、分段小标题、段落边界、朗读时间轴',
        collect([('web', 'web'), ('headings.json', 'headings.json'),
                 ('paragraphs.json', 'paragraphs.json'), ('timings.json', 'timings.json')])))
    packs.append(write_pack(
        'lessons', '查经课程', '逐章成课：分环节的问题与参考思路',
        collect([('lessons', 'lessons')])))
    packs.append(write_pack(
        'method', '查经方法论', '查经方法与带组要点',
        collect([('method', 'method')])))

    index = {'version': 1, 'packs': packs}
    idx_path = os.path.join(OUT, 'index.json')
    with open(idx_path, 'w', encoding='utf-8') as f:
        json.dump(index, f, ensure_ascii=False, indent=1)
    print(f'\n索引 → {idx_path}')

    if '--upload' in sys.argv:
        token = read(os.path.expanduser('~/.config/cloudflare/token')).strip()
        acct = 'YOUR_CLOUDFLARE_ACCOUNT_ID'
        for name in sorted(os.listdir(OUT)):
            path = os.path.join(OUT, name)
            ctype = 'application/json' if name.endswith('.json') else 'application/gzip'
            url = (f'https://api.cloudflare.com/client/v4/accounts/{acct}'
                   f'/r2/buckets/{BUCKET}/objects/packs/{name}')
            r = subprocess.run(['curl', '-s', '-X', 'PUT', url,
                                '-H', f'Authorization: Bearer {token}',
                                '-H', f'Content-Type: {ctype}',
                                '--data-binary', f'@{path}'], capture_output=True, text=True)
            ok = '"success":true' in r.stdout
            print(f'上传 {name}: {"ok" if ok else r.stdout[:120]}')
        print(f'\n索引地址：{BASE_URL}/index.json')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
