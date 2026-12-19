#!/usr/bin/env python3
"""从原始 Rootful 包制作 RootHide iPhone 最小验证包。"""
from __future__ import annotations
import argparse, hashlib, json, os, plistlib, shutil, struct, subprocess, tempfile, zlib
from pathlib import Path

版本 = "1.9.0-iphone-test6"
包名 = "com.besiktasliseba.macstatusbaranddock.iphone.test"
补丁 = {
    "MacStatusBar.dylib": {"arm64e": (0x4C68, bytes.fromhex("1a008052"), bytes.fromhex("3a008052")),
                           "arm64": (0x5050, bytes.fromhex("1a008052"), bytes.fromhex("3a008052"))},
    "MacDock.dylib": {"arm64e": (0x5A84, bytes.fromhex("15008052"), bytes.fromhex("35008052")),
                      "arm64": (0x5D30, bytes.fromhex("15008052"), bytes.fromhex("35008052"))},
}
保留 = [
    "Library/MobileSubstrate/DynamicLibraries/MacStatusBar.dylib",
    "Library/MobileSubstrate/DynamicLibraries/MacStatusBar.plist",
    "Library/MobileSubstrate/DynamicLibraries/MacDock.dylib",
    "Library/MobileSubstrate/DynamicLibraries/MacDock.plist",
    "Library/PreferenceBundles/MacStatusBarPrefs.bundle",
    "Library/PreferenceBundles/DockMagnificationPrefs.bundle",
    "usr/lib/MacStatusBarAndDock/MacStatusBarCore.dylib",
    "usr/lib/MacStatusBarAndDock/DockMagnification.dylib",
    "usr/lib/MacStatusBarAndDock/zh-Hans.plist",
    "usr/lib/MacStatusBarAndDock/BuildInfo.txt",
]


def sh(*args: str, cwd: Path | None = None) -> None:
    print("+", " ".join(args))
    subprocess.run(args, cwd=cwd, check=True)


def thin_slices(data: bytearray):
    if struct.unpack_from(">I", data, 0)[0] != 0xCAFEBABE:
        yield "thin", 0, len(data), 0
        return
    n = struct.unpack_from(">I", data, 4)[0]
    for i in range(n):
        p = 8 + i * 20
        cpu, sub, off, size, align = struct.unpack_from(">iiIII", data, p)
        yield ("arm64e" if (sub & 0xFFFFFFFF) == 0x80000002 else "arm64"), off, size, sub


def mach_file_offset(blob: bytearray, address: int) -> int:
    if struct.unpack_from("<I", blob, 0)[0] != 0xFEEDFACF:
        raise ValueError("不是arm64 Mach-O切片")
    ncmds = struct.unpack_from("<I", blob, 16)[0]
    pos = 32
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<II", blob, pos)
        if cmd == 0x19:  # LC_SEGMENT_64
            vmaddr, vmsize, fileoff, filesize = struct.unpack_from("<QQQQ", blob, pos + 24)
            if vmaddr <= address < vmaddr + max(vmsize, filesize):
                off = fileoff + address - vmaddr
                if off + 4 <= len(blob):
                    return off
        pos += size
    raise ValueError(f"找不到地址 {address:#x} 的段映射")


def patch_fat(path: Path, rules: dict) -> list[dict]:
    data = bytearray(path.read_bytes())
    result = []
    for arch, off, size, _ in thin_slices(data):
        if arch not in rules:
            continue
        thin = bytearray(data[off:off + size])
        address, old, new = rules[arch]
        inner = mach_file_offset(thin, address)
        got = bytes(thin[inner:inner + 4])
        if got != old:
            raise RuntimeError(f"{path.name} {arch} {address:#x} 字节不匹配: {got.hex()} != {old.hex()}")
        thin[inner:inner + 4] = new
        data[off:off + size] = thin
        result.append({"文件": path.name, "架构": arch, "地址": hex(address), "文件偏移": hex(off + inner), "原字节": old.hex(), "新字节": new.hex()})
    if len(result) != 2:
        raise RuntimeError(f"{path} 没有完成两个架构切片补丁: {result}")
    path.write_bytes(data)
    return result


