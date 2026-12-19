#!/usr/bin/env python3
# 打印 FAT 各切片的 cputype/cpusubtype，用来确认 arm64e 切片标记正确
import struct
import sys

path = sys.argv[1] if len(sys.argv) > 1 else "code/TwinSplit.dylib"
d = open(path, "rb").read()
magic = struct.unpack(">I", d[:4])[0]
if magic != 0xCAFEBABE:
    print("不是 FAT，magic=%#x" % magic)
    sys.exit(1)
n = struct.unpack(">I", d[4:8])[0]
ok = False
for i in range(n):
    ct, cs, off, size, al = struct.unpack(">5I", d[8 + 20 * i:28 + 20 * i])
    inner = d[off + 4:off + 12]
    ict, ics = struct.unpack("<II", inner)
    print("slice %d cpu=%#x sub=%#x size=%d inner_sub=%#x" % (i, ct, cs, size, ics))
    if ics == 0x80000002:
        ok = True
if not ok:
    print("!! 没有 arm64e 切片")
    sys.exit(1)
print("arm64e 切片 OK")
