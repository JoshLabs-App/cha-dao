#!/usr/bin/env python3
"""对谈稿 → 整集音频。用法：python3 scripts/build_dialogue_audio.py <对谈稿.md>

流程：解析 [角色] 行 → 生成 TTS 任务 JSONL → 调 local-tts 技能的 tts-qwen3 批量合成
      → 按停顿规则 ffmpeg 拼接成整集 m4a。
角色音色与停顿规则见 templates/对谈脚本模板.md。逐行音频落在 <稿子目录>/lines/，拼完可删。
"""
import json, os, re, subprocess, sys
import numpy as np

SR = 24000

# 引擎：微软 edge-tts（联网、免费、不需要 key）。Qwen3 本机版试过，约 2% 的行会念一半就停，
# 见 docs/HANDOFF.md；微软这套稳，且中文语气更自然。
# 音色按基频拉开：Yunyang 101 / Yunxi 151 / Xiaoxiao(降调) 188 / Xiaoyi 281 Hz
ROLES = {
  # 角色:   (voice,                    rate,   pitch)
  "程程":   ("zh-CN-XiaoyiNeural",     "+0%",  "+0Hz"),   # 主持，明亮
  "梁老师": ("zh-CN-YunyangNeural",    "-8%",  "-20Hz"),  # 释经，沉稳（微软标注 Professional/Reliable）
  "阿凯":   ("zh-CN-YunxiNeural",      "+8%",  "+0Hz"),   # 提问，年轻快
  "慧姐":   ("zh-CN-XiaoxiaoNeural",   "-13%", "-30Hz"),  # 牧养，温缓（微软标注 Warm）
  "小雨":   ("zh-CN-XiaoyiNeural",     "-5%",  "+15Hz"),  # 机动·慕道友
}
PAUSE_SAME, PAUSE_SWITCH, PAUSE_SECTION = 0.25, 0.50, 0.90

def parse(path):
    """→ [(role, text, 本行前该插多长静音)]"""
    out, prev, section_break, extra = [], None, False, []
    for raw in open(path):
        line = raw.rstrip("\n")
        if line.startswith("## ") or line.strip() == "---":
            section_break = True; continue
        m = re.match(r"\[(.+?)\]\s*(.+)", line)
        if not m: continue
        role, text = m.group(1), m.group(2)
        if role not in ROLES: sys.exit(f"未登记的角色：{role}")
        text = re.sub(r"\*\*(.+?)\*\*", r"\1", text)          # 去掉强调号，TTS 会念出来
        text = text.replace("——", "，").replace("「", "").replace("」", "")
        gap = PAUSE_SECTION if section_break else (PAUSE_SAME if role == prev else PAUSE_SWITCH)
        # 纯省略号的行是「沉默一下」，不是台词：没有可念的字，TTS 接口会直接报错。
        # 把它折成下一行前面的停顿。
        if not re.search(r"[\u4e00-\u9fff0-9A-Za-z]", text):
            pending_extra = 0.8
            if out: out[-1] = (out[-1][0], out[-1][1], out[-1][2])
            extra.append(pending_extra); section_break = False; continue
        if extra:
            gap += sum(extra); extra.clear()
        out.append((role, text, gap)); prev, section_break = role, False
    return out

def main():
    src = sys.argv[1]
    base = os.path.dirname(src)
    lines_dir = os.path.join(base, "lines")
    os.makedirs(lines_dir, exist_ok=True)
    items = parse(src)
    jsonl = os.path.join(lines_dir, "_jobs.jsonl")
    with open(jsonl, "w") as f:
        for i, (role, text, _) in enumerate(items):
            voice, tempo, instruct = ROLES[role]
            f.write(json.dumps({"text": text, "voice": voice, "instruct": instruct,
                "lang": "chinese", "tempo": tempo, "temperature": 0.4,
                "out": f"{i:03d}-{role}.mp3"}, ensure_ascii=False) + "\n")
    print(f"{len(items)} 行，开始合成（microsoft edge-tts）")
    synth(items, lines_dir)
    check_lines(items, lines_dir)
    concat(src, items, lines_dir)


def dur(f):
    r = subprocess.run(["ffprobe","-v","error","-show_entries","format=duration",
                        "-of","csv=p=0",f], capture_output=True, text=True).stdout.strip()
    return float(r) if r else 0.0

SEC_PER_CHAR = 0.225   # 中文正常语速，用来估「这条到底念了多少字」