def 清除禁止选择器(path: Path) -> list[dict]:
    data = bytearray(path.read_bytes())
    replacements = {
        b"becomeFirstResponder": b"MSBDDisabledRespXXXX",
        b"resignFirstResponder": b"MSBDDisabledRespXXXX",
        b"canBecomeFirstResponder": b"MSBDDisabledResponderXX",
    }
    log = []
    for old, new in replacements.items():
        if len(old) != len(new):
            raise RuntimeError("选择器替换必须保持长度")
        count = data.count(old)
        if count:
            data[:] = data.replace(old, new)
            log.append({"文件": path.name, "旧选择器": old.decode(), "替换为": new.decode(), "次数": count})
    path.write_bytes(data)
    return log


def 写控制文件(control: Path) -> None:
    (control / "control").write_text(f"""Package: {包名}
Name: MacStatusBar&Dock iPhone Test
Version: {版本}
Architecture: iphoneos-arm64e
Maintainer: Local Test Build
Section: Tweaks
Priority: optional
Depends: firmware (>= 15.0), mobilesubstrate | org.coolstar.libhooker | ellekit, preferenceloader
Description: iPhone minimum validation build for MacStatusBar&Dock.
 This package only enables the base status bar core and Dock magnification.
""", encoding="utf-8")
    (control / "postinst").write_text("""#!/bin/sh
set -e
JB=/var/jb
mkdir -p "$JB/Library/MobileSubstrate/DynamicLibraries" "$JB/usr/lib/MacStatusBarAndDock"
chmod 755 "$JB/Library/MobileSubstrate/DynamicLibraries" "$JB/usr/lib/MacStatusBarAndDock" 2>/dev/null || true
chmod 755 "$JB/Library/PreferenceBundles/MacStatusBarPrefs.bundle/MacStatusBarPrefs" "$JB/Library/PreferenceBundles/DockMagnificationPrefs.bundle/DockMagnificationPrefs" "$JB/Library/MobileSubstrate/DynamicLibraries/MacStatusBar.dylib" "$JB/Library/MobileSubstrate/DynamicLibraries/MacDock.dylib" 2>/dev/null || true
exit 0
""", encoding="utf-8")
    (control / "prerm").write_text("""#!/bin/sh
exit 0
""", encoding="utf-8")
    (control / "postrm").write_text("""#!/bin/sh
exit 0
""", encoding="utf-8")
    for name in ("postinst", "prerm", "postrm"):
        (control / name).chmod(0o755)



