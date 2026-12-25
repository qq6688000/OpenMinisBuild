from pathlib import Path
import io,tarfile,subprocess as sp,hashlib,copy,struct,plistlib,os,sys
here=Path(__file__).resolve().parent.parent
top=here
old=here/'dist/1.9.4plusx-Rootless.deb'
assert hashlib.sha256(old.read_bytes()).hexdigest()=='be8116705b07de4575fd2820d1f30be4adf4084c94ad786e0ad7ab0aa6eb431b'
source=here/'rootful/base'
obj=source/'.theos/obj'
stage=here/'rf-stage'
parts=stage/'usr/lib/MacStatusBarAndDock'
U=lambda f,d,p:struct.unpack_from(f,d,p)
def read_macho(b):
 if b[:4]==b'\xca\xfe\xba\xbe':
  slices=[b[o:o+z] for _,_,o,z,_ in [U('>5I',b,8+i*20) for i in range(U('>I',b,4)[0])]]
 elif b[:4]==b'\xcf\xfa\xed\xfe':slices=[b]
 else:return None
 out={}
 for d in slices:
  sub=U('<I',d,8)[0]
  arch='arm64e' if sub&255==2 else 'arm64'
  x={'loads':[],'ents':None,'DER':False,'sig_pages':0}
  p=32
  for j in range(U('<I',d,16)[0]):
   c,n=U('<2I',d,p)
   if c==0x32:x['deploy']=U('<3I',d,p+8)
   if c==0x1b:
    import uuid
    x['uuid']=str(uuid.UUID(bytes=d[p+8:p+24]))
   if c in (0xc,0xd,0x80000018,0x8000001f,0x80000023,0x8000001c):x['loads'].append((c,d[p+U('<I',d,p+8)[0]:p+n].split(b'\0')[0]))
   if c==0x1d:
    a,l=U('<2I',d,p+8);sg=d[a:a+l]
    for k in range(U('>I',sg,8)[0]):
     typ,q=U('>2I',sg,12+8*k)
     magic,length=U('>2I',sg,q)
     if typ==5:x['ents']=plistlib.loads(sg[q+8:q+length].rstrip(b'\0'))
     if typ==7:x['DER']=True
     if magic!=0xfade0c02:continue
     _,_,_,_,ho,_,_,ct,limit=U('>9I',sg,q);hs,ht,_,pg=U('>4B',sg,q+36)
     alg={1:'sha1',2:'sha256',3:'sha256',4:'sha384'}[ht]
     for page in range(ct):
      assert hashlib.new(alg,d[page<<pg:min((page+1)<<pg,limit)]).digest()[:hs]==sg[q+ho+page*hs:q+ho+(page+1)*hs],(arch,page)
     x['sig_pages']+=ct
   p+=n
  assert x['sig_pages']>0,(arch,x)
  out[arch]=x
 return out
def norm(s):return s.removeprefix('./')
def source_for(k):
 p=Path(k)
 # all Theos subprojects share main object directory in aggregate build
 for q in [obj/p.name,obj/(p.parent.name)/p.name,obj/(p.parent.name.replace('.app','.app'))/p.name]:
  if q.is_file(): return q
 raise FileNotFoundError(k)
def tar_contents(flag):
 with tarfile.open(fileobj=io.BytesIO(sp.check_output(['dpkg-deb',flag,old]))) as t:
  return [(copy.copy(m),t.extractfile(m).read() if m.isfile() else None) for m in t]