def check_lines(items, lines_dir):
    """核一遍有没有念漏。微软 edge-tts 不像 Qwen3 会念一半就停（见 docs/HANDOFF.md），
    但换了引擎也别省这道关——按「时长 ÷ 字数」估算念了多少字，明显偏短就报出来。"""
    bad = []
    for i, (role, text, _) in enumerate(items):
        f = os.path.join(lines_dir, f"{i:03d}-{role}.mp3")
        spoken = len(re.sub(r"[，。：；？！、…\s]", "", text))
        if spoken >= 8 and dur(f) / SEC_PER_CHAR < spoken * 0.62:
            bad.append((os.path.basename(f), round(dur(f), 1), spoken, text[:26]))
    if bad:
        print(f"  ⚠️ {len(bad)} 条疑似念漏，需人工核对：")
        for b in bad: print("   ", b)
    else:
        print("  完整性检查：全部通过")


def synth(items, lines_dir, concurrency=8):
    """微软 edge-tts 批量合成。已存在的文件跳过，所以改稿后重跑只补改动的行。"""
    import asyncio, edge_tts
    todo = []
    for i, (role, text, _) in enumerate(items):
        out = os.path.join(lines_dir, f"{i:03d}-{role}.mp3")
        if not os.path.exists(out) or os.path.getsize(out) < 500:
            todo.append((out, role, text))
    if not todo:
        print("  全部已存在，跳过合成"); return
    print(f"  需合成 {len(todo)} 条")
    sem = asyncio.Semaphore(concurrency)
    async def one(out, role, text):
        voice, rate, pitch = ROLES[role]
        async with sem:
            for attempt in range(3):
                try:
                    tmp = out + f".{os.getpid()}.part"
                    await edge_tts.Communicate(text, voice, rate=rate, pitch=pitch).save(tmp)
                    if os.path.getsize(tmp) < 500: raise RuntimeError("空音频")
                    os.replace(tmp, out); return
                except Exception as e:
                    if attempt == 2: raise
                    await asyncio.sleep(1.5 * (attempt + 1))
    async def run():
        done = 0
        for batch in [todo[i:i+40] for i in range(0, len(todo), 40)]:
            await asyncio.gather(*(one(*x) for x in batch))
            done += len(batch); print(f"    {done}/{len(todo)}")
    asyncio.run(run())


def decode(path):
    """m4a → float32 单声道 24kHz。拼接必须在 PCM 层做：
    ffmpeg concat demuxer 会拿第一个文件的流参数套到后面所有文件上，
    PCM 静音和 AAC 台词混在一张清单里 → 开头杂音、后面没声。踩过，别改回去。"""
    raw = subprocess.run(["ffmpeg","-v","error","-i",path,"-f","f32le","-ac","1",
                          "-ar",str(SR),"-"], capture_output=True, check=True).stdout
    return np.frombuffer(raw, dtype=np.float32)


def concat(src, items, lines_dir):
    out = src.replace("-对谈稿.md", "-对谈.m4a")
    wav = out.replace(".m4a", ".wav")
    # 逐行按 RMS 归一：四个音色天生响度不同（实测慧姐比别人低约 7dB），
    # 不归一听起来会一段大一段小。只看有声部分，避免行尾静音把 RMS 拉低。
    TARGET = 0.09
    segs = [decode(os.path.join(lines_dir, f"{i:03d}-{role}.mp3"))
            for i, (role, _, _) in enumerate(items)]
    chunks = []
    for (role, _, gap), s in zip(items, segs):
        voiced = s[np.abs(s) > 0.01]
        rms = np.sqrt((voiced ** 2).mean()) if len(voiced) else 0
        if rms > 0: s = s * min(TARGET / rms, 4.0)
        chunks.append(np.zeros(int(SR * gap), dtype=np.float32))
        chunks.append(s)
    a = np.concatenate(chunks)
    peak = np.abs(a).max()
    if peak > 0: a = a * (0.89 / peak)
    from scipy.io import wavfile
    wavfile.write(wav, SR, a.astype(np.float32))
    subprocess.run(["ffmpeg","-y","-v","error","-i",wav,"-c:a","aac","-b:a","64k",out], check=True)
    os.remove(wav)
    d = len(a) / SR
    print(f"完成 → {out}  {int(d//60)}分{int(d%60)}秒  {os.path.getsize(out)//1024}KB  峰值 {peak:.2f}")


main()
