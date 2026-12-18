#!/usr/bin/env python3
import pathlib
import subprocess
import sys

stage = pathlib.Path(sys.argv[1])
root = stage / 'Library/MobileSubstrate/DynamicLibraries'
dylibs = sorted(root.glob('*.dylib'))
assert len(dylibs) == 1, f'expected one tweak dylib, got {dylibs}'
p = dylibs[0]
old = '/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate'
new = '@loader_path/.jbroot/usr/lib/libsubstrate.dylib'
deps = subprocess.check_output(['otool', '-L', str(p)], text=True)
if old in deps:
    subprocess.run(['install_name_tool', '-change', old, new, str(p)], check=True)
# RootHide 约定：install_name 也走 @loader_path/.jbroot，避免被按绝对路径解析失败。
subprocess.run(['install_name_tool', '-id',
                '@loader_path/.jbroot/Library/MobileSubstrate/DynamicLibraries/' + p.name,
                str(p)], check=True)
subprocess.run(['ldid', '-Hsha256', '-S', str(p)], check=True)
logs = stage / 'var/mobile/Library/PVRebuild'
logs.mkdir(parents=True, exist_ok=True)
(logs / 'README.txt').write_text(
    '全景分屏重制诊断日志：stages.log 记录入口、场景与恢复阶段。\n',
    encoding='utf-8'
)
logs.chmod(0o777)
control_dir = stage / 'DEBIAN'
control_dir.mkdir(parents=True, exist_ok=True)
postinst = control_dir / 'postinst'
source_postinst = pathlib.Path(__file__).resolve().parent / 'postinst'
postinst.write_bytes(source_postinst.read_bytes())
postinst.chmod(0o755)
print(f'RootHide relocation/signing complete: {p.name}')
