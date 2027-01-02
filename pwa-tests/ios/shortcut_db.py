#!/usr/bin/env python3
"""Sửa cơ sở dữ liệu của ứng dụng Phím tắt trên iPhone Simulator để có sẵn các Phím tắt thử (chỉ để kiểm thử).

iPhone thật chỉ nhận tệp .shortcut đã ký bằng tài khoản iCloud nên người dùng tự tạo theo hướng dẫn;
bản cài ở đây gồm đúng những tác vụ đó. Dòng dữ liệu được nhân từ một Phím tắt do chính ứng dụng tạo ra.

Dùng: shortcut_db.py <Shortcuts.sqlite> dump
      shortcut_db.py <Shortcuts.sqlite> add <tên> <địa chỉ trang> [--image tệp] [--chars N]
"""
import argparse
import base64
import plistlib
import re
import sqlite3
import uuid

p = argparse.ArgumentParser()
p.add_argument("db")
p.add_argument("op")
p.add_argument("name", nargs="?")
p.add_argument("page", nargs="?")
p.add_argument("--image", help="dùng ảnh này thay cho Chụp ảnh màn hình")
p.add_argument("--chars", type=int, help="chỉ thử Mở URL với link dài N ký tự")
p.add_argument("--ladder", help="thử nhiều độ dài trong một Phím tắt, ví dụ 500,3000,60000")
p.add_argument("--via", default="url", choices=["text", "url", "direct", "web", "content", "preview"],
               help="cách đưa link vào: Văn bản, tác vụ URL, gõ thẳng vào Mở URL; hoặc tác vụ cuối chọn nhầm: Hiển thị trang web, Hiển thị nội dung, Xem nhanh")
p.add_argument("--line-breaks", action="store_true", help="để nguyên Dấu xuống dòng mặc định (mỗi 76 ký tự)")
p.add_argument("--wait", type=int, default=0, help="chờ vài giây rồi mới chụp, để kịp mở màn hình mẫu")
p.add_argument("--row", type=int, help="điền vào phím tắt trống thứ N có sẵn thay vì thêm dòng mới: từ iOS 26, thư viện giữ danh sách riêng nên dòng thêm vào không hiện ra")
p.add_argument("--width", type=int, default=828)
p.add_argument("--quality", type=float, default=0.5)
args = p.parse_args()
con = sqlite3.connect(args.db)
con.row_factory = sqlite3.Row
for fn in set(re.findall(r"NSCoreData\w+", " ".join(r[0] or "" for r in con.execute("select sql from sqlite_master")))):
    con.create_function(fn, -1, lambda *_: None)

if args.op == "dump":
    for name, sql in con.execute("select name, sql from sqlite_master where type='table'"):
        print(name, sql)
    joins = [r[0] for r in con.execute("select name from sqlite_master where type='table' and name glob 'Z_[0-9]*'")]
    for table in ["Z_PRIMARYKEY", "ZSHORTCUT", "ZSHORTCUTACTIONS", "ZSHORTCUTICON", "ZLIBRARY", "ZCOLLECTION"] + joins:
        print("==", table)
        try:
            rows = con.execute(f"select * from {table}").fetchall()
        except sqlite3.OperationalError as e:
            print("  ", e)
            continue
        for r in rows:
            out = {}
            for k in r.keys():
                v = r[k]
                if isinstance(v, bytes):
                    try:
                        v = "plist:" + repr(plistlib.loads(v))[:300]
                    except Exception:  # noqa: BLE001
                        v = f"{len(v)} byte {v[:24].hex()}"
                if v is not None:
                    out[k] = v
            print("  ", out)
    raise SystemExit


def new_id():
    return str(uuid.uuid4()).upper()


def output(ref, name):
    return {"Value": {"OutputUUID": ref, "Type": "ActionOutput", "OutputName": name}, "WFSerializationType": "WFTextTokenAttachment"}


def text(before, ref, name):
    return {"Value": {"string": before + "\ufffc", "attachmentsByRange": {
        "{%d, 1}" % len(before): {"OutputUUID": ref, "Type": "ActionOutput", "OutputName": name}}},
        "WFSerializationType": "WFTextTokenString"}


def action(kind, **params):
    return {"WFWorkflowActionIdentifier": "is.workflow.actions." + kind, "WFWorkflowActionParameters": params}


