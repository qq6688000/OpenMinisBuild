set -eu
D="$PWD"
(git init -q theos && cd theos && git remote add origin https://github.com/theos/theos.git &&
 git fetch -q --depth 1 origin bdd2cd1d2fb7b749d43e4bd97df2e36fa2343bdd &&
 git checkout -q --detach FETCH_HEAD && git submodule update --init --recursive --depth 1) >theos.log 2>&1 & p1=$!
(git init -q sdks && cd sdks && git remote add origin https://github.com/theos/sdks.git &&
 git fetch -q --depth 1 --filter=blob:none origin 0222fd5413cf4b9af096f37b4621afa2688572f7 &&
 git sparse-checkout init --cone && git sparse-checkout set iPhoneOS16.5.sdk &&
 git checkout -q --detach FETCH_HEAD) >sdks.log 2>&1 & p2=$!
curl -fLsS --max-time 125 https://github.com/L1ghtmann/llvm-project/releases/download/test-210562a/iOSToolchain-x86_64.tar.xz -o old.tar.xz & p3=$!
curl -fLsS --max-time 35 https://raw.githubusercontent.com/llvm/llvm-project/llvmorg-13.0.0/compiler-rt/lib/builtins/os_version_check.c -o version.c & p4=$!
repo=https://apt.llvm.org/trixie/
(
ver='21.1.8~++20251221033036+2078da43e25a-1~exp1~20251221153213.50_amd64.deb'
cat > llvm-manifest <<'MAN'
b29399ec1bcbda6ad6760ddb10291a21fc442d3e426193c7e83d58e2ed5021a2 clang-21
f17f302cd393d15f513a16555a6a209f8e5db80a56a1924063190f684ba8d0a4 libclang-cpp21
991d8f67b8414d7bcab70832538ef3def6a3a6eecdc4261d173009b516a0ab18 libllvm21
4b55c0733a1d0389ccb05ec8d5b64a901af0ddf035fca68ddc0c79a499872403 libclang-common-21-dev
f3957312975b8f4247ac29c146d1ea39a13b555845a709f70eb5d6dafefdb5d3 llvm-21
MAN
pids=""
while read -r hash name; do (n="$name"_"$ver";curl -fsSL --max-time 100 "${repo}pool/main/l/llvm-toolchain-21/$n" -o "$n"; echo "$hash  $n" | sha256sum -c) & pids="$pids $!"; done <llvm-manifest
for p in $pids; do wait "$p"; done
for n in *.deb; do dpkg-deb -x "$n" llvm; done
) & p5=$!
for p in $p1 $p2 $p3 $p4 $p5; do wait "$p"; done
printf '%s\n' 'a72a7a577e2fbe2838b6b5e9c72034fa7d114af96f0e1d4b016f18730ce4056e  old.tar.xz' '846d994b7dc1f229a3086b113ad946befaf963c5d6e8838323b17447bb5749fb  version.c' | sha256sum -c
test "$(git -C theos rev-parse HEAD)" = bdd2cd1d2fb7b749d43e4bd97df2e36fa2343bdd
test "$(git -C sdks rev-parse HEAD)" = 0222fd5413cf4b9af096f37b4621afa2688572f7
tar -xJf old.tar.xz -C old
ln -s "$PWD/old/linux" theos/toolchain/linux
ln -s "$PWD/sdks/iPhoneOS16.5.sdk" theos/sdks/iPhoneOS16.5.sdk
export LD_LIBRARY_PATH="$PWD/llvm/usr/lib/x86_64-linux-gnu:$PWD/llvm/usr/lib/llvm-21/lib"
CL="$PWD/llvm/usr/lib/llvm-21/bin/clang"; OLD="$PWD/old/linux/iphone/bin"; SDK="$PWD/sdks/iPhoneOS16.5.sdk"
"$CL" --version
for arch in arm64 arm64e; do "$CL" -target "$arch-apple-ios15.0" -isysroot "$SDK" -fvisibility=hidden -Oz -c version.c -o version-$arch.o; "$OLD/libtool" -static -o version-$arch.a version-$arch.o; done
"$OLD/lipo" -create version-arm64.a version-arm64e.a -output version-ios.a
touch ready
