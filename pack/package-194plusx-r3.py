#!/usr/bin/env python3
"""Patch the previous 1.9.4plusx final packages at the exact native Dock module only."""
from pathlib import Path
import sys,os,tempfile,subprocess as sp,hashlib,importlib.util,json
from macho import read,table
assert __debug__
ROOT=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('b21',ROOT/'pack/package-bigfolder21.py')
u=importlib.util.module_from_spec(spec);spec.loader.exec_module(u)
sha=lambda b:hashlib.sha256(b).hexdigest()
mode=sys.argv[1];assert mode in ('rootless','rootful')
orig=Path(sys.argv[2]).resolve()
expected={'rootless':'6cce24f5be419ad3688fd806a21bdd21fcc21e889a9dc2d71464b01b11de6ead','rootful':'3a5946ce1437b2f42f3d7af8fc6bbf2c04519c18e216844a9f1c6398548e775a'}[mode]
assert sha(orig.read_bytes())==expected
assert sp.check_output(['dpkg-deb','-f',orig,'Version'],text=True).strip()=='1.9.4plusx'
assert sp.check_output(['dpkg-deb','-f',orig,'Architecture'],text=True).strip()==('iphoneos-arm64' if mode=='rootless' else 'iphoneos-arm')
tree=ROOT/('base' if mode=='rootless' else 'rootful/base')
obj=tree/'dock/.theos/obj'
lib=('var/jb/' if mode=='rootless' else '')+'usr/lib/MacStatusBarAndDock/'
name='DockMagnification.dylib'
fs=table(orig,'--fsys-tarfile')
original=lambda n:next(row[-1] for k,row in fs.items() if u.norm(k)==lib+n)
# Verify the actual machine-code object's external reference. This prevents
# a logging cleanup from compiling out the functional pin again.
nm=u.TOOL/'old/linux/iphone/bin/nm'
for arch in ('arm64','arm64e'):
 candidates=[p for p in (obj/arch).rglob('*.o') if p.name in ('Dock.x.o','Dock.o') or p.name.startswith('Dock.x.')]
 if not candidates:candidates=[p for p in (obj/arch).rglob('*.o') if '/Dock' in str(p)]
 hits=[]
 for p in candidates:
  r=sp.check_output([nm,'-u',p],stderr=sp.STDOUT).decode(errors='replace')
  if '_DMBigFolderPinTile' in r:hits.append(str(p.relative_to(obj)))
 assert hits,(arch,'DMBigFolderPinTile missing from compiled call site',candidates)
 print('Pin call reference verified',arch,hits)
with tempfile.TemporaryDirectory(dir=ROOT) as td:
 td=Path(td);stage=td/'stage';sp.run(['dpkg-deb','-R',orig,stage],check=True)
 old=read(original(name));file=obj/name;data=file.read_bytes();new=read(data)
 assert set(old)==set(new)=={'arm64','arm64e'}
 for arch,v in new.items():
  x=old[arch]
  assert u.exports(stage/lib/name,arch)==u.exports(file,arch)
  assert x['tools']==v['tools'] and x['fixups']==v['fixups'] and set(x['loads'])==set(v['loads'])
  assert v['pages']>0 and v['uuid']!=x['uuid']
 for marker in (b'MSBD-BigFolder21.txt',b'MSBD-FolderGuard.txt',b'MSBD-SideHandoff2.txt',b'MSBD-SideCloseTrace1.txt',b'MSBD-SideCloseFix1.txt'):assert marker not in data
 for marker in (b'_tapToCloseGestureRecognizer:shouldReceiveTouch:',b'SBFloatyFolderView',b'SBHLibraryZoomAnimator',b'retargetedPreviewWithTarget:'):assert marker in data
 (stage/lib/name).write_bytes(data)
 rules=tree/'tools/crashmap-rules.txt';filtered=td/'rules.txt'
 filtered.write_text('\n'.join(l for l in rules.read_text().splitlines() if not(l.startswith(('sym ','sec ','file ','image ')) and l.split()[1]!='DockMagnification'))+'\n')
 mapfile=td/'CrashMap.txt'
 env=dict(os.environ,MSBD_CRASHMAP_EXT15='1')
 if mode=='rootful':env['CRASHMAP_LENIENT']='1'
 run=sp.run([sys.executable,tree/'tools/make-crashmap.py',filtered,obj,stage/lib,tree,mapfile],env=env,check=True,capture_output=True,text=True)
 assert 'no matching symbols' not in run.stderr,run.stderr
 hdr,oldb=u.parts(stage/lib/'CrashMap.txt');_,newb=u.parts(mapfile)
 assert set(newb)=={'DockMagnification'}
 for arch,x in new.items():assert f'U DockMagnification {x["uuid"]} {arch}' in newb['DockMagnification']
 oldb.update(newb)
 crash=('\n'.join(hdr+[l for rows in oldb.values() for l in rows])+'\n').encode()
 info=original('BuildInfo.txt')+b'1.9.4plusx R3: verified native folder container geometry after app window launch; trace sinks disabled; native slot pin preserved.\n'
 delta={lib+name:data,lib+'CrashMap.txt':crash,lib+'BuildInfo.txt':info}
 u.write_member(orig,'--fsys-tarfile',td/'data.tar.xz',delta)
 # Copy previous control archive verbatim incl maintainer scripts and version.
 ar=sp.check_output(['ar','t',orig],text=True).splitlines()
 control=[n for n in ar if n.startswith('control.tar.')];assert len(control)==1
 (td/control[0]).write_bytes(sp.check_output(['ar','p',orig,control[0]]))
 (td/'debian-binary').write_bytes(b'2.0\n')
 pkgname='1.9.4plusx-'+mode.capitalize()+'-R3.deb';pkg=td/pkgname
 sp.run(['ar','-D','rc',pkgname,'debian-binary',control[0],'data.tar.xz'],cwd=td,check=True)
 before,after=table(orig,'--fsys-tarfile'),table(pkg,'--fsys-tarfile')
 assert before.keys()==after.keys()
 diff={u.norm(k) for k in before if before[k]!=after[k]}
 assert diff==set(delta),(diff,delta.keys())
 assert all(before[k][:5]==after[k][:5] for k in before)
 for n in ('MacPageDots.dylib','MacStatusBarCore.dylib'):
  assert next(v[-1] for k,v in after.items() if u.norm(k)==lib+n)==original(n)
 assert table(orig,'--ctrl-tarfile')==table(pkg,'--ctrl-tarfile')
 dest=ROOT/'dist'/pkgname;dest.parent.mkdir(exist_ok=True);os.link(pkg,dest)
 report={'package':pkgname,'sha256':sha(dest.read_bytes()),'bytes':dest.stat().st_size,'base_sha256':expected,'changed':sorted(diff),'slices':{a:{'uuid':x['uuid'],'signature_pages':x['pages']} for a,x in new.items()},'Dock_sha256':sha(data),'MacPageDots_sha256':sha(original('MacPageDots.dylib'))}
 (ROOT/'dist'/f'1.9.4plusx-{mode.capitalize()}-R3-verification.json').write_text(json.dumps(report,indent=2)+'\n')
 print('Verified',report)