def sample(n):
    """Chuỗi Base64 dài đúng n ký tự, giống dữ liệu ảnh thật."""
    raw = b"\xff\xd8\xff" + bytes((i * 7919 + i // 251) % 256 for i in range(n))
    return base64.b64encode(raw).decode()[:n]


def open_link(n, via):
    """Các tác vụ mở một link có n ký tự sau dấu #."""
    page, i, j = f"{args.page}?{via}={n}#", new_id(), new_id()
    if via == "text":
        return [action("gettext", UUID=i, WFTextActionText=page + sample(n)), action("openurl", WFInput=output(i, "Text"))]
    first = action("gettext", UUID=i, WFTextActionText=sample(n))
    if via == "direct":
        return [first, action("openurl", WFInput=text(page, i, "Text"))]
    link = action("url", UUID=j, WFURLActionURL=text(page, i, "Text"))
    if via == "web":
        return [first, link, action("showwebpage", WFURL=output(j, "URL"))]
    return [first, link, action("openurl", WFInput=output(j, "URL"))]


a, b, c, d, e, f = (new_id() for _ in range(6))
if args.ladder:
    actions = []
    for n in map(int, args.ladder.split(",")):
        actions += open_link(n, args.via) + [action("delay", WFDelayTime=3)]
elif args.chars:
    actions = [action("gettext", UUID=a, WFTextActionText=f"{args.page}?phimtat={args.chars}#" + "C" * args.chars),
               action("openurl", WFInput=output(a, "Text"))]
else:
    if args.image:
        actions = [action("gettext", UUID=e, WFTextActionText=base64.b64encode(open(args.image, "rb").read()).decode()),
                   action("base64encode", UUID=a, WFInput=output(e, "Text"), WFEncodeMode="Decode")]
        source = output(a, "Base64 Encoded")
    else:
        actions = ([action("delay", WFDelayTime=args.wait)] if args.wait else []) + [action("takescreenshot", UUID=a)]
        source = output(a, "Screenshot")
    actions += [
        action("image.resize", UUID=b, WFImage=source, WFImageResizeKey="Size", WFImageResizeWidth=str(args.width)),
        action("image.convert", UUID=c, WFInput=output(b, "Resized Image"), WFImageFormat="JPEG",
               WFImageCompressionQuality=args.quality, WFImagePreserveMetadata=False),
        action("base64encode", UUID=d, WFInput=output(c, "Converted Image"), WFEncodeMode="Encode",
               WFBase64LineBreakMode="Every 76 Characters" if args.line_breaks else "None"),
    ]
    if args.via == "direct":
        actions += [action("openurl", WFInput=text(args.page + "#", d, "Base64 Encoded"))]
    elif args.via == "text":
        actions += [action("gettext", UUID=f, WFTextActionText=text(args.page + "#", d, "Base64 Encoded")), action("openurl", WFInput=output(f, "Text"))]
    else:
        link = action("url", UUID=f, WFURLActionURL=text(args.page + "#", d, "Base64 Encoded"))
        wrong = {"web": action("showwebpage", WFURL=output(f, "URL")), "content": action("showresult", Text=text("", f, "URL")),
                 "preview": action("previewdocument", WFInput=output(f, "URL"))}
        actions += [link, wrong.get(args.via) or action("openurl", WFInput=output(f, "URL"))]


def clone(table, **change):
    """Nhân dòng mới nhất của bảng, chỉ đổi các cột được nêu."""
    row = con.execute(f"select * from {table} order by Z_PK desc limit 1").fetchone()
    cols = {k: row[k] for k in row.keys()}
    pk = con.execute("select Z_MAX from Z_PRIMARYKEY where Z_ENT=?", (cols["Z_ENT"],)).fetchone()[0] + 1
    cols.update(change, Z_PK=pk, Z_OPT=1)
    con.execute(f"insert into {table} ({','.join(cols)}) values ({','.join('?' * len(cols))})", list(cols.values()))
    con.execute("update Z_PRIMARYKEY set Z_MAX=? where Z_ENT=?", (pk, cols["Z_ENT"]))
    return pk


def join_like(old, new):
    """iOS 26: Phím tắt chỉ hiện ra khi có trong thư viện, tức là có dòng ở bảng nối nhiều-nhiều (Z_<số>SHORTCUTS…)."""
    for (t,) in con.execute("select name from sqlite_master where type='table' and name glob 'Z_[0-9]*'").fetchall():
        names = [r[1] for r in con.execute(f"pragma table_info({t})")]
        for col in [n for n in names if re.fullmatch(r"Z_\d+SHORTCUTS?\d*", n)]:
            for row in con.execute(f"select * from {t} where {col}=?", (old,)).fetchall():
                vals = [new if n == col else (row[n] or 0) + 1024 if n.startswith("Z_FOK") else row[n] for n in names]
                con.execute(f"insert or ignore into {t} ({','.join(names)}) values ({','.join('?' * len(names))})", vals)
                print("  nối", t, dict(zip(names, vals)))


if args.row:
    rows = [r[0] for r in con.execute("select Z_PK from ZSHORTCUT order by Z_PK")]
    if len(rows) < args.row:
        raise SystemExit(f"không có phím tắt thứ {args.row} để điền {args.name}")
    s = rows[args.row - 1]
    con.execute("update ZSHORTCUT set ZNAME=?, ZACTIONCOUNT=? where Z_PK=?", (args.name, len(actions), s))
    con.execute("update ZSHORTCUTACTIONS set ZDATA=? where ZSHORTCUT=?", (plistlib.dumps(actions, fmt=plistlib.FMT_BINARY), s))
    con.commit()
    print("đã điền", args.name, "gồm", len(actions), "tác vụ, dòng", s)
    raise SystemExit

old = con.execute("select max(Z_PK) from ZSHORTCUT").fetchone()[0]
s = clone("ZSHORTCUT", ZNAME=args.name, ZWORKFLOWID=new_id(), ZACTIONCOUNT=len(actions))
x = clone("ZSHORTCUTACTIONS", ZSHORTCUT=s, ZDATA=plistlib.dumps(actions, fmt=plistlib.FMT_BINARY))
i = clone("ZSHORTCUTICON", ZWORKFLOW=s)
con.execute("update ZSHORTCUT set ZACTIONS=?, ZICON=? where Z_PK=?", (x, i, s))
join_like(old, s)
con.commit()
print("đã thêm", args.name, "gồm", len(actions), "tác vụ, dòng", s)
