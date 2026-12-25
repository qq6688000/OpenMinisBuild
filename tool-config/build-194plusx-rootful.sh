#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
D="$PWD/tool"; export PATH="$D/wrappers:$D/theos/bin:$PATH" LD_LIBRARY_PATH="$D/rsyncpkg/usr/lib/x86_64-linux-gnu:$D/llvm/usr/lib/x86_64-linux-gnu:$D/llvm/usr/lib/llvm-21/lib"
CL="$D/llvm/usr/lib/llvm-21/bin/clang"; OLD="$D/old/linux/iphone/bin"
mkdir -p dist release-products
THEOS="$D/theos" make -C rootful/base -j8 all FINALPACKAGE=1 THEOS_PACKAGE_SCHEME= MSBD_EXT15=1 TARGET_CC="$CL" TARGET_CXX="$CL++" TARGET_LD="$CL" TARGET_DSYMUTIL="$D/llvm/usr/lib/llvm-21/bin/dsymutil" ADDITIONAL_CFLAGS="-g -gdwarf-4 -fmodules-cache-path=$D/module-cache-rootful" ADDITIONAL_LDFLAGS="-fuse-ld=$OLD/ld $D/version-ios.a"
bash pack/verify-194plusx-rootful.sh
