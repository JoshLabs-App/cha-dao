#!/usr/bin/env python3
"""发安卓前运行：把版本号写成「V<修改次数> · <月-日 时:分>」。
修改次数 = git 提交数 + 1（含本次发布提交）。写入 android/app/build.gradle.kts 的 versionName 和 .android-deploy.json 的 version。
用法：python3 scripts/stamp_version.py && python3 ~/bin/deploy_android.py"""
import json, re, subprocess, datetime, pathlib
root = pathlib.Path(__file__).resolve().parent.parent
n = int(subprocess.check_output(["git", "rev-list", "--count", "HEAD"], cwd=root, text=True)) + 1
v = f"V{n} · {datetime.datetime.now():%m-%d %H:%M}"
g = root / "android/app/build.gradle.kts"
g.write_text(re.sub(r'(versionName\s*=\s*)"[^"]*"', lambda m: f'{m.group(1)}"{v}"', g.read_text()))
j = root / ".android-deploy.json"
j.write_text(re.sub(r'("version"\s*:\s*)"[^"]*"', lambda m: f'{m.group(1)}"{v}"', j.read_text()))
print(v)
