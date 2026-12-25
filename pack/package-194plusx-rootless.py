#!/usr/bin/env python3
"""Promote accepted B21 to clean 1.9.4plusx, keeping other payload bytes."""
from pathlib import Path
import hashlib, os, sys, tempfile, subprocess as sp, importlib.util, json
from macho import read, table
assert __debug__
ROOT=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('b21',ROOT/'pack/package-bigfolder21.py')
u=importlib.util.module_from_spec(spec);spec.loader.exec_module(u)
BASE='1.9.3plusx.bigfolder21';NEW='1.9.4plusx'
SHA='883899dc533079e46f8b1eb45ed8f93684c6f3cbd9227a31e35ff8a816259691'
LIB='var/jb/usr/lib/MacStatusBarAndDock/'
TWEAK='var/jb/Library/MobileSubstrate/DynamicLibraries/'
sha=lambda b:hashlib.sha256(b).hexdigest()
orig=Path(sys.argv[1]).resolve()
assert sha(orig.read_bytes())==SHA
assert sp.check_output(['dpkg-deb','-f',orig,'Version'],text=True).strip()==BASE
assert sp.check_output(['dpkg-deb','-f',orig,'Architecture'],text=True).strip()=='iphoneos-arm64'
fs=table(orig,'--fsys-tarfile')
ctrl=table(orig,'--ctrl-tarfile')
original=lambda name:next(row[-1] for k,row in fs.items() if u.norm(k)==name)
files={LIB+'DockMagnification.dylib':ROOT/'base/dock/.theos/obj/DockMagnification.dylib',
       LIB+'MacPageDots.dylib':ROOT/'base/macsettings/.theos/obj/MacPageDots.dylib',
       TWEAK+'MacStatusBar.dylib':ROOT/'base/.theos/obj/MacStatusBar.dylib',
       TWEAK+'MacDock.dylib':ROOT/'base/.theos/obj/MacDock.dylib'}
delta={};manifest={}
with tempfile.TemporaryDirectory(dir=ROOT) as td:
 td=Path(td);stage=td/'stage'
 sp.run(['dpkg-deb','-R',orig,stage],check=True)
 forbidden=(b'MSBD-BigFolder21.txt',b'MSBD-BigFolder19.txt',b'MSBD-FolderGuard.txt',b'GRID48 size=',b'GAP21 native close tap admitted',b'PORTRAIT19 coordinate orientation',b'RAPID15 pairs=',b'MSBD-SideHandoff2.txt')
 for name,file in files.items():
  data=file.read_bytes();old=read(original(name));new=read(data)
  assert set(old)==set(new)=={'arm64','arm64e'}
  for arch,x in new.items():
   y=old[arch]
   assert u.exports(stage/name,arch)==u.exports(file,arch)
   assert x['tools']==y['tools'] and x['fixups']==y['fixups'] and set(x['loads'])==set(y['loads'])
   assert x['pages']>0
  assert all(marker not in data for marker in forbidden),name
  if name.endswith('DockMagnification.dylib'):
   for marker in (b'_tapToCloseGestureRecognizer:shouldReceiveTouch:',b'SBFloatyFolderView',b'SBHLibraryZoomAnimator',b'retargetedPreviewWithTarget:'):assert marker in data
  if name.endswith('MacPageDots.dylib'):assert b'SBIconLocationFolder' in data and b'{SBHIconGridSize=SS}' in data
  if name.startswith(TWEAK):assert NEW.encode() in data
  (stage/name).write_bytes(data);delta[name]=data;manifest[name]={'sha256':sha(data),'slices':{a:{'uuid':x['uuid'],'signed_pages':x['pages']} for a,x in new.items()}}
  print('Validated',name,manifest[name])
 rules=ROOT/'base/tools/crashmap-rules.txt'
 filtered=td/'rules.txt'
 filtered.write_text('\n'.join(l for l in rules.read_text().splitlines() if not(l.startswith(('sym ','sec ','file ','image ')) and l.split()[1]!='DockMagnification'))+'\n')
 newmap=td/'CrashMap.txt'
 env=dict(os.environ,MSBD_CRASHMAP_EXT15='1')
 sp.run([sys.executable,ROOT/'base/tools/make-crashmap.py',filtered,ROOT/'base/dock/.theos/obj',stage/LIB,ROOT/'base',newmap],env=env,check=True)
 hdr,buckets=u.parts(stage/LIB/'CrashMap.txt');_,patch=u.parts(newmap)
 assert set(patch)=={'DockMagnification'}
 for a,x in read(delta[LIB+'DockMagnification.dylib']).items():
  assert f'U DockMagnification {x["uuid"]} {a}' in patch['DockMagnification']
 buckets.update(patch)
 delta[LIB+'CrashMap.txt']=('\n'.join(hdr+[l for rows in buckets.values() for l in rows])+'\n').encode()
 oldinfo=original(LIB+'BuildInfo.txt')
 assert oldinfo.count(('version '+BASE+'\n').encode())==1
 delta[LIB+'BuildInfo.txt']=oldinfo.replace(('version '+BASE+'\n').encode(),('version '+NEW+'\n').encode())+b'1.9.4plusx final B21; private folder log writers removed; original crash diagnostics retained.\n'
 control=next(row[-1] for k,row in ctrl.items() if u.norm(k)=='control')
 assert control.count(('Version: '+BASE+'\n').encode())==1
 control=control.replace(('Version: '+BASE+'\n').encode(),('Version: '+NEW+'\n').encode())
 u.write_member(orig,'--ctrl-tarfile',td/'control.tar.xz',{'control':control})
 u.write_member(orig,'--fsys-tarfile',td/'data.tar.xz',delta)
 (td/'debian-binary').write_bytes(b'2.0\n');name='1.9.4plusx-Rootless.deb';pkg=td/name
 sp.run(['ar','-D','rc',name,'debian-binary','control.tar.xz','data.tar.xz'],cwd=td,check=True)
 for flag,expect in [('--fsys-tarfile',set(delta)),('--ctrl-tarfile',{'control'})]:
  before,after=table(orig,flag),table(pkg,flag)
  assert before.keys()==after.keys()
  diff={u.norm(k) for k in before if before[k]!=after[k]}
  assert diff==expect,(flag,diff,expect)
  assert all(before[k][:5]==after[k][:5] for k in before)
  print('Only changed:',sorted(diff))
 assert sp.check_output(['dpkg-deb','-f',pkg,'Version'],text=True).strip()==NEW
 dest=ROOT/'dist'/name;dest.parent.mkdir(exist_ok=True);os.link(pkg,dest)
 manifest['package']={'file':name,'sha256':sha(dest.read_bytes()),'bytes':dest.stat().st_size}
 (ROOT/'dist'/'1.9.4plusx-Rootless-verification.json').write_text(json.dumps(manifest,indent=2)+'\n')
 print('Rootless release verified:',dest,manifest['package'])
