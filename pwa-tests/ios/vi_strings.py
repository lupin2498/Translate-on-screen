#!/usr/bin/env python3
"""Lấy tên tiếng Việt chính thức của tác vụ Phím tắt và mục Trợ năng từ bộ chạy iOS Simulator.

Dùng: vi_strings.py <RuntimeRoot> <thư mục ra>
"""
import gzip
import json
import os
import plistlib
import re
import sys

ROOT, OUT = sys.argv[1], sys.argv[2]
NAMES = re.compile(r"(Workflow|Shortcuts|ActionKit|Accessib|AssistiveTouch|BackTap|VoiceShortcut|ActionButton|SystemAction)", re.I)
WANTED = [
    "Take Screenshot", "Resize Image", "Convert Image", "Base64 Encode", "Encode Media", "Open URLs", "Open URL", "URL", "Text",
    "Show Web Page", "Show Web View", "Combine Text", "Get Contents of URL", "Add Action", "Search Actions", "Search for apps and actions",
    "New Shortcut", "Done", "Width", "Height", "Auto Height", "Auto Width", "Quality", "Preserve Metadata", "Line Breaks", "None",
    "Every 64 Characters", "Every 76 Characters", "Encode", "Decode", "JPEG", "Select Variable", "Clear Variable", "Rename",
    "Base64 Encoded", "Resized Image", "Converted Image", "Screenshot", "Show When Run", "Allow Once", "Always Allow", "Don’t Allow", "Allow",
    "AssistiveTouch", "Custom Actions", "CUSTOM ACTIONS", "Single-Tap", "Single Tap", "Double-Tap", "Double Tap", "Long Press", "Triple Tap",
    "Back Tap", "Touch", "Accessibility", "Shortcuts", "Action Button", "Idle Opacity", "Customize Top Level Menu",
    "Extract Text from Image", "Stop and Output", "Advanced", "Privacy", "Details",
]
want = {w.lower() for w in WANTED}
rows = []


def add(where, table, en, vi):
    if not isinstance(vi, dict):
        return
    for key, v in vi.items():
        e = en.get(key, key) if isinstance(en, dict) else key
        if isinstance(v, str) and isinstance(e, str):
            rows.append((where, table, key, e, v))


for base in ("System/Library/PrivateFrameworks", "System/Library/Frameworks", "System/Library/PreferenceBundles",
             "System/Library/AccessibilityBundles", "System/Library/CoreServices", "Applications", "System/Library/ExtensionKit/Extensions"):
    top = os.path.join(ROOT, base)
    if not os.path.isdir(top):
        continue
    for entry in sorted(os.listdir(top)):
        if not NAMES.search(entry):
            continue
        for folder, _, files in os.walk(os.path.join(top, entry)):
            for name in files:
                path = os.path.join(folder, name)
                short = os.path.relpath(path, ROOT)
                try:
                    if name.endswith(".loctable"):
                        data = plistlib.load(open(path, "rb"))
                        add(short, name, data.get("en") or data.get("Base") or {}, data.get("vi") or {})
                    elif name.endswith((".strings", ".stringsdict")) and os.path.basename(folder) == "vi.lproj":
                        vi = plistlib.load(open(path, "rb"))
                        en = {}
                        for lang in ("en.lproj", "Base.lproj"):
                            other = os.path.join(os.path.dirname(folder), lang, name)
                            if os.path.exists(other):
                                en = plistlib.load(open(other, "rb"))
                                break
                        add(short, name, en, vi)
                except Exception as error:  # noqa: BLE001 - tệp không đọc được thì bỏ qua, vẫn ghi lại
                    print("bỏ qua", short, type(error).__name__)

print("tổng số chuỗi:", len(rows))
with gzip.open(os.path.join(OUT, "strings-vi.json.gz"), "wt", encoding="utf-8", compresslevel=9) as f:
    json.dump([r for r in rows if re.search(r"Workflow|Shortcut|ActionKit|AssistiveTouch|BackTap|Accessibility(Settings|UI|Shared)", r[0])], f,
              ensure_ascii=False, separators=(",", ":"))
with open(os.path.join(OUT, "strings-vi.txt"), "w", encoding="utf-8") as f:
    seen = set()
    for where, table, key, e, v in rows:
        if (e.strip().lower() in want or key.strip().lower() in want) and (e, v, table) not in seen:
            seen.add((e, v, table))
            f.write(f"{e}\t{v}\t{where}\t[{key[:80]}]\n")
print("đã ghi", len(seen), "mục cần tìm")
