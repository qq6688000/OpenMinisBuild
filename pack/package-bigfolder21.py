#!/usr/bin/env python3
"""Build a local rootless candidate over the exact user's sideFix2.clean release."""
from pathlib import Path
import copy, hashlib, io, lzma, os, subprocess as sp, sys, tarfile, tempfile
from macho import read, table

if not __debug__:
    raise SystemExit('Do not disable the package checks with Python -O')
ROOT=Path(__file__).resolve().parents[1]
TOOL=Path(os.environ.get("MSBD_TOOL",ROOT/"tool")).resolve()
BASE="1.9.3plusx.bigfolder20b"
label="bigfolder21"
NEW="1.9.3plusx."+label
LIB="var/jb/usr/lib/MacStatusBarAndDock/"
SHA="da8cb3af37d60bfec9d44f5dd7ec2bdeee3a68bf05c3018eab819f1b4a7091a9"
def norm(n):
    return n[2:] if n.startswith("./") else n
def exports(path,arch):
    nm=TOOL/"old/linux/iphone/bin/nm"
    rows=sp.check_output([nm,"-arch",arch,"-gU",path]).decode().splitlines()
    return {r.split()[-1] for r in rows if len(r.split())>=3}
def parts(path):
    hdr=[]; buckets={}; cur=None
    for l in path.read_text().splitlines():
        if l.startswith("U "):
            cur=l.split()[1]
            buckets.setdefault(cur,[]).append(l)
        elif l.startswith("R "):
            assert cur
            buckets[cur].append(l)
        else: hdr.append(l)
    return hdr,buckets
def write_member(orig,flag,target,repl):
    buf=io.BytesIO()
    seen=set()
    raw=sp.check_output(["dpkg-deb",flag,orig])
    with tarfile.open(fileobj=io.BytesIO(raw)) as src, tarfile.open(fileobj=buf,mode="w",format=tarfile.GNU_FORMAT) as out:
        for old in src:
            m=copy.copy(old)
            name=norm(m.name)
            if m.isfile():
                data=repl.get(name)
                if data is None: data=src.extractfile(old).read()
                else:
                    assert name not in seen
                    seen.add(name)
                m.size=len(data)
                out.addfile(m,io.BytesIO(data))
            else: out.addfile(m)
    assert seen==repl.keys()
    target.write_bytes(lzma.compress(buf.getvalue(),preset=3))
def verify(orig):
    assert hashlib.sha256(orig.read_bytes()).hexdigest()==SHA, "Expected exact sideFix2.clean rootless package"
    for k,v in [("Architecture","iphoneos-arm64"),("Version",BASE),("Package","com.besiktasliseba.macstatusbaranddock")]:
        assert sp.check_output(["dpkg-deb","-f",orig,k],text=True).strip()==v
    old=table(orig,"--fsys-tarfile")
    images=read(next(row[-1] for k,row in old.items() if norm(k)==LIB+"DockMagnification.dylib"))
    assert set(images)=={"arm64","arm64e"} and all(x["pages"]>0 for x in images.values())
    print("Input verified:",BASE, "CodeDirectory pages:", {a:v["pages"] for a,v in images.items()})