def 写PNG图标(path: Path, size: int) -> None:
    raw = bytearray()
    for y in range(size):
        raw.append(0)
        for x in range(size):
            edge = min(x, y, size - 1 - x, size - 1 - y) < max(2, size // 30)
            dock = size * 3 // 5 <= y <= size * 4 // 5 and size // 5 <= x <= size * 4 // 5
            raw.extend((24, 108, 220, 255) if edge else ((245, 248, 255, 255) if dock else (55, 145, 240, 255)))
    def chunk(kind: bytes, payload: bytes) -> bytes:
        return struct.pack(">I", len(payload)) + kind + payload + struct.pack(">I", zlib.crc32(kind + payload) & 0xffffffff)
    png = b"\\x89PNG\\r\\n\\x1a\\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
    path.write_bytes(png)


def 写面板资源(stage: Path) -> None:
    pref = stage / "var/jb/Library/PreferenceLoader/Preferences"
    pref.mkdir(parents=True, exist_ok=True)
    entries = {
        "MacStatusBarPrefs.plist": ("MacStatusBarPrefs", "MSBRootListController", "Mac状态栏"),
        "DockMagnificationPrefs.plist": ("DockMagnificationPrefs", "DMRootListController", "程序坞放大"),
    }
    for filename, (bundle, detail, label) in entries.items():
        (pref / filename).write_text("""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>entry</key><dict><key>bundle</key><string>%s</string><key>cell</key><string>PSLinkCell</string><key>detail</key><string>%s</string><key>icon</key><string>icon.png</string><key>isController</key><true/><key>label</key><string>%s</string></dict></dict></plist>
""" % (bundle, detail, label), encoding="utf-8")
    for bundle in ("MacStatusBarPrefs.bundle", "DockMagnificationPrefs.bundle"):
        b = stage / "var/jb/Library/PreferenceBundles" / bundle
        for filename, size in (("icon.png", 60), ("icon@2x.png", 120), ("icon@3x.png", 180)):
            写PNG图标(b / filename, size)
        info = b / "Info.plist"
        obj = plistlib.loads(info.read_bytes())
        obj["CFBundleIconFile"] = "icon.png"
        obj["CFBundleIconFiles"] = ["icon.png", "icon@2x.png", "icon@3x.png"]
        info.write_bytes(plistlib.dumps(obj, fmt=plistlib.FMT_XML, sort_keys=False))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("输入包", type=Path)
    ap.add_argument("输出包", type=Path)
    ap.add_argument("--跳过签名", action="store_true")
    args = ap.parse_args()
    with tempfile.TemporaryDirectory(prefix="苹果状态栏测试包-") as td:
        root = Path(td); 原始 = root / "原始"; data = root / "data"; control = root / "control"; stage = root / "stage"
        原始.mkdir(); data.mkdir(); control.mkdir(); stage.mkdir()
        sh("dpkg-deb", "-x", str(args.输入包), str(data))
        for relative in 保留:
            src = data / relative
            if not src.exists():
                raise FileNotFoundError(src)
            dst = stage / "var/jb" / relative
            if src.is_dir(): shutil.copytree(src, dst)
            else:
                dst.parent.mkdir(parents=True, exist_ok=True); shutil.copy2(src, dst)
        写控制文件(control)
        shutil.copytree(control, stage / "DEBIAN")
        写面板资源(stage)
        # iPhone 移植：把状态栏核心强行注入 SpringBoard（原包只注入 iPad 的 pointeruid/dasd）
        (stage / "var/jb/Library/MobileSubstrate/DynamicLibraries/MacStatusBar.plist").write_text(
            '{ Filter = { Bundles = ( "com.apple.springboard", "com.apple.UIKit" ); Executables = ( "pointeruid", "dasd" ); }; }\n', encoding="utf-8")
        # 可选：只读探针（云构建先编译，再打进包）
        探针 = Path(__file__).resolve().parent / "probe.dylib"
        if 探针.exists():
            (stage / "var/jb/Library/MobileSubstrate/DynamicLibraries/probe.dylib").write_bytes(探针.read_bytes())
            (stage / "var/jb/Library/MobileSubstrate/DynamicLibraries/probe.plist").write_text(
                '{ Filter = { Bundles = ( "com.apple.springboard", "com.apple.Preferences" ); }; }\n', encoding="utf-8")
        patch_log = []
        dyn = stage / "var/jb/Library/MobileSubstrate/DynamicLibraries"
        for name, rules in 补丁.items():
            patch_log.extend(patch_fat(dyn / name, rules))
        for name in ("MacStatusBarCore.dylib", "DockMagnification.dylib"):
            patch_log.extend(清除禁止选择器(stage / "var/jb/usr/lib/MacStatusBarAndDock" / name))
        # 修改过的Mach-O必须在云端重签；本地只做结构预检时可显式跳过。
        if not args.跳过签名:
            if shutil.which("ldid") is None:
                raise RuntimeError("缺少ldid，云构建环境必须先安装它")
            for name in ("MacStatusBar.dylib", "MacDock.dylib", "MacStatusBarCore.dylib", "DockMagnification.dylib"):
                sign_path = dyn / name if name in ("MacStatusBar.dylib", "MacDock.dylib") else stage / "var/jb/usr/lib/MacStatusBarAndDock" / name
                sh("ldid", "-S", str(sign_path))
        (stage / "var/jb/苹果状态栏测试补丁记录.json").write_text(json.dumps({"版本": 版本, "补丁": patch_log, "范围": "仅基础状态栏核心与DockMagnification", "设备运行验证": False}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        args.输出包.parent.mkdir(parents=True, exist_ok=True)
        if args.输出包.exists(): args.输出包.unlink()
        sh("dpkg-deb", "--build", "--root-owner-group", str(stage), str(args.输出包))
        print(json.dumps({"包": str(args.输出包), "大小": args.输出包.stat().st_size, "SHA256": hashlib.sha256(args.输出包.read_bytes()).hexdigest(), "补丁": patch_log}, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
