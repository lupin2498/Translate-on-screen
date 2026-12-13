#!/usr/bin/env python3
"""Kiểm tra tĩnh bộ cài IPA (chưa ký) của bản iOS. Chạy được trên macOS lẫn Linux.

Dùng: verify_ipa.py <đường dẫn .ipa>
Thoát với mã khác 0 nếu có mục không đạt.
"""
import hashlib
import plistlib
import struct
import sys
import zipfile

LIMIT = 30 * 1024 * 1024
BUNDLE_ID = "com.dichmanhinh.screentranslator"
APP_DIR = "Payload/DichManHinh.app/"
CPU_ARM64 = 0x0100000C
PLATFORMS = {1: "macOS", 2: "iOS", 3: "tvOS", 4: "watchOS", 6: "Mac Catalyst", 7: "iOS Simulator"}

errors = []


def check(ok, message):
    print(("  đạt  " if ok else "  LỖI  ") + message)
    if not ok:
        errors.append(message)


def version(v):
    return f"{v >> 16}.{(v >> 8) & 0xFF}.{v & 0xFF}"


def macho_slices(data):
    """Các lát Mach-O trong file: [(offset, size)]; rỗng nếu không phải Mach-O."""
    if len(data) < 32:
        return []
    magic = struct.unpack_from(">I", data, 0)[0]
    if magic in (0xCAFEBABE, 0xCAFEBABF):
        count = struct.unpack_from(">I", data, 4)[0]
        if count > 16:  # file .class của Java cũng bắt đầu bằng CAFEBABE
            return []
        out = []
        for i in range(count):
            if magic == 0xCAFEBABE:
                _, _, off, size, _ = struct.unpack_from(">iIIII", data, 8 + i * 20)
            else:
                _, _, off, size, _, _ = struct.unpack_from(">iIQQII", data, 8 + i * 32)
            out.append((off, size))
        return out
    if struct.unpack_from("<I", data, 0)[0] in (0xFEEDFACF, 0xFEEDFACE):
        return [(0, len(data))]
    return []


