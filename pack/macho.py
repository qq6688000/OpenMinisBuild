import sys,struct,tarfile,subprocess,io,hashlib,uuid
U=lambda f,d,p:struct.unpack_from(f,d,p)
def table(p,f):
 with tarfile.open(fileobj=io.BytesIO(subprocess.check_output(['dpkg-deb',f,p]))) as t:
  return {m.name:(m.mode,m.uid,m.gid,m.type,m.linkname,t.extractfile(m).read() if m.isfile() else None) for m in t}
def read(b):
 assert U('>2I',b,0)==(0xcafebabe,2)
 out={}
 for i in range(2):
  _,sub,o,z,_=U('>5I',b,8+i*20);d=b[o:o+z];p=32;k='arm64e' if sub&255==2 else 'arm64'; x={'loads':[]};out[k]=x
  for j in range(U('<I',d,16)[0]):
   c,n=U('<2I',d,p)
   if c==0x32:x['tools']=U('<6I',d,p+8)
   if c==0x1b:x['uuid']=str(uuid.UUID(bytes=d[p+8:p+24]))
   if c in (0xc,0x80000018,0x8000001f,0x80000023,0x8000001c):x['loads'].append((c,d[p+U('<I',d,p+8)[0]:p+n].split(b'\0')[0]))
   if c==0x19:
    for i in range(U('<I',d,p+64)[0]):
     q=p+72+i*80; label=d[q:q+16].split(b'\0')[0].decode(); sz,off=U('<QI',d,q+40)
     if label in ['__text','__unwind_info','__eh_frame']:
      x[label]=(sz,hashlib.sha256(d[off:off+sz]).hexdigest())
   if c==0x80000022:x['fixups']='legacy'
   if c==0x80000034:
    m=U('<I',d,p+8)[0]; o2=m+U('<I',d,m+4)[0]
    x['fixups']=sorted({U('<H',d,o2+q+6)[0] for q in (U('<I',d,o2+4+4*k)[0] for k in range(U('<I',d,o2)[0])) if q})
   if c==0x1d:
    a,l=U('<2I',d,p+8);sg=d[a:a+l];pages=0
    for k in range(U('>I',sg,8)[0]):
     _,q=U('>2I',sg,12+8*k)
     if U('>I',sg,q)[0]!=0xfade0c02: continue
     _,_,_,_,ho,_,_,ct,limit=U('>9I',sg,q);hs,ht,_,pg=U('>4B',sg,q+36)
     alg={1:'sha1',2:'sha256',3:'sha256',4:'sha384'}[ht]
     for page in range(ct):assert hashlib.new(alg,d[page<<pg:min((page+1)<<pg,limit)]).digest()[:hs]==sg[q+ho+page*hs:q+ho+(page+1)*hs]
     pages+=ct
    assert pages;x['pages']=pages
   p+=n
 return out



