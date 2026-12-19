#!/usr/bin/env python3
"""从原始 Rootful 包制作 RootHide iPhone 最小验证包。"""
from __future__ import annotations
import argparse, hashlib, json, os, shutil, struct, subprocess, tempfile
from pathlib import Path

版本 = "1.9.0-iphone-test1"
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
Depends: firmware (>= 15.0), mobilesubstrate | org.coolstar.libhooker | ellekit
Description: iPhone minimum validation build for MacStatusBar&Dock.
 This package only enables the base status bar core and Dock magnification.
""", encoding="utf-8")
    (control / "postinst").write_text("""#!/bin/sh
set -e
JB=/var/jb
mkdir -p "$JB/Library/MobileSubstrate/DynamicLibraries" "$JB/usr/lib/MacStatusBarAndDock"
chmod 755 "$JB/Library/MobileSubstrate/DynamicLibraries" "$JB/usr/lib/MacStatusBarAndDock" 2>/dev/null || true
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
