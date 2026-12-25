#!/bin/bash
set -eu
D="$PWD"; export PATH="$D/wrappers:$D/theos/bin:$PATH" LD_LIBRARY_PATH="$D/rsyncpkg/usr/lib/x86_64-linux-gnu:$D/llvm/usr/lib/x86_64-linux-gnu:$D/llvm/usr/lib/llvm-21/lib"
CL="$D/llvm/usr/lib/llvm-21/bin/clang"; OLD="$D/old/linux/iphone/bin"
run() {
 local component=$1; local jobs=$2; shift 2
 THEOS="$D/theos" make -C "../base/$component" "-j$jobs" all FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless MSBD_EXT15=1 SUBPROJECTS= TARGET_CC="$CL" TARGET_CXX="$CL++" TARGET_LD="$CL" TARGET_DSYMUTIL="$D/llvm/usr/lib/llvm-21/bin/dsymutil" ADDITIONAL_CFLAGS="-g -gdwarf-4 -fmodules-cache-path=$D/module-cache-plus" ADDITIONAL_LDFLAGS="-fuse-ld=$OLD/ld $D/version-ios.a" "$@"
}
case "${1:-all}" in
 core) run statusbar 6 ;;
 others) run dock 4; run macsettings 4 TWEAK_NAME=MacSettings; run statusbar/macstatusbarprefs 4; run statusbar/macstatusbarsettings 4; run dock/dockmagnificationprefs 4; run dock/dockmagnificationsettings 4;;
 all) run statusbar 6; run dock 4; run macsettings 4 TWEAK_NAME=MacSettings; run statusbar/macstatusbarprefs 4; run statusbar/macstatusbarsettings 4; run dock/dockmagnificationprefs 4; run dock/dockmagnificationsettings 4 ;;
esac
