#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
D="$PWD/tool"
export PATH="$D/wrappers:$D/theos/bin:$PATH" LD_LIBRARY_PATH="$D/rsyncpkg/usr/lib/x86_64-linux-gnu:$D/llvm/usr/lib/x86_64-linux-gnu:$D/llvm/usr/lib/llvm-21/lib"
python3 pack/package-194plusx-rootful.py
MSBD_CRASHMAP_EXT15=1 CRASHMAP_LENIENT=1 python3 rootful/base/tools/make-crashmap.py rootful/base/tools/crashmap-rules.txt "$PWD/rootful/base/.theos/obj" "$PWD/rf-stage/usr/lib/MacStatusBarAndDock" "$PWD/rootful/base" rf-crashmap.txt 2>release-products/rf-crashmap.log
! grep 'no matching symbols' release-products/rf-crashmap.log
python3 -I rootful/base/tools/check-crosspart-exports.py rootful/base rf-stage/usr/lib/MacStatusBarAndDock
want=$(cd rootful/base && tools/prewarm-part-id.sh prewarmblock r)
got=$(strings -a rf-stage/usr/lib/MacStatusBarAndDock/PrewarmBlockTweak.dylib | sed -n 's/^.*msbd-dasd-part:\([0-9a-f]\{16\}\).*$/\1/p' | sort -u)
[ -n "$want" ] && [ "$want" = "$got" ]
python3 pack/package-194plusx-rootful.py final
