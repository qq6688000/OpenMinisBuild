#!/usr/bin/env python3
import gzip
import io
import pathlib
import shutil
import subprocess
import sys
import tarfile
import tempfile

source = pathlib.Path(sys.argv[1])
out = pathlib.Path(sys.argv[2])
with tempfile.TemporaryDirectory(prefix='pv-rh-package-') as temp:
    root = pathlib.Path(temp)
    control_root = root / 'control'
    data_root = root / 'data'
    control_root.mkdir(); data_root.mkdir()
    subprocess.run(['dpkg-deb', '-e', str(source), str(control_root)], check=True)
    subprocess.run(['dpkg-deb', '-x', str(source), str(data_root)], check=True)
    # RootHide bootstrap payloads live below /var/jb in the package archive.
    jb = data_root / 'var' / 'jb'
    jb.mkdir(parents=True, exist_ok=True)
    for item in list(data_root.iterdir()):
        if item.name == 'var':
            continue
        shutil.move(str(item), str(jb / item.name))
    varroot = data_root / 'var'
    for item in list(varroot.iterdir()):
        if item.name != 'jb':
            shutil.move(str(item), str(jb / item.name))
    control_path = control_root / 'control'
    fields = control_path.read_text().splitlines()
    fields = [line for line in fields if not line.lower().startswith('installed-size:')]
    size_kib = (sum(p.stat().st_size for p in jb.rglob('*') if p.is_file()) + 1023) // 1024
    fields.append(f'Installed-Size: {size_kib}')
    control_path.write_text('\n'.join(fields) + '\n', encoding='utf-8', newline='\n')
    for name in ('postinst', 'postrm', 'preinst', 'prerm'):
        path = control_root / name
        if path.exists(): path.chmod(0o755)
    def make_tar_gz(base, members, output):
        raw = io.BytesIO()
        with tarfile.open(fileobj=raw, mode='w', format=tarfile.USTAR_FORMAT) as tar:
            for path, arcname in members:
                info = tar.gettarinfo(str(path), arcname)
                info.mtime = 0
                if path.is_file():
                    with path.open('rb') as f: tar.addfile(info, f)
                else: tar.addfile(info)
        output.write_bytes(gzip.compress(raw.getvalue(), mtime=0))
    control_members = [(p, './' + p.name) for p in sorted(control_root.iterdir())]
    data_members = []
    for p in sorted(data_root.rglob('*')):
        rel = p.relative_to(data_root).as_posix()
        data_members.append((p, './' + rel))
    ct = root / 'control.tar.gz'; dt = root / 'data.tar.gz'
    make_tar_gz(control_root, control_members, ct)
    make_tar_gz(data_root, data_members, dt)
    members = [('debian-binary', b'2.0\n'), ('control.tar.gz', ct.read_bytes()), ('data.tar.gz', dt.read_bytes())]
    with out.open('wb') as f:
        f.write(b'!<arch>\n')
        for name, payload in members:
            header = name.encode().ljust(16) + b'0'.ljust(12) + b'0'.ljust(6) + b'0'.ljust(6) + b'100644'.ljust(8) + str(len(payload)).encode().ljust(10) + b'`\n'
            assert len(header) == 60
            f.write(header); f.write(payload)
            if len(payload) & 1: f.write(b'\n')
print(out)
