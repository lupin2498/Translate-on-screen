#!/usr/bin/env python3
"""Lấy tên tiếng Việt chính thức của tác vụ Phím tắt và mục Trợ năng từ bộ chạy iOS Simulator.

Dùng: vi_strings.py <RuntimeRoot> <thư mục ra>   → strings-vi-<n>.tsv (tiếng Anh, tiếng Việt, khoá, tệp)
"""
import os
import plistlib
import re
import sys

ROOT, OUT = sys.argv[1], sys.argv[2]
NAMES = re.compile(r"(WorkflowKit|WorkflowEditor|WorkflowUI|ActionKit|Shortcuts|AccessibilitySettings|AccessibilityUtilities|BackTap|ActionButton)", re.I)
rows = {}


def add(where, en, vi):
    for key, v in (vi or {}).items():
        e = (en or {}).get(key, key)
        if isinstance(v, str) and isinstance(e, str) and e != v:
            rows.setdefault((e, v), (key, where))


for base in ("System/Library/PrivateFrameworks", "System/Library/PreferenceBundles", "Applications"):
    top = os.path.join(ROOT, base)
    for entry in sorted(os.listdir(top)) if os.path.isdir(top) else []:
        if not NAMES.search(entry):
            continue
        for folder, _, files in os.walk(os.path.join(top, entry)):
            for name in files:
                path = os.path.join(folder, name)
                try:
                    if name.endswith(".loctable"):
                        data = plistlib.load(open(path, "rb"))
                        add(name, data.get("en") or data.get("Base"), data.get("vi"))
                    elif name.endswith(".strings") and os.path.basename(folder) == "vi.lproj":
                        en = {}
                        for lang in ("en.lproj", "Base.lproj"):
                            other = os.path.join(os.path.dirname(folder), lang, name)
                            if os.path.exists(other):
                                en = plistlib.load(open(other, "rb"))
                                break
                        add(entry + "/" + name, en, plistlib.load(open(path, "rb")))
                except Exception as error:  # noqa: BLE001 - tệp không đọc được thì bỏ qua, vẫn ghi lại
                    print("bỏ qua", name, type(error).__name__)

part, size, f = 0, 0, None
for (e, v), (key, where) in sorted(rows.items()):
    line = "\t".join(x.replace("\n", "⏎").replace("\t", " ") for x in (e[:400], v[:400], key[:60], where)) + "\n"
    n = len(line.encode())
    if f is None or size + n > 380_000:  # báo cáo CI chỉ giữ 400 kB mỗi tệp
        part, size = part + 1, 0
        f = open(os.path.join(OUT, f"strings-vi-{part}.tsv"), "w", encoding="utf-8")
    f.write(line)
    size += n
print("số chuỗi:", len(rows), "số tệp:", part)

# Định nghĩa tham số của các tác vụ cần dùng
for folder, _, files in os.walk(os.path.join(ROOT, "System/Library/PrivateFrameworks/WorkflowKit.framework")):
    for name in files:
        if not re.match(r"WFActions.*\.plist$", name):
            continue
        data = plistlib.load(open(os.path.join(folder, name), "rb"))
        print("định nghĩa:", name, len(data))
        keep = {k: v for k, v in data.items() if re.search(r"takescreenshot|image\.(resize|convert)|base64|\.openurl|showwebpage|gettext", k)}
        with open(os.path.join(OUT, "actions-" + name), "wb") as out:
            plistlib.dump(keep, out, fmt=plistlib.FMT_XML)
