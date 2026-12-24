#!/bin/bash
# FrostBoost 0.5.0 — macOS 侧（Codemagic Xcode 16.4）
# 产物: dist/FrostBoost.dylib  dist/FrostBoostPrefs  dist/check.txt
set -euo pipefail
mkdir -p dist

# 1) 先跑本地策略断言（同一份 FBPolicy.h，真机跑的就是被验证过的决策）
cc -std=c11 -Wall -Wextra -Werror code/check.c -o dist/test-policy -lm
dist/test-policy | tee dist/check.txt
xcodebuild -version >> dist/check.txt

SDK="$(xcrun --sdk iphoneos --show-sdk-path)"

# 2) 温控解除 tweak：动态库，双切片
for arch in arm64 arm64e; do
    xcrun --sdk iphoneos clang \
        -isysroot "$SDK" -arch "$arch" -miphoneos-version-min=16.0 \
        -fobjc-arc -fblocks -O2 -Wall -Wextra -Wno-unused-parameter \
        -Wno-deprecated-declarations -fvisibility=default \
        -dynamiclib -install_name @loader_path/.jbroot/Library/MobileSubstrate/DynamicLibraries/FrostBoost.dylib \
        -Wl,-undefined,dynamic_lookup \
        code/FrostBoost.m -o "dist/tweak.$arch"
done
xcrun lipo -create dist/tweak.arm64 dist/tweak.arm64e -output dist/FrostBoost.dylib
rm -f dist/tweak.arm64 dist/tweak.arm64e
codesign -f -s - --timestamp=none --identifier com.minis.frostboost dist/FrostBoost.dylib
codesign --verify --strict --all-architectures dist/FrostBoost.dylib

# 3) 设置面板：bundle 可执行，双切片，undefined dynamic_lookup
for arch in arm64 arm64e; do
    xcrun --sdk iphoneos clang \
        -isysroot "$SDK" -arch "$arch" -miphoneos-version-min=16.0 \
        -fobjc-arc -fblocks -O2 -Wall -Wextra -Wno-unused-parameter \
        -Wno-deprecated-declarations -fvisibility=default \
        -bundle -Wl,-undefined,dynamic_lookup \
        -framework Foundation -framework UIKit -framework QuartzCore -lobjc \
        code/Settings.m -o "dist/prefs.$arch"
done
xcrun lipo -create dist/prefs.arm64 dist/prefs.arm64e -output dist/FrostBoostPrefs
rm -f dist/prefs.arm64 dist/prefs.arm64e
codesign -f -s - --timestamp=none --identifier com.minis.frostboost.prefs dist/FrostBoostPrefs
codesign --verify --strict --all-architectures dist/FrostBoostPrefs

# 3b) 显式记录验签结果（package.py 也会独立验证 LC_CODE_SIGNATURE）
echo 'codesign --verify --strict --all-architectures PASS' >> dist/check.txt

# 4) 汇总检查
{
    echo '=== tweak ==='
    xcrun lipo -info dist/FrostBoost.dylib
    xcrun lipo -archs dist/FrostBoost.dylib
    xcrun otool -arch all -hv dist/FrostBoost.dylib
    xcrun otool -arch all -L dist/FrostBoost.dylib
    echo '=== prefs ==='
    xcrun lipo -info dist/FrostBoostPrefs
    xcrun lipo -archs dist/FrostBoostPrefs
    xcrun otool -arch all -hv dist/FrostBoostPrefs
    xcrun otool -arch all -L dist/FrostBoostPrefs
    echo '=== strings (hooks) ==='
    strings dist/FrostBoost.dylib | grep -E 'CommonProduct|MitigationController|HidSensors|nominal|setCPUPowerCeiling|setThermalState|handleTemperatureEvent' | sort -u
    echo '=== checksums ==='
    shasum -a 256 dist/FrostBoost.dylib dist/FrostBoostPrefs
    echo '=== source checksums ==='
    shasum -a 256 code/FrostBoost.m code/Settings.m code/FBPolicy.h code/check.c
} >> dist/check.txt
cat dist/check.txt
