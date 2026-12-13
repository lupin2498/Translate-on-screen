#!/usr/bin/env python3
"""Tóm tắt kết quả kiểm thử từ log của xcodebuild.

Dùng: test_summary.py <test.log> [--require-tests]
In số test đạt/hỏng/bỏ qua và danh sách test hỏng kèm thông báo lỗi.
Với --require-tests: thoát mã 1 nếu không có test nào chạy hoặc có test hỏng.
"""
import re
import sys

CASE = re.compile(r"Test Case '-\[(\S+) (\S+)\]' (passed|failed|skipped) \(([\d.]+) seconds\)")
ERROR = re.compile(r"^(.*?):(\d+): error: -\[(\S+) (\S+)\] : (.*)$")


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    require = "--require-tests" in sys.argv[1:]
    if len(args) != 1:
        sys.exit(__doc__)
    results = {}
    errors = {}
    try:
        lines = open(args[0], encoding="utf-8", errors="replace").read().splitlines()
    except OSError as e:
        print(f"Không đọc được log kiểm thử: {e}")
        sys.exit(1 if require else 0)
    for line in lines:
        m = CASE.search(line)
        if m:
            results[(m.group(1), m.group(2))] = (m.group(3), float(m.group(4)))
            continue
        m = ERROR.match(line.strip())
        if m:
            where = f"{m.group(1).rsplit('/', 1)[-1]}:{m.group(2)}"
            errors.setdefault((m.group(3), m.group(4)), []).append(f"{where}: {m.group(5)}")
    by_class = {}
    for (cls, _), (status, _) in results.items():
        by_class.setdefault(cls, {"passed": 0, "failed": 0, "skipped": 0})[status] += 1
    total = len(results)
    passed = sum(1 for s, _ in results.values() if s == "passed")
    failed = sum(1 for s, _ in results.values() if s == "failed")
    skipped = sum(1 for s, _ in results.values() if s == "skipped")
    print(f"KIỂM THỬ: {total} test, {passed} đạt, {failed} hỏng, {skipped} bỏ qua")
    for cls in sorted(by_class):
        c = by_class[cls]
        print(f"  {cls}: {c['passed']} đạt, {c['failed']} hỏng, {c['skipped']} bỏ qua")
    if skipped:
        print("Test bỏ qua:")
        for (cls, name), (status, _) in sorted(results.items()):
            if status == "skipped":
                print(f"  {cls}.{name}")
    if failed or errors:
        print("Test hỏng:")
        for (cls, name), (status, _) in sorted(results.items()):
            if status == "failed":
                print(f"  {cls}.{name}")
                for e in errors.get((cls, name), []):
                    print(f"      {e}")
    slow = sorted(((t, f"{c}.{n}") for (c, n), (_, t) in results.items()), reverse=True)[:5]
    if slow:
        print("Chậm nhất: " + "; ".join(f"{name} {t:.1f}s" for t, name in slow))
    if require and (total == 0 or failed > 0):
        sys.exit(1)


if __name__ == "__main__":
    main()
