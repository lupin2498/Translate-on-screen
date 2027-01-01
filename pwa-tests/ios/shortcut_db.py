#!/usr/bin/env python3
"""Cài một Phím tắt thẳng vào cơ sở dữ liệu của ứng dụng Phím tắt trên iPhone Simulator (chỉ để kiểm thử).

iPhone thật chỉ nhận tệp .shortcut đã ký bằng tài khoản iCloud nên người dùng tự tạo theo hướng dẫn;
bản cài ở đây gồm đúng những tác vụ đó.

Dùng: shortcut_db.py <Shortcuts.sqlite> <tên> <địa chỉ trang> [--image <link ảnh>] [--width N] [--quality 0…1] [--long <link văn bản>]
  --image: lấy ảnh từ link thay cho "Chụp ảnh màn hình" (khi Simulator không chụp được)
  --long:  chỉ thử "Mở URL" với một link dài đọc từ máy chủ
"""
import argparse
import plistlib
import re
import sqlite3
import time
import uuid

p = argparse.ArgumentParser()
p.add_argument("db")
p.add_argument("name")
p.add_argument("page")
p.add_argument("--image")
p.add_argument("--long")
p.add_argument("--width", type=int, default=828)
p.add_argument("--quality", type=float, default=0.5)
args = p.parse_args()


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


shot, small, jpeg, b64 = new_id(), new_id(), new_id(), new_id()
if args.long:
    actions = [action("downloadurl", UUID=shot, WFURL=args.long),
               action("openurl", WFInput=text("", shot, "Contents of URL"))]
else:
    first = (action("downloadurl", UUID=shot, WFURL=args.image), "Contents of URL") if args.image \
        else (action("takescreenshot", UUID=shot), "Screenshot")
    actions = [
        first[0],
        action("image.resize", UUID=small, WFImage=output(shot, first[1]), WFImageResizeKey="Size", WFImageResizeWidth=str(args.width)),
        action("image.convert", UUID=jpeg, WFInput=output(small, "Resized Image"), WFImageFormat="JPEG",
               WFImageCompressionQuality=args.quality, WFImagePreserveMetadata=False),
        action("base64encode", UUID=b64, WFInput=output(jpeg, "Converted Image"), WFEncodeMode="Encode", WFBase64LineBreakMode="None"),
        action("openurl", WFInput=text(args.page + "#", b64, "Base64 Encoded")),
    ]

con = sqlite3.connect(args.db)
# Các trigger của Core Data gọi hàm riêng, sqlite3 thường không có
for name in set(re.findall(r"NSCoreData\w+", " ".join(r[0] or "" for r in con.execute("select sql from sqlite_master")))):
    con.create_function(name, -1, lambda *_: None)
ent = {n: (e, m) for e, n, m in con.execute("select Z_ENT, Z_NAME, Z_MAX from Z_PRIMARYKEY")}
print({k: v for k, v in ent.items() if "hortcut" in k})


def insert(entity, **cols):
    e = ent[entity][0]
    pk = con.execute("select Z_MAX from Z_PRIMARYKEY where Z_ENT=?", (e,)).fetchone()[0] + 1
    table = "Z" + entity.upper()
    have = {r[1] for r in con.execute(f"pragma table_info({table})")}
    row = {"Z_PK": pk, "Z_ENT": e, "Z_OPT": 1, **{k: v for k, v in cols.items() if k in have}}
    con.execute(f"insert into {table} ({','.join(row)}) values ({','.join('?' * len(row))})", list(row.values()))
    con.execute("update Z_PRIMARYKEY set Z_MAX=? where Z_ENT=?", (pk, e))
    return pk


now = time.time() - 978307200
s = insert("Shortcut", ZACTIONCOUNT=len(actions), ZNAME=args.name, ZWORKFLOWID=new_id(), ZCREATIONDATE=now, ZMODIFICATIONDATE=now,
           ZTOMBSTONED=0, ZHIDDENFROMLIBRARYANDSYNC=0, ZHIDDENFROMWIDGET=0, ZDISABLEDONLOCKSCREEN=0, ZHASSHORTCUTINPUTVARIABLES=0,
           ZHASOUTPUTFALLBACK=0, ZRECEIVESONSCREENCONTENT=0, ZREMOTEQUARANTINESTATUSVALUE=0, ZRUNEVENTSCOUNT=0, ZTRIGGERCOUNT=0,
           ZLASTSYNCEDHASH=0, ZSYNCHASH=0, ZLASTSYNCEDENCRYPTEDSCHEMAVERSION=0, ZWANTEDENCRYPTEDSCHEMAVERSION=0,
           ZSHOULDAUTOUPDATEASSOCIATEDAPPBUNDLEIDENTIFIER=0, ZLASTMIGRATEDCLIENTVERSION="2605.0.5", ZMINIMUMCLIENTVERSION="900",
           ZLASTSAVEDONDEVICENAME="iPhone", ZACTIONSDESCRIPTION="",
           ZINPUTCLASSESDATA=plistlib.dumps([], fmt=plistlib.FMT_BINARY), ZOUTPUTCLASSESDATA=plistlib.dumps([], fmt=plistlib.FMT_BINARY),
           ZIMPORTQUESTIONSDATA=plistlib.dumps([], fmt=plistlib.FMT_BINARY))
a = insert("ShortcutActions", ZSHORTCUT=s, ZDATA=plistlib.dumps(actions, fmt=plistlib.FMT_BINARY))
i = insert("ShortcutIcon", ZWORKFLOW=s, ZBACKGROUNDCOLORVALUE=463140863, ZGLYPHNUMBER=59511)
con.execute("update ZSHORTCUT set ZACTIONS=?, ZICON=? where Z_PK=?", (a, i, s))
con.commit()
print("đã cài", args.name, "gồm", len(actions), "tác vụ")
con.execute("pragma wal_checkpoint(truncate)")
con.close()