def build(orig,tmp):
    stage=tmp/"stage"
    sp.run(["dpkg-deb","-R",orig,stage],check=True)
    old=stage/LIB/"DockMagnification.dylib"
    obj=ROOT/"base/dock/.theos/obj"
    new=obj/"DockMagnification.dylib"
    data=new.read_bytes()
    x,y=read(old.read_bytes()),read(data)
    assert set(x)==set(y)=={"arm64","arm64e"}
    for a,v in y.items():
        assert exports(old,a)==exports(new,a), f"changed public exports: {a}"
        assert v['uuid']!=x[a]['uuid'] and v['__text']!=x[a]['__text']
        assert x[a]['tools'][:2]==v['tools'][:2] and x[a]['fixups']==v['fixups']
        assert set(v['loads'])==set(x[a]['loads']) and v['pages']>0
        print("Verified:",a,v['uuid'],v['pages'])
    for marker in (b"_contextMenuInteraction:previewForIconWithConfigurationOptions:highlighted:",
                   b"retargetedPreviewWithTarget:",b"homeScreenIconFrameForAppLayout:",b"SBHLibraryZoomAnimator"):
        assert marker in data, marker
    for marker in (b"MSBD-HomeFix1.txt",b"MSBD-SideMenu-Fix2.txt"):
        assert marker not in data,marker
    assert b"MSBD-BigFolder21.txt" in data and all(k not in data for k in (b"MSBD-SideHandoff2.txt", b"MSBD-SideMenu7.txt", b"MSBD-SideEdgeCenter1.txt", b"MSBD-SideFolderPreview1.txt",b"MSBD-FolderLaunchClose3.txt"))
    assert b"msbd.side.preview7.copy" not in data
    assert b"GAP21 native tap qualifier installed" in data
    old.write_bytes(data)
    rules=ROOT/"base/tools/crashmap-rules.txt"
    filtered=tmp/"rules.txt"
    filtered.write_text("\n".join(l for l in rules.read_text().splitlines() if not (l.startswith(("sym ","sec ","file ","image ")) and l.split()[1]!="DockMagnification"))+"\n")
    newmap=tmp/"CrashMap.txt"
    env=dict(os.environ)
    env["PATH"]=str(TOOL/"wrappers")+":"+env["PATH"]
    env["LD_LIBRARY_PATH"]=str(TOOL/"llvm/usr/lib/x86_64-linux-gnu")+":"+str(TOOL/"llvm/usr/lib/llvm-21/lib")
    env["MSBD_CRASHMAP_EXT15"]="1"
    sp.run([sys.executable,ROOT/"base/tools/make-crashmap.py",filtered,obj,stage/LIB,ROOT/"base",newmap],env=env,check=True)
    hdr,buckets=parts(stage/LIB/"CrashMap.txt")
    _,patch=parts(newmap)
    assert set(patch)=={"DockMagnification"}
    for a,v in y.items():
        assert f'U DockMagnification {v["uuid"]} {a}' in patch["DockMagnification"]
    buckets.update(patch)
    updated=("\n".join(hdr+[l for rows in buckets.values() for l in rows])+"\n").encode()
    version=lambda v:("version "+v+"\n").encode()
    oldinfo=(stage/LIB/"BuildInfo.txt").read_bytes()
    assert oldinfo.count(version(BASE))==1
    info=oldinfo.replace(version(BASE),version(NEW))+("B21 portrait title + native empty content tap; B20B MacPageDots unchanged\n").encode()
    delta={LIB+"DockMagnification.dylib":data,LIB+"CrashMap.txt":updated,LIB+"BuildInfo.txt":info}
    control=(stage/"DEBIAN/control").read_bytes()
    assert control.count(("Version: "+BASE+"\n").encode())==1
    control=control.replace(("Version: "+BASE+"\n").encode(),("Version: "+NEW+"\n").encode())
    write_member(orig,"--ctrl-tarfile",tmp/"control.tar.xz",{"control":control})
    write_member(orig,"--fsys-tarfile",tmp/"data.tar.xz",delta)
    (tmp/"debian-binary").write_bytes(b"2.0\n")
    pkg=tmp/(NEW+".deb")
    sp.run(["ar","-D","rc",pkg.name,"debian-binary","control.tar.xz","data.tar.xz"],cwd=tmp,check=True)
    for flag,expected in [("--fsys-tarfile",set(delta)),("--ctrl-tarfile",{"control"})]:
        before,after=table(orig,flag),table(pkg,flag)
        assert before.keys()==after.keys()
        diff={norm(k) for k in before if before[k]!=after[k]}
        assert diff==expected,(flag,diff,expected)
        assert all(before[k][:5]==after[k][:5] for k in before)
        if flag=="--fsys-tarfile":
            beforepage=next(v[-1] for k,v in before.items() if norm(k)==LIB+"MacPageDots.dylib")
            afterpage=next(v[-1] for k,v in after.items() if norm(k)==LIB+"MacPageDots.dylib")
            assert beforepage==afterpage and b"MSBD-FolderGuard.txt" in afterpage and b"BLOCK" in afterpage
            print("B20B MacPageDots byte-identical:",hashlib.sha256(afterpage).hexdigest())
        print(flag,"only changed",sorted(diff))
    assert sp.check_output(["dpkg-deb","-f",pkg,"Version"],text=True).strip()==NEW
    dest=ROOT/"dist"/pkg.name
    dest.parent.mkdir(exist_ok=True)
    os.link(pkg,dest)
    print(dest,hashlib.sha256(dest.read_bytes()).hexdigest())
if __name__=="__main__":
    if len(sys.argv)!=2: raise SystemExit("Usage: python3 pack/package-handoff.py path/to/sideFix2.clean.deb")
    orig=Path(sys.argv[1]).resolve()
    verify(orig)
    with tempfile.TemporaryDirectory(dir=ROOT) as d:
        build(orig,Path(d))