def data():
 seen=set(); binaries=[]
 for m,b in tar_contents('--fsys-tarfile'):
  k=norm(m.name)
  if k in ('.','','var','var/jb'):continue
  assert k.startswith('var/jb/'),k
  k=k[len('var/jb/'):]; m.name='./'+k
  if b is not None:
   orig_macho=read_macho(b)
   if orig_macho is not None and '/WebApps/' not in k:
    q=source_for(k); raw=q.read_bytes(); current=read_macho(raw)
    assert set(current)==set(orig_macho),(k,set(current),set(orig_macho))
    for arch,x in current.items():
     orig=orig_macho[arch]
     assert x.get('deploy',())[:2]==orig.get('deploy',())[:2],(k,arch,x.get('deploy'),orig.get('deploy'))
     assert x['ents']==orig['ents'],(k,arch,x['ents'],orig['ents'])
     assert not x['ents'] or x['DER'],(k,arch,'no DER')
     assert all(b'/var/jb' not in s for _,s in x['loads']),(k,x['loads'])
    print(k, list(current),'signature, deployment, entitlements ok',flush=True)
    b=raw; binaries.append(k)
    if k.endswith(('DockMagnification.dylib','MacPageDots.dylib')):
     assert all(v not in b for v in (b'MSBD-BigFolder21.txt',b'MSBD-FolderGuard.txt',b'GRID48 size=',b'GAP21 native close tap admitted'))
    if k.endswith(('/MacDock.dylib','/MacStatusBar.dylib')):assert b'1.9.4plusx' in b and b'/usr/lib/MacStatusBarAndDock/' in b
   elif k.startswith('Library/LaunchDaemons/'):
    # Never replace bytes in a binary plist: that corrupts offsets.
    def rewrite(x):
     if isinstance(x,str):return x.replace('/var/jb/','/')
     if isinstance(x,list):return [rewrite(a) for a in x]
     if isinstance(x,dict):return {a:rewrite(v) for a,v in x.items()}
     return x
    desired=rewrite(plistlib.loads(b))
    actual=plistlib.loads((source/'layout'/k).read_bytes())
    assert actual==desired,(k,actual,desired)
    b=plistlib.dumps(desired,fmt=plistlib.FMT_BINARY)
    assert plistlib.loads(b)==desired and b'/var/jb/' not in b
   elif k.endswith('/BuildInfo.txt'):
    b=b+b'buildVariant Rootful (native full source rebuild; device test pending)\n'
   elif k.endswith('/CrashMap.txt'):
    if len(sys.argv)>1 and sys.argv[1]=='final':b=(here/'rf-crashmap.txt').read_bytes()
   dst=stage/k;dst.parent.mkdir(parents=True,exist_ok=True);dst.write_bytes(b);dst.chmod(m.mode)
   m.size=len(b)
  else:
   if m.isdir():(stage/k).mkdir(parents=True,exist_ok=True)
   assert not m.issym() and not m.islnk(),k
  seen.add(k)
  yield m,b
 print('Rebuilt',len(binaries),'Mach-O binaries.')
def control():
 for m,b in tar_contents('--ctrl-tarfile'):
  k=norm(m.name)
  if k=='control':
   b=b.replace(b'Architecture: iphoneos-arm64',b'Architecture: iphoneos-arm').replace(b'Name: MacStatusBar&Dock\n',b'Name: MacStatusBar&Dock (Rootful)\n')
  elif k in ('preinst','postinst','postrm','prerm'):
   b=(source/'layout/DEBIAN'/k).read_bytes()
   assert b'/var/jb/' not in b
   sp.run(['sh','-n',source/'layout/DEBIAN'/k],check=True)
  if b is not None:m.size=len(b)
  yield m,b
# During preparation extract and verify every binary; regenerate maps before final archive.
if __name__=="__main__":
 if len(sys.argv)==1:
  list(data())
  print('Stage ready')
 else:
  dest=top/'dist';dest.mkdir(exist_ok=True)
  for kind,gen in [('data',data()),('control',control())]:
   with tarfile.open(dest/(kind+'.tar.xz'),'w:xz',format=tarfile.GNU_FORMAT,preset=3) as t:
    for m,b in gen:t.addfile(m,io.BytesIO(b) if b is not None else None)
  (dest/'debian-binary').write_bytes(b'2.0\n')
  sp.run(['ar','-D','rc','1.9.4plusx-Rootful.deb','debian-binary','control.tar.xz','data.tar.xz'],cwd=dest,check=True)
  pkg=dest/'1.9.4plusx-Rootful.deb';print('SHA256',hashlib.sha256(pkg.read_bytes()).hexdigest(),pkg.stat().st_size)
  assert sp.check_output(['dpkg-deb','-f',pkg,'Version'],text=True).strip()=='1.9.4plusx'
  assert sp.check_output(['dpkg-deb','-f',pkg,'Architecture'],text=True).strip()=='iphoneos-arm'
  import json
  (dest/'1.9.4plusx-Rootful-verification.json').write_text(json.dumps({'filename':pkg.name,'sha256':hashlib.sha256(pkg.read_bytes()).hexdigest(),'bytes':pkg.stat().st_size,'native_source_build':True,'device_test':'pending'},indent=2)+'\n')
  # Reopen final archive, validate installation paths and all launch daemon plists.
  with tarfile.open(fileobj=io.BytesIO(sp.check_output(['dpkg-deb','--fsys-tarfile',pkg]))) as t:
   for m in t:
    assert not norm(m.name).startswith('var/jb'),m.name
    if m.isfile() and '/LaunchDaemons/' in m.name:
     pl=plistlib.loads(t.extractfile(m).read());assert pl['ProgramArguments'][0].startswith('/usr/libexec/')
  sp.run(['dpkg-deb','-f',pkg,'Package','Version','Architecture'],check=True)
