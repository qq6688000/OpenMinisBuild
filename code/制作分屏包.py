#!/usr/bin/env python3
# 双子分屏：云端打包脚本（macOS 上跑）
# 用法: python3 制作分屏包.py <dylib> <version> <out.deb>
import io, os, sys, tarfile, gzip, hashlib, time

dylib, version, out = sys.argv[1], sys.argv[2], sys.argv[3]

CONTROL = """Package: com.minis.twinsplit
Name: 双子分屏
Version: {v}
Architecture: iphoneos-arm64e
Description: 全新自研 iPhone 分屏：前台应用自动成为第一窗，从右侧边缘拉出应用栈，拖到上半屏或下半屏松手完成分屏。
Maintainer: Minis
Author: Minis
Section: Tweaks
Depends: mobilesubstrate (>= 0.9.7000) | ellekit, firmware (>= 16.0)
Installed-Size: 400
""".format(v=version)

PLIST = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Filter</key>
	<dict>
		<key>Bundles</key>
		<array>
			<string>com.apple.springboard</string>
		</array>
	</dict>
</dict>
</plist>
"""

POSTINST = """#!/bin/sh
echo '[双子分屏] 安装完成，请按需手动注销。'
exit 0
"""
POSTRM = """#!/bin/sh
exit 0
"""


def add_dir(t, name, mode=0o755):
    ti = tarfile.TarInfo(name)
    ti.type = tarfile.DIRTYPE
    ti.mode = mode
    ti.mtime = int(time.time())
    ti.uid = ti.gid = 0
    ti.uname = ti.gname = "root"
    t.addfile(ti)


def add_bytes(t, name, data, mode=0o644):
    ti = tarfile.TarInfo(name)
    ti.size = len(data)
    ti.mode = mode
    ti.mtime = int(time.time())
    ti.uid = ti.gid = 0
    ti.uname = ti.gname = "root"
    t.addfile(ti, io.BytesIO(data))


def tar_of(fn):
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w", format=tarfile.GNU_FORMAT) as t:
        fn(t)
    return buf.getvalue()


def gz(b):
    buf = io.BytesIO()
    with gzip.GzipFile(fileobj=buf, mode="wb", mtime=0) as f:
        f.write(b)
    return buf.getvalue()


def member(name, data):
    h = name.encode().ljust(16)
    h += b"0".ljust(12) + b"0".ljust(6) + b"0".ljust(6)
    h += b"100644".ljust(8) + str(len(data)).encode().ljust(10) + b"`\n"
    assert len(h) == 60
    return h + data + (b"\n" if len(data) % 2 else b"")


def ctl_fn(t):
    add_bytes(t, "./control", CONTROL.encode())
    add_bytes(t, "./postinst", POSTINST.encode(), 0o755)
    add_bytes(t, "./postrm", POSTRM.encode(), 0o755)


def data_fn(t):
    add_dir(t, "./Library/")
    add_dir(t, "./Library/MobileSubstrate/")
    add_dir(t, "./Library/MobileSubstrate/DynamicLibraries/")
    add_bytes(t, "./Library/MobileSubstrate/DynamicLibraries/TwinSplit.dylib",
              open(dylib, "rb").read())
    add_bytes(t, "./Library/MobileSubstrate/DynamicLibraries/TwinSplit.plist",
              PLIST.encode())


deb = b"!<arch>\n"
deb += member("debian-binary", b"2.0\n")
deb += member("control.tar.gz", gz(tar_of(ctl_fn)))
deb += member("data.tar.gz", gz(tar_of(data_fn)))
os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
open(out, "wb").write(deb)
print("输出:", out)
print("大小:", len(deb))
print("sha256:", hashlib.sha256(deb).hexdigest())
