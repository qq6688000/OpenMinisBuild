#!/usr/bin/env python3
"""云构建后的只读验收，不安装、不注入设备。"""
from __future__ import annotations
import hashlib, json, pathlib, subprocess, sys, tempfile

p = pathlib.Path(sys.argv[1]); out = pathlib.Path(sys.argv[2])
with tempfile.TemporaryDirectory(prefix="包验收-") as td:
    root = pathlib.Path(td)
    subprocess.run(["dpkg-deb", "-x", str(p), str(root)], check=True)
    fields = {}
    for key in ("Package", "Version", "Architecture"):
        fields[key] = subprocess.check_output(["dpkg-deb", "-f", str(p), key], text=True).strip()
    paths = sorted(str(x.relative_to(root)) for x in root.rglob("*") if x.is_file())
    expected = [
        "var/jb/Library/MobileSubstrate/DynamicLibraries/MacStatusBar.dylib",
        "var/jb/Library/MobileSubstrate/DynamicLibraries/MacDock.dylib",
        "var/jb/usr/lib/MacStatusBarAndDock/MacStatusBarCore.dylib",
        "var/jb/usr/lib/MacStatusBarAndDock/DockMagnification.dylib",
    ]
    missing = [x for x in expected if x not in paths]
    if missing:
        raise SystemExit("缺少关键文件: " + ", ".join(missing))
    report = {
        "包": p.name,
        "字段": fields,
        "SHA256": hashlib.sha256(p.read_bytes()).hexdigest(),
        "文件数": len(paths),
        "路径前缀检查": all(x.startswith("var/jb/") for x in paths),
        "设备运行验证": False,
        "安装状态": "未安装，由用户手动安装",
    }
    if not report["路径前缀检查"]:
        raise SystemExit("发现非 /var/jb 路径")
out.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
print(json.dumps(report, ensure_ascii=False, indent=2))
