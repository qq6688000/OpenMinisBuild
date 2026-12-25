#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
rl="$(realpath "${1:?previous 1.9.4plusx Rootless template}")"
rf="$(realpath "${2:?previous 1.9.4plusx Rootful template}")"
D="$PWD/tool";export PATH="$D/wrappers:$D/theos/bin:$PATH" LD_LIBRARY_PATH="$D/llvm/usr/lib/x86_64-linux-gnu:$D/llvm/usr/lib/llvm-21/lib"
CL="$D/llvm/usr/lib/llvm-21/bin/clang";OLD="$D/old/linux/iphone/bin"
mkdir -p release-products dist
build() {
 local tree="$1" scheme="$2" tag="$3"
 touch "$tree/dock/Dock.x"
 THEOS="$D/theos" make -C "$tree/dock" -j4 all FINALPACKAGE=1 THEOS_PACKAGE_SCHEME="$scheme" MSBD_EXT15=1 SUBPROJECTS= TARGET_CC="$CL" TARGET_CXX="$CL++" TARGET_LD="$CL" TARGET_DSYMUTIL="$D/llvm/usr/lib/llvm-21/bin/dsymutil" ADDITIONAL_CFLAGS="-g -gdwarf-4 -fmodules-cache-path=$D/module-cache-$tag" ADDITIONAL_LDFLAGS="-fuse-ld=$OLD/ld $D/version-ios.a"
}
build base rootless r2rl
python3 pack/package-194plusx-r2.py rootless "$rl"
build rootful/base '' r2rf
python3 pack/package-194plusx-r2.py rootful "$rf"
