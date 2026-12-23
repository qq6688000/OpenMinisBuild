#!/bin/bash
set -euo pipefail
mkdir -p dist
cc -std=c11 -Wall -Wextra -Werror check.c -o test-model -lm
./test-model | tee dist/check.txt
xcodebuild -version >> dist/check.txt
for arch in arm64 arm64e; do
    xcrun --sdk iphoneos clang -isysroot "$(xcrun --sdk iphoneos --show-sdk-path)" -arch "$arch" -miphoneos-version-min=16.0 -fblocks -fobjc-arc -O2 -Wall -Wextra -Wno-unused-parameter -Wno-deprecated-declarations -fvisibility=default -bundle -Wl,-undefined,dynamic_lookup -framework Foundation -framework UIKit -framework QuartzCore -lobjc Settings.m -o "$arch.bundlebin"
done
out=dist/FrostBoostPrefs
xcrun lipo -create arm64.bundlebin arm64e.bundlebin -output "$out"
codesign -f -s - --timestamp=none --identifier com.minis.frostboost.prefs "$out"
codesign --verify --strict --all-architectures "$out"
xcrun lipo -verify_arch arm64 arm64e "$out"
{ echo 'codesign --verify --strict --all-architectures PASS'; xcrun lipo -archs "$out"; xcrun otool -arch all -hv "$out"; xcrun otool -arch all -L "$out"; shasum -a 256 "$out" Settings.m FBModel.h check.c; } >> dist/check.txt
cat dist/check.txt
