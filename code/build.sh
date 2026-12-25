#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$PWD"; OUT="$ROOT/../artifacts"; WORK="$ROOT/.build"; rm -rf "$WORK"; mkdir -p "$OUT" "$WORK/payload/Library/MobileSubstrate/DynamicLibraries" "$WORK/payload/Library/PreferenceBundles/FrostBoostPrefs.bundle" "$WORK/payload/Library/PreferenceLoader/Preferences" "$WORK/control"
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
for arch in arm64 arm64e; do xcrun --sdk iphoneos clang -isysroot "$SDK" -arch "$arch" -miphoneos-version-min=16.0 -fobjc-arc -fblocks -O2 -dynamiclib -Wl,-undefined,dynamic_lookup -install_name @loader_path/.jbroot/Library/MobileSubstrate/DynamicLibraries/FrostBoost.dylib FrostBoost.m -o "$WORK/tweak.$arch"; xcrun --sdk iphoneos clang -isysroot "$SDK" -arch "$arch" -miphoneos-version-min=16.0 -fobjc-arc -fblocks -O2 -bundle -Wl,-undefined,dynamic_lookup -framework UIKit -framework Foundation -framework QuartzCore Settings.m -o "$WORK/prefs.$arch"; done
xcrun lipo -create "$WORK/tweak.arm64" "$WORK/tweak.arm64e" -output "$WORK/payload/Library/MobileSubstrate/DynamicLibraries/FrostBoost.dylib"
xcrun lipo -create "$WORK/prefs.arm64" "$WORK/prefs.arm64e" -output "$WORK/payload/Library/PreferenceBundles/FrostBoostPrefs.bundle/FrostBoostPrefs"
codesign -f -s - --timestamp=none "$WORK/payload/Library/MobileSubstrate/DynamicLibraries/FrostBoost.dylib"
codesign -f -s - --timestamp=none "$WORK/payload/Library/PreferenceBundles/FrostBoostPrefs.bundle/FrostBoostPrefs"
cp FrostBoost.plist "$WORK/payload/Library/MobileSubstrate/DynamicLibraries/FrostBoost.plist"
cp FrostBoostPrefs-Info.plist "$WORK/payload/Library/PreferenceBundles/FrostBoostPrefs.bundle/Info.plist"
cp PreferenceEntry.plist "$WORK/payload/Library/PreferenceLoader/Preferences/FrostBoostPrefs.plist"
mkdir -p "$WORK/control/DEBIAN"
printf 'Package: com.minis.frostboost\nName: FrostBoost 温控解除\nVersion: 1.0.0\nArchitecture: iphoneos-arm64e\nDescription: 全新温控解除插件，带设置面板总开关。\nMaintainer: Minis\nAuthor: Minis\nSection: Tweaks\nDepends: firmware (>= 16.0), firmware (<< 17.0), preferenceloader\n' > "$WORK/control/DEBIAN/control"
printf '#!/bin/sh\n/usr/bin/killall -9 thermalmonitord 2>/dev/null || true\n/usr/bin/killall -9 Preferences 2>/dev/null || true\nexit 0\n' > "$WORK/control/DEBIAN/postinst"
chmod 755 "$WORK/control/DEBIAN/postinst"
cp postrm "$WORK/control/DEBIAN/postrm"; chmod 755 "$WORK/control/DEBIAN/postrm"
cd "$WORK/payload"; tar -czf "$WORK/data.tar.gz" .; cd "$WORK/control/DEBIAN"; tar -czf "$WORK/control.tar.gz" control postinst postrm; cd "$WORK"; printf '2.0\n' > debian-binary; /usr/bin/ar -qc "$OUT/com.minis.frostboost_1.0.0_iphoneos-arm64e.deb" debian-binary control.tar.gz data.tar.gz
strings "$WORK/payload/Library/MobileSubstrate/DynamicLibraries/FrostBoost.dylib" | rg -i 'becomeFirstResponder|resignFirstResponder|canBecomeFirstResponder' && exit 1 || true
xcrun lipo -info "$WORK/payload/Library/MobileSubstrate/DynamicLibraries/FrostBoost.dylib" > "$OUT/验收结果.txt"
