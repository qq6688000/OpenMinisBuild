import gzip, io, pathlib, tarfile, sys

ROOT = pathlib.Path(__file__).resolve().parent
DIST = ROOT / "dist"
BUNDLE = "./var/jb/Library/PreferenceBundles/SpaceWallpaperPrefs.bundle/"
LOADER = "./var/jb/Library/PreferenceLoader/Preferences/SpaceWallpaperPrefs.plist"
DIRS = [
    "./var/jb",
    "./var/jb/Library",
    "./var/jb/Library/PreferenceBundles",
    "./var/jb/Library/PreferenceBundles/SpaceWallpaperPrefs.bundle",
    "./var/jb/Library/PreferenceLoader",
    "./var/jb/Library/PreferenceLoader/Preferences",
]


def gz_tar(items):
    raw = io.BytesIO()
    with tarfile.open(fileobj=raw, mode="w", format=tarfile.GNU_FORMAT) as t:
        for name, data, mode in items:
            x = tarfile.TarInfo(name)
            x.mode = mode
            x.uid = x.gid = 0
            x.uname = x.gname = "root"
            x.mtime = 0
            if data is None:
                x.type = tarfile.DIRTYPE
                x.size = 0
                t.addfile(x)
            else:
                x.size = len(data)
                t.addfile(x, io.BytesIO(data))
    return gzip.compress(raw.getvalue(), compresslevel=9, mtime=0)


def ar_member(name, data):
    assert len(name) <= 16
    head = name.encode().ljust(16) + b"0".ljust(12) + b"0".ljust(6) + b"0".ljust(6)
    head += b"100644".ljust(8) + str(len(data)).encode().ljust(10) + b"`\n"
    assert len(head) == 60, len(head)
    return head + data + (b"\n" if len(data) % 2 else b"")


def build(flavor, arch):
    exe = (DIST / "SpaceWallpaperPrefs").read_bytes()
    items = [(d, None, 0o755) for d in DIRS]
    items.append((BUNDLE + "SpaceWallpaperPrefs", exe, 0o755))
    for f in ("Info.plist", "Root.plist"):
        items.append((BUNDLE + f, (ROOT / "Resources" / f).read_bytes(), 0o644))
    items.append((LOADER, (ROOT / "Resources" / "SpaceWallpaperPrefs.plist").read_bytes(), 0o644))
    ver = "0.1.1" + ("+roothide1" if flavor == "roothide" else "")
    control = (
        "Package: org.minis.spacewallpaper\n"
        "Name: SpaceWallpaper\n"
        f"Version: {ver}\n"
        f"Architecture: {arch}\n"
        "Description: Depth-layer parallax wallpaper preview panel\n"
        "Maintainer: Minis\n"
        "Author: Minis\n"
        "Section: Tweaks\n"
        "Depends: preferenceloader\n"
    ).encode()
    c = gz_tar([("./control", control, 0o644)])
    d = gz_tar(items)
    out = b"!<arch>\n" + ar_member("debian-binary", b"2.0\n") + ar_member("control.tar.gz", c) + ar_member("data.tar.gz", d)
    path = DIST / f"SpaceWallpaper-{flavor}.deb"
    path.write_bytes(out)

    # 自检：ar 成员名、control 字段、payload 前缀与父目录、可执行位
    names, off = [], 8
    for _ in range(3):
        assert out[off + 58:off + 60] == b"`\n", out[off + 58:off + 60]
        names.append(out[off:off + 16].decode().strip())
        size = int(out[off + 48:off + 58].decode().strip())
        off += 60 + size + (size % 2)
    assert names == ["debian-binary", "control.tar.gz", "data.tar.gz"], names
    assert off == len(out), (off, len(out))
    with tarfile.open(fileobj=io.BytesIO(gzip.decompress(c)), mode="r:") as t:
        ctl = t.extractfile("./control").read().decode()
    assert f"Architecture: {arch}" in ctl and f"Version: {ver}" in ctl
    with tarfile.open(fileobj=io.BytesIO(gzip.decompress(d)), mode="r:") as t:
        got = {m.name: m for m in t.getmembers()}
        for d_ in DIRS:
            assert got[d_].isdir(), ("missing dir entry", d_)
        assert got[BUNDLE + "SpaceWallpaperPrefs"].mode & 0o111
        for n in got:
            assert n.startswith("./var/jb"), n
    print(f"{path} {len(out)} bytes ok, {len(DIRS)} dir entries")


if __name__ == "__main__":
    if len(sys.argv) > 1:
        DIST = pathlib.Path(sys.argv[1])
    build("rootless", "iphoneos-arm64")
    build("roothide", "iphoneos-arm64e")