def describe_slice(data, off):
    magic = struct.unpack_from("<I", data, off)[0]
    if magic != 0xFEEDFACF:
        return {"cpu": None, "platform": None, "minos": None, "filetype": None}
    cputype, _, filetype, ncmds, _, _, _ = struct.unpack_from("<iiIIIII", data, off + 4)
    info = {"cpu": cputype & 0xFFFFFFFF, "platform": None, "minos": None, "filetype": filetype}
    p = off + 32
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<II", data, p)
        if cmd == 0x32:  # LC_BUILD_VERSION
            platform, minos, _, _ = struct.unpack_from("<IIII", data, p + 8)
            info["platform"], info["minos"] = platform, version(minos)
        elif cmd == 0x25:  # LC_VERSION_MIN_IPHONEOS
            minos, _ = struct.unpack_from("<II", data, p + 8)
            info["platform"], info["minos"] = 2, version(minos)
        if size <= 0:
            break
        p += size
    return info


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    path = sys.argv[1]
    raw = open(path, "rb").read()
    print(f"IPA: {path}")
    print(f"  kích thước: {len(raw)} byte ({len(raw) / 1048576:.2f} MiB)")
    print(f"  sha256: {hashlib.sha256(raw).hexdigest()}")
    check(len(raw) < LIMIT, "kích thước dưới 30 MiB")

    try:
        zf = zipfile.ZipFile(path)
        bad = zf.testzip()
    except zipfile.BadZipFile as e:
        check(False, f"file zip hợp lệ ({e})")
        return finish()
    check(bad is None, "file zip hợp lệ, mọi mục đọc được")
    names = zf.namelist()
    check(all(n.startswith("Payload/") for n in names), "mọi mục nằm trong Payload/")
    apps = sorted({"/".join(n.split("/")[:2]) + "/" for n in names if n.count("/") >= 2 and n.split("/")[1].endswith(".app")})
    check(apps == [APP_DIR], f"đúng một ứng dụng {APP_DIR} (thấy: {apps})")
    if APP_DIR + "Info.plist" not in names:
        check(False, "có Info.plist")
        return finish()

    info = plistlib.loads(zf.read(APP_DIR + "Info.plist"))
    print("Info.plist:")
    for key in ("CFBundleIdentifier", "CFBundleDisplayName", "CFBundleName", "CFBundleExecutable",
                "CFBundleShortVersionString", "CFBundleVersion", "MinimumOSVersion", "UIDeviceFamily",
                "CFBundleSupportedPlatforms", "DTPlatformName", "DTPlatformVersion", "DTXcode", "DTSDKName",
                "NSPhotoLibraryUsageDescription", "NSPhotoLibraryAddUsageDescription"):
        print(f"  {key} = {info.get(key)!r}")
    check(info.get("CFBundleIdentifier") == BUNDLE_ID, f"CFBundleIdentifier = {BUNDLE_ID}")
    check(info.get("CFBundleDisplayName") == "Dịch Màn Hình", "CFBundleDisplayName = Dịch Màn Hình")
    check(info.get("CFBundleShortVersionString") == "1.0", "CFBundleShortVersionString = 1.0")
    check(info.get("CFBundleVersion") == "1", "CFBundleVersion = 1")
    check(info.get("MinimumOSVersion") == "16.0", "MinimumOSVersion = 16.0")
    check(sorted(info.get("UIDeviceFamily", [])) == [1, 2], "UIDeviceFamily = iPhone + iPad")
    check(info.get("CFBundleSupportedPlatforms") == ["iPhoneOS"], "CFBundleSupportedPlatforms = iPhoneOS")
    check(bool(str(info.get("NSPhotoLibraryUsageDescription", "")).strip()), "có chuỗi xin quyền xem Thư viện ảnh")
    check(bool(str(info.get("NSPhotoLibraryAddUsageDescription", "")).strip()), "có chuỗi xin quyền thêm ảnh")

    exe = APP_DIR + str(info.get("CFBundleExecutable", ""))
    check(exe in names, f"có file thực thi {exe}")
    if exe in names:
        mode = (zf.getinfo(exe).external_attr >> 16) & 0o777
        check(mode & 0o111 != 0, f"file thực thi có quyền chạy (mode {oct(mode)})")

    print("Mach-O:")
    machos = 0
    for n in names:
        if n.endswith("/"):
            continue
        data = zf.read(n)
        slices = macho_slices(data)
        if not slices:
            continue
        machos += 1
        for off, _ in slices:
            d = describe_slice(data, off)
            platform = PLATFORMS.get(d["platform"], str(d["platform"]))
            print(f"  {n}: cpu={d['cpu']:#x} nền tảng={platform} minos={d['minos']} loại={d['filetype']}"
                  if d["cpu"] is not None else f"  {n}: không phải Mach-O 64-bit")
            check(d["cpu"] == CPU_ARM64, f"{n}: kiến trúc arm64")
            check(d["platform"] == 2, f"{n}: dựng cho iOS thiết bị thật (không phải Simulator)")
        check(len(slices) == 1, f"{n}: chỉ một kiến trúc")
    check(machos >= 1, "có ít nhất một file Mach-O")

    icons = info.get("CFBundleIcons", {}).get("CFBundlePrimaryIcon", {})
    check(bool(icons.get("CFBundleIconName") or icons.get("CFBundleIconFiles")), f"Info.plist khai báo biểu tượng ({icons})")
    check(APP_DIR + "Assets.car" in names, "có Assets.car")
    pngs = [n for n in names if n.startswith(APP_DIR + "AppIcon") and n.endswith(".png")]
    check(len(pngs) >= 1, f"có ảnh biểu tượng AppIcon*.png ({len(pngs)} file)")

    junk = [n for n in names if ".xctest" in n or "XCTest" in n or n.endswith((".jpg", ".jpeg")) or "Fixtures" in n]
    check(not junk, f"không lẫn file kiểm thử/ảnh mẫu ({junk[:5]})")
    signed = any("_CodeSignature/" in n for n in names)
    profile = APP_DIR + "embedded.mobileprovision" in names
    print(f"Chữ ký: {'có _CodeSignature' if signed else 'không có _CodeSignature'}; "
          f"{'có' if profile else 'không có'} embedded.mobileprovision (IPA chưa ký: cần ký lại khi cài)")

    print(f"Nội dung ({len(names)} mục):")
    for i in sorted(zf.infolist(), key=lambda i: i.filename):
        if not i.filename.endswith("/"):
            print(f"  {i.file_size:>9}  {i.filename}")
    return finish()


def finish():
    if errors:
        print(f"KẾT QUẢ: {len(errors)} mục KHÔNG đạt")
        sys.exit(1)
    print("KẾT QUẢ: IPA đạt mọi kiểm tra tĩnh")


if __name__ == "__main__":
    main()
