#!/bin/bash
# 空间壁纸 0.1.1 修复版 — macOS 侧（Codemagic Xcode）
# 产物: code/dist/SpaceWallpaperPrefs  code/dist/SpaceWallpaper-{rootless,roothide}.deb  dist/check.txt
set -euo pipefail
mkdir -p dist code/dist

SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
SRC="code/SPWDepth.m code/SPWLayerRenderer.m code/SPWPreviewController.m code/SpaceWallpaperPrefs.m"

for arch in arm64 arm64e; do
    xcrun --sdk iphoneos clang \
        -isysroot "$SDK" -arch "$arch" -miphoneos-version-min=15.0 \
        -fobjc-arc -fblocks -O2 -Wall -Wextra -Wno-unused-parameter \
        -Wno-deprecated-declarations -fvisibility=default \
        -I code \
        -bundle -Wl,-undefined,dynamic_lookup \
        -framework UIKit -framework Foundation -framework QuartzCore \
        -framework CoreMotion -framework UniformTypeIdentifiers -lobjc \
        $SRC -o "code/dist/prefs.$arch"
done

xcrun lipo -create code/dist/prefs.arm64 code/dist/prefs.arm64e -output code/dist/SpaceWallpaperPrefs
rm -f code/dist/prefs.arm64 code/dist/prefs.arm64e
codesign -f -s - --timestamp=none --identifier org.minis.spacewallpaper.prefs code/dist/SpaceWallpaperPrefs
codesign --verify --strict --all-architectures code/dist/SpaceWallpaperPrefs

{
    echo '=== bundle executable ==='
    xcrun lipo -info code/dist/SpaceWallpaperPrefs
    xcrun lipo -archs code/dist/SpaceWallpaperPrefs
    xcrun otool -arch all -hv code/dist/SpaceWallpaperPrefs
    xcrun otool -arch all -L code/dist/SpaceWallpaperPrefs
    echo '=== forbidden selectors (must be 0) ==='
    echo -n 'becomeFirstResponder hits: '
    strings code/dist/SpaceWallpaperPrefs | grep -c -E 'becomeFirstResponder|resignFirstResponder|canBecomeFirstResponder' || true
    echo '=== package ==='
    python3 code/package.py
    shasum -a 256 code/dist/SpaceWallpaper-*.deb
} 2>&1 | tee dist/check.txt

echo '--- deb listing ---'
for f in code/dist/*.deb; do
    python3 - "$f" <<'PY' | tee -a dist/check.txt
import sys, tarfile, io, gzip
raw = open(sys.argv[1], 'rb').read()
assert raw[:8] == b'!<arch>\n'
off, members = 8, {}
while off < len(raw):
    name = raw[off:off+16].decode().strip()
    size = int(raw[off+48:off+58].decode().strip())
    members[name] = raw[off+60:off+60+size]
    off += 60 + size + (size % 2)
print(sys.argv[1], sorted(members))
for n in ('control.tar.gz', 'data.tar.gz'):
    with tarfile.open(fileobj=io.BytesIO(members[n]), mode='r:gz') as t:
        for m in t.getmembers():
            print(' ', n, m.name, oct(m.mode), m.size)
PY
done
echo BUILD_OK
