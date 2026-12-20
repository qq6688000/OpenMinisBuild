#!/usr/bin/env python3
import subprocess, sys, tempfile, os
p = sys.argv[1]
archs = subprocess.check_output(["lipo", "-archs", p], text=True).split()
if not {"arm64", "arm64e"}.issubset(set(archs)):
    raise SystemExit("FAIL: missing arm64/arm64e: " + " ".join(archs))
for arch in ("arm64", "arm64e"):
    fd, thin = tempfile.mkstemp(prefix="probe-")
    os.close(fd)
    try:
        subprocess.check_call(["lipo", p, "-thin", arch, "-output", thin])
        raw = open(thin, "rb").read(12)
    finally:
        os.unlink(thin)
    if len(raw) < 12 or raw[:4] != b"\xcf\xfa\xed\xfe":
        raise SystemExit("FAIL: bad thin Mach-O " + arch)
    cputype = int.from_bytes(raw[4:8], "little")
    subtype = int.from_bytes(raw[8:12], "little")
    expected = 0x80000002 if arch == "arm64e" else 0
    if cputype != 0x0100000c or subtype != expected:
        raise SystemExit(f"FAIL: {arch} cputype=0x{cputype:08x} subtype=0x{subtype:08x}")
    print(f"PASS {arch} cputype=0x{cputype:08x} subtype=0x{subtype:08x}")
