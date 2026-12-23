#!/usr/bin/env python3
"""FrostBoost 交付门禁：面板类问题的硬检查，任何一条不过就 fail。"""
import plistlib, subprocess, sys, tempfile, os, glob

def sh(*a):
    return subprocess.run(a, check=True, capture_output=True, text=True).stdout

def main(deb):
    fails = []
    tmp = tempfile.mkdtemp()
    subprocess.run(["dpkg-deb", "-x", deb, tmp], check=True)
    subprocess.run(["dpkg-deb", "-e", deb, tmp + "/DEBIAN"], check=True)

    # 1. PreferenceLoader 里 bundle 指向的目录必须真实存在，且名字等于 <bundle>.bundle
    for p in glob.glob(tmp + "/Library/PreferenceLoader/Preferences/*.plist"):
        d = plistlib.load(open(p, "rb"))
        entry = d.get("entry", {})
        bid = entry.get("bundle")
        if not bid:
            continue
        want = f"{tmp}/Library/PreferenceBundles/{bid}.bundle"
        if not os.path.isdir(want):
            fails.append(f"bundle 目录缺失或命名不符：期望 {bid}.bundle，实际 {sorted(os.listdir(tmp + '/Library/PreferenceBundles'))}")
        else:
            exe = plistlib.load(open(want + "/Info.plist", "rb")).get("CFBundleExecutable")
            if not exe or not os.path.isfile(f"{want}/{exe}"):
                fails.append(f"{bid}.bundle 缺少可执行文件 {exe}")

    # 2. 必须带 postinst，且刷新 Preferences，否则新面板不会出现在设置列表
    post = tmp + "/DEBIAN/postinst"
    if not os.path.isfile(post):
        fails.append("缺少 DEBIAN/postinst：装完没人刷新 Preferences，面板不出现")
    elif "Preferences" not in open(post).read():
        fails.append("postinst 没有刷新 Preferences")

    # 3. 注入过滤器必须叫 <名>.plist，不能是 <名>.dylib.plist
    for p in glob.glob(tmp + "/Library/MobileSubstrate/DynamicLibraries/*.plist"):
        base = os.path.basename(p)
        if base.endswith(".dylib.plist"):
            fails.append(f"过滤器命名错误 {base}：MobileSubstrate 只读 <名>.plist")
    for d in glob.glob(tmp + "/Library/MobileSubstrate/DynamicLibraries/*.dylib"):
        f = d[: -len(".dylib")] + ".plist"
        if not os.path.isfile(f):
            fails.append(f"{os.path.basename(d)} 没有对应过滤器 {os.path.basename(f)}")

    print("DEB", deb)
    if fails:
        print("GATE FAIL")
        for f in fails:
            print(" -", f)
        return 1
    print("GATE PASS")
    return 0

if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
