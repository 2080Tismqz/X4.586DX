"""Run from the source tree, after python3 sim/lockstep/build.py."""
from pathlib import Path
from random import Random
import subprocess as sp
import sys,os
from check import compare

root=Path(__file__).resolve().parents[2]
os.chdir(root/"build/lockstep")

def image(code):
    assert len(code)<0xfff0
    return code.ljust(0xfff0,b'\0')+bytes.fromhex("ea000000f0")+bytes(11)

def mixed(seed):
    rng=Random(seed)
    b=bytearray.fromhex("fa31c08ed88ed0bc0080")
    def imm(x,n): b.extend(x.to_bytes(n,"little"))
    for i in [0,1,2,3,5,6,7]:
        b.extend([0x66,0xb8+i])
        imm(rng.getrandbits(32),4)
    for j in range(600):
        width=rng.choice([8,16,32])
        reglist=range(8) if width==8 else [0,1,2,3,5,6,7]
        dst,src=[rng.choice(reglist) for _ in range(2)]
        if j%3==0:
            if width==32: b.append(0x66)
            b.append((0xb0 if width==8 else 0xb8)+dst)
            imm(rng.choice([rng.getrandbits(width),0,1,2**width-1,2**(width-1)]),width//8)
        for op in [rng.choice([0,5]),rng.choice([2,3]),rng.choice([0,1,2,3,4,5,6,7])]:
            if width==32: b.append(0x66)
            b.extend([8*op+2+(width!=8),0xc0+8*dst+src])
            dst,src=src,dst
        b.extend([0x70+rng.randrange(16),1,0x40])
        if j%5==0:
            addr=0x2000+rng.randrange(1024)
            for op in (0x88,0x8a):
                if width==32: b.append(0x66)
                b.extend([op+(width!=8),6+8*dst])
                imm(addr,2)
        if j%20==0:
            b.extend(bytes.fromhex("b90300 40 83d300 83da00 e2f7"))
    return image(bytes(b)+bytes.fromhex("b0aae680ebfe"))

def nested():
    b=bytearray.fromhex("fa 31c0 8ed0 8ed8 bc0080")
    for v,a in ((0x30,0x300),(0x31,0x340),(6,0x380),(13,0x3c0)):
        b+=bytes.fromhex("c706")+(v*4).to_bytes(2,"little")+a.to_bytes(2,"little")
        b+=bytes.fromhex("c706")+(v*4+2).to_bytes(2,"little")+bytes.fromhex("00f0")
    # First trap while a nonblocking divide is still in flight. Then stack
    # two software interrupts, #UD and #GP before unwinding four frames.
    b+=bytes.fromhex("dbe3 d9e8 d9eb d8f1 0fc7c8 9b dfe0 cd30 9b dfe0 b0aa e680 ebfe")
    for a,s in [(0x300,"40 cd31 48 cf"),(0x340,"43 0fc7c8 4b cf"),
                (0x380,"55 89e5 83460203 9b dfe0 66b9ff000000 0f32 5d cf"),
                (0x3c0,"55 89e5 83460202 46 5d cf")]:
        b.extend(bytes(a-len(b)))
        b.extend(bytes.fromhex(s))
    return image(bytes(b))

def case(name):
    if name=="user-tsc":
        sp.run([sys.executable,root/"sim/p5_rom.py"],check=True)
        rom=b"".join(int(w,16).to_bytes(2,"little") for w in Path("p5.hex").read_text().split())
        def patch(src,dst):
            nonlocal rom
            a,b=bytes.fromhex(src),bytes.fromhex(dst)
            assert len(a)==len(b) and rom.count(a)==1
            rom=rom.replace(a,b)
        patch("66b8140000000f22e0","66b8100000000f22e0")
        patch("6683fb14","6683fb10")
        patch("0f310f320f3083fe03","0f310f320f3083fe02")
    elif name=="fp-sync":
        code=bytes.fromhex("fa31c08ed88ed0bc0080 dbe3 d9e8 d9e8 d8c1 d9c9 d8f1 43 43 dfe0")
        code+=bytes.fromhex("d9c9 d8f1 d9e8 46 9b dfe0 dbe3 9b dfe0 b0aae680ebfe")
        rom=image(code)
    elif name=="mem":
        code=bytearray.fromhex("fa31c08ed88ed0bc0080")
        for i in range(128):
            a=(0x2fc0+i).to_bytes(2,"little")
            for prefix,store,load in [("","a2","a0"),("","a3","a1"),("66","a3","a1")]:
                code+=bytes.fromhex("66b8")+(0x11223344+i).to_bytes(4,"little")
                code+=bytes.fromhex(prefix+store)+a+bytes.fromhex(prefix+load)+a
                code+=bytes.fromhex("660306")+a
        rom=image(code+bytes.fromhex("b0aae680ebfe"))
    elif name in ["ipc","p5"]:
        sp.run([sys.executable,root/f"sim/{name}_rom.py"],check=True)
        rom=b"".join(int(w,16).to_bytes(2,"little") for w in Path(name+".hex").read_text().split())
    elif name=="nested": rom=nested()
    else: rom=mixed(int(name))
    Path(name+".bin").write_bytes(rom)
    Path("p5.hex").write_text("".join(f"{h:02x}{l:02x}\n" for l,h in zip(rom[::2],rom[1::2])))
    trace=Path(name+".trace")
    with trace.open("w") as out:
        sp.run(["./obj/Vtb_i486_soc"],stdout=out,timeout=90,check=True)
    print(name,end=" ",flush=True)
    compare(rom,trace.read_text())

for name in sys.argv[1:] or ["p5","ipc","nested","user-tsc","fp-sync","mem",*map(str,range(241,273))]:
    case(name)
