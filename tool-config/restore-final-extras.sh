#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
test -e tool/ready
cp tool-config/wrappers/codesign tool/wrappers/codesign
chmod +x tool/wrappers/codesign
cd tool-config/offline-rsync
echo 'ae4136280d73f307f0908d9aa8e0f05d94b9ad8c35124ba9b83cb994c2f337e8  rsync.deb' | sha256sum -c
echo '07f649b706852af937654295697dcfc7858f3295718ec18681dce1704663e4f2  popt.deb' | sha256sum -c
cd ../..
mkdir -p tool/rsyncpkg
dpkg-deb -x tool-config/offline-rsync/rsync.deb tool/rsyncpkg
dpkg-deb -x tool-config/offline-rsync/popt.deb tool/rsyncpkg
ln -sfn "$PWD/tool/rsyncpkg/usr/bin/rsync" tool/wrappers/rsync
