#!/usr/bin/env python3
"""离线验包：维护脚本只允许纯提示/退出，其他安装触发路径一律拒绝。"""
import io,tarfile,struct,hashlib,json,sys
from pathlib import Path
POSTINST=b"#!/bin/sh\necho '[\xe5\x8f\x8c\xe5\xad\x90\xe5\x88\x86\xe5\xb1\x8f] \xe5\xae\x89\xe8\xa3\x85\xe5\xae\x8c\xe6\x88\x90\xef\xbc\x8c\xe8\xaf\xb7\xe6\x8c\x89\xe9\x9c\x80\xe6\x89\x8b\xe5\x8a\xa8\xe6\xb3\xa8\xe9\x94\x80\xe3\x80\x82'\nexit 0\n"
POSTRM=b'#!/bin/sh\nexit 0\n'
VERSION='0.3.2-1+roothide1'
DENIED=[b'becomeFirstResponder',b'resignFirstResponder',b'canBecomeFirstResponder',b'sbreload',b'respring',b'ldrestart',b'killall',b'/bin/sh',b'reboot']
def need(ok,msg):
    if not ok: raise ValueError(msg)
def ar(d):
    need(d[:8]==b'!<arch>\n','ar magic');o=8;m={}
    while o<len(d):
        h=d[o:o+60];need(len(h)==60 and h[58:60]==b'`\n','ar header')
        name=h[:16].decode().strip();n=int(h[48:58]);need(name not in m,'duplicate ar member')
        chunk=d[o+60:o+60+n];need(len(chunk)==n,'truncated ar member');m[name]=chunk;o+=60+n+n%2
    need(list(m)==['debian-binary','control.tar.gz','data.tar.gz'],'ar names/order')
    need(m['debian-binary']==b'2.0\n','debian version');return m

def controls(m):
    with tarfile.open(fileobj=io.BytesIO(m['control.tar.gz']),mode='r:gz') as t:
        members={x.name.removeprefix('./'):x for x in t.getmembers()}
        need(len(members)==len(t.getmembers()),'duplicate control paths')
        need(set(members)=={'control','postinst','postrm'},'unexpected maintainer/trigger file')
        for name,content in [('postinst',POSTINST),('postrm',POSTRM)]:
            x=members[name];need(x.isfile() and x.mode==0o755,'script mode')
            need(t.extractfile(x).read()==content,'automatic operation or non-whitelisted script: '+name)
        raw=t.extractfile(members['control']).read()
        need(b'\r' not in raw and raw.endswith(b'\n') and not raw.endswith(b'\n\n'),'control LF')
        lines=raw.decode().splitlines();need(all(':' in x for x in lines),'single control paragraph')
        pairs=[x.split(':',1) for x in lines];fields={k:v.strip() for k,v in pairs}
        need(len(fields)==len(pairs),'duplicate control field')
        for k,v in {'Package':'com.minis.twinsplit','Version':VERSION,'Architecture':'iphoneos-arm64e'}.items(): need(fields.get(k)==v,k)
        need(int(fields.get('Installed-Size','0'))>0,'Installed-Size')
        need('firmware (>= 16.0)' in fields.get('Depends',''),'firmware dependency')
        return fields

def macho(d):
    need(struct.unpack_from('>I',d)[0]==0xcafebabe,'fat magic');n=struct.unpack_from('>I',d,4)[0];need(n==2,'slice count');subs=[]
    for i in range(n):
        cpu,sub,off,size,align=struct.unpack_from('>5I',d,8+20*i);s=d[off:off+size]
        need(cpu==0x100000c and len(s)==size,'slice bounds')
        magic,c,inner,ft,nc,sz,flags,res=struct.unpack_from('<8I',s)
        need(magic==0xfeedfacf and inner==sub and c==cpu and ft==6,'inner macho')
        o=32;sig=False;chain=False
        for k in range(nc):
            cmd,cs=struct.unpack_from('<II',s,o);need(cs>=8 and o+cs<=32+sz,'load command')
            if cmd==0x1d:
                a,b=struct.unpack_from('<II',s,o+8)
                need(b>0 and a+b<=size and struct.unpack_from('>I',s,a)[0]==0xfade0cc0,'signature superblob');sig=True
            if cmd==0x80000034:chain=True
            o+=cs
        need(sig and chain,'signature/fixups missing');subs.append(hex(sub))
    need(set(subs)=={'0x0','0x80000002'},'architectures')
    hits={x.decode():d.count(x) for x in DENIED};need(not any(hits.values()),'forbidden selector/automatic command')
    return subs,hits

def verify(path):
    d=Path(path).read_bytes();m=ar(d);fields=controls(m)
    with tarfile.open(fileobj=io.BytesIO(m['data.tar.gz']),mode='r:gz') as t:
        names={x.name.removeprefix('./').rstrip('/') for x in t.getmembers()}
        base='Library/MobileSubstrate/DynamicLibraries'
        expected={'Library','Library/MobileSubstrate',base,base+'/TwinSplit.dylib',base+'/TwinSplit.plist'}
        need(names==expected and len(names)==len(t.getmembers()),'unexpected payload/trigger')
        need(all(x.isdir() or x.isfile() for x in t.getmembers()),'symlink/special entry')
        data=t.extractfile('./'+base+'/TwinSplit.dylib').read();subs,hits=macho(data)
    result={'version':fields['Version'],'sha256':hashlib.sha256(d).hexdigest(),'size':len(d),'architectures':subs,'forbidden_hits':hits,'maintainer_scripts':'exact whitelist PASS','verified_device_runtime':False}
    return result

def self_test(path):
    import gzip
    m=ar(Path(path).read_bytes());controls(m)
    cases=[('postinst',b'#!/bin/sh\nsbreload\n',0o755),('postrm',b'#!/bin/sh\nkillall SpringBoard\n',0o755),('postinst',POSTINST,0o644),('triggers',b'interest anything\n',0o644)]
    count=0
    for name,content,mode in cases:
        out=io.BytesIO()
        with tarfile.open(fileobj=io.BytesIO(m['control.tar.gz']),mode='r:gz') as src,tarfile.open(fileobj=out,mode='w') as dst:
            for x in src.getmembers():
                if x.name.removeprefix('./')==name: continue
                dst.addfile(x,src.extractfile(x))
            x=tarfile.TarInfo('./'+name);x.size=len(content);x.mode=mode;dst.addfile(x,io.BytesIO(content))
        bad=dict(m);bad['control.tar.gz']=gzip.compress(out.getvalue())
        try: controls(bad)
        except ValueError: count+=1
        else: raise ValueError('regression failed to reject '+name)
    return count
if __name__=='__main__':
    result=verify(sys.argv[1]);result['tamper_rejection_tests']=self_test(sys.argv[1]);print(json.dumps(result,ensure_ascii=False,indent=2))
    if len(sys.argv)>2: Path(sys.argv[2]).write_text(json.dumps(result,ensure_ascii=False,indent=2))
