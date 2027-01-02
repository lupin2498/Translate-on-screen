#!/usr/bin/env python3
"""Chọn một iPhone Simulator có sẵn trên máy CI.

Lấy runtime iOS mới nhất mà Xcode đang chọn chạy được (không mới hơn SDK iphonesimulator),
ưu tiên máy iPhone "thường" (ví dụ "iPhone 16"). In UDID ra stdout, mô tả ra stderr.

Tuỳ chọn: `--ios 26` chỉ lấy runtime có phiên bản bắt đầu bằng 26 (bỏ giới hạn theo SDK).
Biến môi trường SIM_NAME="iPhone Duo": chỉ lấy máy mang đúng tên đó.
"""
import json
import os
import re
import subprocess
import sys


def version(text):
    return tuple(int(x) for x in re.findall(r"\d+", text))


def run(*cmd):
    return subprocess.run(cmd, capture_output=True, text=True, check=False).stdout.strip()


def main():
    want = None
    if "--ios" in sys.argv[1:-1]:
        want = version(sys.argv[sys.argv.index("--ios") + 1])
    sdk = version(run("xcrun", "--sdk", "iphonesimulator", "--show-sdk-version"))[:2]
    data = json.loads(run("xcrun", "simctl", "list", "devices", "available", "-j") or "{}")
    best = None
    for runtime, devices in data.get("devices", {}).items():
        m = re.search(r"SimRuntime\.iOS-([\d-]+)$", runtime)
        if not m:
            continue
        rv = version(m.group(1))
        if want is not None:
            if rv[:len(want)] != want:
                continue
        elif sdk and rv[:2] > sdk:
            continue
        for d in devices:
            name = d.get("name", "")
            if not d.get("isAvailable", True) or not name.startswith("iPhone"):
                continue
            # iPhone Duo dùng runtime riêng, thiếu ứng dụng Phím tắt: chỉ lấy khi được gọi đích danh
            if name != os.environ.get("SIM_NAME", name) or ("Duo" in name and "SIM_NAME" not in os.environ):
                continue
            if re.fullmatch(r"iPhone \d+", name):
                pref = 3
            elif "Pro Max" in name or "Plus" in name:
                pref = 1
            elif "SE" in name or "mini" in name:
                pref = 0
            else:
                pref = 2
            key = (rv, pref, name)
            if best is None or key > best[0]:
                best = (key, d["udid"], name, runtime)
    if best is None:
        sys.exit("Không tìm thấy iPhone Simulator nào dùng được")
    print(f"Simulator: {best[2]} [{best[3].rsplit('.', 1)[-1]}] {best[1]}", file=sys.stderr)
    print(best[1])


if __name__ == "__main__":
    main()
