#!/bin/bash
set -eu
curl -fLsS --max-time 60 'https://deb.debian.org/debian/pool/main/r/rsync/rsync_3.5.0+ds1-0+deb13u2_amd64.deb' -o rsync.deb
curl -fLsS --max-time 60 'https://deb.debian.org/debian/pool/main/p/popt/libpopt0_1.19+dfsg-2_amd64.deb' -o popt.deb
echo 'ae4136280d73f307f0908d9aa8e0f05d94b9ad8c35124ba9b83cb994c2f337e8  rsync.deb' | sha256sum -c
echo '07f649b706852af937654295697dcfc7858f3295718ec18681dce1704663e4f2  popt.deb' | sha256sum -c
mkdir -p rsyncpkg wrappers
dpkg-deb -x rsync.deb rsyncpkg
dpkg-deb -x popt.deb rsyncpkg
ln -sfn "$PWD/rsyncpkg/usr/bin/rsync" wrappers/rsync
