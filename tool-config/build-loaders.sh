#!/bin/bash
set -eu
D="$PWD"; export PATH="$D/wrappers:$D/theos/bin:$PATH" LD_LIBRARY_PATH="$D/rsyncpkg/usr/lib/x86_64-linux-gnu:$D/llvm/usr/lib/x86_64-linux-gnu:$D/llvm/usr/lib/llvm-21/lib"
CL="$D/llvm/usr/lib/llvm-21/bin/clang"; OLD="$D/old/linux/iphone/bin"
THEOS="$D/theos" make -C ../base -j4 all FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless MSBD_EXT15=1 SUBPROJECTS= LIBRARY_NAME= TARGET_CC="$CL" TARGET_CXX="$CL++" TARGET_LD="$CL" TARGET_DSYMUTIL="$D/llvm/usr/lib/llvm-21/bin/dsymutil" ADDITIONAL_CFLAGS="-g -gdwarf-4 -fmodules-cache-path=$D/module-cache-plus" ADDITIONAL_LDFLAGS="-fuse-ld=$OLD/ld $D/version-ios.a"
