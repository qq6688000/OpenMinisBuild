#!/usr/bin/env python3
"""Linux, python3 + dpkg-deb. Input: two verified build.sh artifacts in out/."""
import hashlib, io, os, plistlib, struct, subprocess, tarfile, tempfile
from pathlib import Path
if not __debug__: raise RuntimeError('validation requires assertions')
os.chdir(Path(__file__).resolve().parent)
version='0.4.0'; name='FrostBoostPrefs'; tag='com.minis.frostboost'; arch='iphoneos-arm64e'
out=Path('out'); exe=(out/name).read_bytes(); log=(out/'check.txt').read_text()
sha=lambda blob:hashlib.sha256(blob).hexdigest()
for f in [Path('Settings.m'), Path('check.c'), Path('FBModel.h'),out/name]:
    assert sha(f.read_bytes()) in log, f
assert 'PASS 38 model checks' in log and 'codesign --verify --strict --all-architectures PASS' in log
# Validate slice tags, iOS deployment target, file type, code signature and linkage.
def validate(b):
    assert struct.unpack_from('>II',b)==(0xcafebabe,2)
    types=set(); deps=set()
    for i in range(2):
        cpu,sub,offset,size,align=struct.unpack_from('>5I',b,8+20*i)
        assert cpu==0x0100000c and offset+size<=len(b) and offset%(2**align)==0
        part=b[offset:offset+size]; magic,c,t,kind,n,sz=struct.unpack_from('<6I',part)
        assert (magic,c,t & 0xffffff,kind)==(0xfeedfacf,cpu,sub & 0xffffff,8)
        types.add(t&0xffffff); idx=32; signed=0; platform=False
        for _ in range(n):
            cmd,inc=struct.unpack_from('<2I',part,idx);assert 8<=inc<=len(part)-idx
            if cmd==0x1d:
                start,sl=struct.unpack_from('<2I',part,idx+8)
                assert sl>40 and start+sl<=len(part) and part[start:start+4]==bytes.fromhex('fade0cc0')
                signed+=1
            if cmd==0x32:
                platform=struct.unpack_from('<2I',part,idx+8)==(2,0x100000)
            if cmd in (0xc,0x80000018,0x8000001f):
                pos=idx+struct.unpack_from('<I',part,idx+8)[0]
                dep=part[pos:idx+inc].split(b'\0')[0].decode()
                assert dep.startswith(('/System/Library/Frameworks/','/usr/lib/')),dep
                deps.add(dep)
            idx+=inc
        assert idx==32+sz and signed==1 and platform
        for item in [b'FBSettings',b'PSViewController',b'thermalState',b'fb040Adjust',b'fb040Mark',b'fb040Copy']:
            assert item in part,item
        for item in [b'killall',b'launchctl',b'thermalmonitord',b'frostboost-boot',b'.load.log',b'com.minis.frostboost.status',b'NSTimer']:
            assert item not in part,item
    assert types=={0,2}
    print('PASS arm64 + arm64e / MH_BUNDLE / iOS 16.0 / 2 signatures / system linkage')
    print(*sorted(deps),sep='\n')
validate(exe)
info=dict(CFBundleDisplayName='FrostBoost',CFBundleExecutable=name,CFBundleIdentifier=tag+'.prefs',CFBundleInfoDictionaryVersion='6.0',CFBundleName=name,CFBundlePackageType='BNDL',CFBundleShortVersionString=version,CFBundleVersion=version,NSPrincipalClass='FBSettings')
entry=dict(entry=dict(bundle=name,cell='PSLinkCell',detail='FBSettings',isController=True,label='FrostBoost'))
folder=f'Library/PreferenceBundles/{name}.bundle/'
loader='Library/PreferenceLoader/Preferences/FrostBoost.plist'
pl=lambda x:plistlib.dumps(x,fmt=plistlib.FMT_BINARY)
payload={folder+name:exe,folder+'Info.plist':pl(info),loader:pl(entry)}
control=Path('control').read_bytes();deb=out/f'{tag}_{version}_{arch}.deb'
def unpack(path,flag):
    stream=io.BytesIO(subprocess.check_output(['dpkg-deb',flag,str(path)]))
    files={}
    with tarfile.open(mode='r:', fileobj=stream) as t:
        for m in t:
            assert m.uid==m.gid==0
            if m.isdir(): continue
            k=m.name.removeprefix('./')
            assert m.isfile() and k not in files
            assert m.mode & 0o7777 == (0o755 if k==folder+name else 0o644)
            files[k]=t.extractfile(m).read()
    return files
with tempfile.TemporaryDirectory() as tmp:
    root=Path(tmp)/'root'; dist=Path(tmp)/'fresh.deb'; os.umask(0o022)
    for f,b in {**payload,'DEBIAN/control':control}.items():
        p=root/f;p.parent.mkdir(parents=True,exist_ok=True)
        p.write_bytes(b);p.chmod(0o755 if f==folder+name else 0o644)
    subprocess.run(['dpkg-deb','--root-owner-group','-Zxz','-z6','-b',str(root),str(dist)],check=True,env=dict(os.environ,SOURCE_DATE_EPOCH='1797998400'))
    for k,v in [('Package',tag),('Version',version),('Architecture',arch)]:
        assert subprocess.check_output(['dpkg-deb','-f',str(dist),k]).decode().strip()==v
    assert unpack(dist,'--ctrl-tarfile')=={'control':control}
    actual=unpack(dist,'--fsys-tarfile'); assert actual==payload
    e=plistlib.loads(actual[loader])['entry'];d='Library/PreferenceBundles/'+e['bundle']+'.bundle/'
    i=plistlib.loads(actual[d+'Info.plist']);assert e['detail']==i['NSPrincipalClass'] and i['CFBundleVersion']==version
    assert actual[d+i['CFBundleExecutable']]==exe
    print('PASS matching bundle/entry/principal class, executable mode, 3 data files; no maintainer script or daemon')
    packed=dist.read_bytes();assert not deb.exists() or deb.read_bytes()==packed
    tmpfile=deb.with_suffix('.part'); tmpfile.write_bytes(packed);tmpfile.replace(deb)
    print('SHA256',sha(packed),len(packed),'bytes',deb)
