"""Instruction-boundary differential checks for the 16-bit directed ROMs."""
from pathlib import Path
from unicorn import Uc, UC_ARCH_X86, UC_MODE_16, UC_HOOK_MEM_WRITE
from unicorn.x86_const import *
from capstone import Cs, CS_ARCH_X86, CS_MODE_16
import sys

REG=[UC_X86_REG_EAX,UC_X86_REG_ECX,UC_X86_REG_EDX,UC_X86_REG_EBX,
     UC_X86_REG_ESP,UC_X86_REG_EBP,UC_X86_REG_ESI,UC_X86_REG_EDI]
FLAGS=UC_X86_REG_EFLAGS
BASE=0xf0000
ALL=0x277fd7
md=Cs(CS_ARCH_X86,CS_MODE_16)

def le(b): return int.from_bytes(b,'little')
def need(ok,msg):
    if not ok: raise ValueError(msg)

def compare(rom,trace):
    uc=Uc(UC_ARCH_X86,UC_MODE_16)
    uc.mem_map(0,0x200000)
    uc.mem_write(BASE,bytes(rom))
    get,put=uc.reg_read,uc.reg_write
    put(UC_X86_REG_CS,0xf000)
    put(REG[2],0x52c)
    put(FLAGS,2)
    put(UC_X86_REG_FPCW,0x37f)
    put(UC_X86_REG_FPTAG,0xffff)
    read=lambda a,n:le(uc.mem_read(a,n))
    def store(a,n,v):
        uc.mem_write(a,int(v%(1<<(8*n))).to_bytes(n,'little'))
    def write(a,n,v):
        expected.extend((a+i,(v>>(8*i))&255) for i in range(n))
    uc.hook_add(UC_HOOK_MEM_WRITE,lambda u,t,a,n,v,d:write(a,n,v))
    def push(v):
        sp=(get(REG[4])-2)&65535
        put(REG[4],sp)
        write(sp,2,v)
        store(sp,2,v)
    def pop():
        sp=get(REG[4])
        put(REG[4],(sp+2)&65535)
        return read(sp,2)
    def fp():
        sw=get(UC_X86_REG_FPSW)
        tw=get(UC_X86_REG_FPTAG)
        st=[]
        for i in range(8):
            slot=((sw>>11)+i)&7
            mant,exp=get(UC_X86_REG_FP0+slot)
            st.append(None if (tw>>(2*slot))&3==3 else (exp<<64)|mant)
        return [sw,get(UC_X86_REG_FPCW),tw,*st]
    def same(label,a,b):
        need(a==b,f"{label} got {a!r}, expected {b!r}")
    def fcheck(v,ref):
        for n,(a,b) in enumerate(zip(v,ref)):
            if b is not None: same(["SW","CW","TW"][n] if n<3 else f"ST{n-3}",hex(a),hex(b))
    actual,exceptions,results,queue=[],[],[],[]
    ip=0xfff0
    cs=0xf000
    cr={0:0x60000010,2:0,3:0,4:0}
    msr=dict.fromkeys([0,1,17,18,19],0)
    tsc=None
    gdt=idt=0
    cpl=0
    mask=ALL
    steps=stores=traps=sync=0
    end=False

    # Physical accesses for the identity and alias pages of this fixture.
    def translate(a,w):
        if not cr[0]>>31: return a
        pde=(cr[3]&~4095)+(a>>22)*4
        d=read(pde,4)
        if not d&1: return None
        if d&128 and cr[4]&16:
            store(pde,4,d|32|(64 if w else 0))
            return (d&0xffc00000)|(a&0x3fffff)
        store(pde,4,d|32)
        pte=(d&~4095)+((a>>12)&1023)*4
        p=read(pte,4)
        if not p&1: return None
        store(pte,4,p|32|(64 if w else 0))
        return (p&~4095)|(a&4095)

    desc="reset"
    for line in trace.splitlines():
        kind,*fields=line.split()
        if kind not in ("M","X","R","F","END"): continue
        tick,*v=[int(x,16) for x in fields]
        if kind=="M":
            a,data,be=v
            need(be in (1,3,7,15),"invalid write enable")
            actual.extend((a+i,(data>>(8*i))&255) for i in range(4) if be>>i&1)
            stores+=1
            continue
        if kind=="X":
            exceptions.append(tuple(v[:2]))
            continue
        if kind=="F":
            results.append(v)
            continue
        if kind=="END":
            same("POST",v[0],0xaa)
            end=True
            break
        start,front,next_ip,op,cmd,length=v[:6]
        regs=v[6:14]
        flags,busy=v[14:16]
        expected=[]
        try:
            code=rom[ip:ip+15]
            ins=next(md.disasm(code,ip,count=1),None)
            desc=code[:5].hex() if not ins else ins.mnemonic+" "+ins.op_str
            same("start",hex(start),hex(ip))
            size=ins.size if ins else 0
            dest=ip+size
            exc=None
            error=None
            def begins(s):return code.startswith(bytes.fromhex(s))
            def jump(selector,offset):
                nonlocal cs,cpl,dest
                cs=selector
                dest=offset
                if cr[0]&1:
                    cpl=cs&3
                    entry=gdt+(cs&~7)
                    same("code base",read(entry+2,3)|(read(entry+7,1)<<24),BASE)
                else: same("real CS",cs,0xf000)
            if begins("ea"):
                jump(le(code[3:5]),le(code[1:3]))
            elif begins("0fa2"):
                leaf=get(REG[0])
                vals={0:[1,0x6c65746e,0x49656e69,0x756e6547],1:[0x52c,0,0x139,0]}[leaf]
                for reg,val in zip(REG,vals): put(reg,val)
            elif begins("0f20") or begins("0f22"):
                r=(code[2]>>3)&7
                g=REG[code[2]&7]
                if cpl or (code[1]==0x22 and r==4 and get(g)&~0x14): exc=13
                elif code[1]==0x20: put(g,cr[r])
                else: cr[r]=get(g)
            elif begins("0f30") or begins("0f32") or begins("0f31"):
                n=16 if code[1]==49 else get(REG[1])
                if (cpl and (code[1]!=49 or cr[4]&4)) or (n!=16 and n not in msr): exc=13
                elif code[1]==48:
                    x=(get(REG[2])<<32)|get(REG[0])
                    if n==16: tsc=(tick,x)
                    else: msr[n]=x
                else:
                    # WRMSR takes effect on WB. RDTSC samples EX before WB.
                    x=tsc[1]+tick-tsc[0]-2 if n==16 else msr[n]
                    put(REG[0],x&0xffffffff)
                    put(REG[2],(x>>32)&0xffffffff)
            elif begins("2e0f01"):
                table=BASE+le(code[4:6])
                if code[3]==0x16: gdt=read(table+2,3)
                else: idt=read(table+2,3)
            elif cr[0]&1 and begins("8e"):
                sel=get(REG[code[1]&7])&65535
                same("data base",read(gdt+(sel&~7)+2,3),0)
                # Data and stack segments are flat in this fixture.
            elif begins("6766c705"):
                a,x=le(code[4:8]),le(code[8:12])
                write(a,4,x)
                store(translate(a,True),4,x)
            elif begins("0fc7c8"):
                exc=6
            elif begins("0fc70e") or begins("f00fc70e") or begins("67f00fc70d"):
                a=le(code[size-(4 if code[0]==0x67 else 2):size])
                pair=[translate(a+i,True) for i in (0,4)]
                if None in pair:
                    exc,error=14,2
                    cr[2]=a+pair.index(None)*4
                else:
                    old=[read(p,4) for p in pair]
                    match=old==[get(REG[0]),get(REG[2])]
                    put(FLAGS,(get(FLAGS)&~64)|(64 if match else 0))
                    for i,g in enumerate([REG[3],REG[1]]):
                        x=get(g) if match else old[i]
                        if not match: put(REG[i*2],x)
                        write(a+i*4,4,x)
                        store(pair[i],4,x)
            elif begins("cd"):
                need(not cr[0]&1,"software interrupt expects real mode")
                push(get(FLAGS))
                push(cs)
                push(dest)
                put(FLAGS,get(FLAGS)&~0x300)
                gate=code[1]*4
                jump(read(gate+2,2),read(gate,2))
            elif begins("cf"):
                off,sel,fl=pop(),pop(),pop()
                if cr[0]&1 and (sel&3)>cpl:
                    sp,ss=pop(),pop()
                    same("SS privilege",ss&3,sel&3)
                    put(REG[4],sp)
                jump(sel,off)
                put(FLAGS,(get(FLAGS)&0xffff0000)|fl)
                mask=ALL
            else:
                need(ins is not None,desc)
                if begins("c606") and cr[0]>>31: translate(le(code[2:4]),True)
                uc.emu_start(BASE+ip,0,count=1)
                dest=get(UC_X86_REG_EIP)&0xffff
                if ins.mnemonic in ("xor","or","test","and"): mask &= ~16
                if ins.mnemonic in ("add","sub","adc","sbb","cmp","inc","dec","neg","popfd"): mask=ALL
                if code[0] in range(0xd8,0xe0) and not begins("dfe0"):
                    queue.append(fp())
                if begins("9b") or begins("dfe0"):
                    # A younger ESC may already assert valid at WB. Only
                    # older issued operations are covered by this barrier.
                    need(len(results)>=len(queue),"outstanding older x87 operation")
                    fcheck(v[16:],fp())
                    sync+=1
            if exc is not None:
                same("faults",exceptions,[(exc,ip)])
                exceptions.clear()
                traps+=1
                size=0
                push(get(FLAGS))
                push(cs)
                push(ip)
                if cr[0]&1:
                    gate=idt+exc*8
                    push(error or 0)
                else: gate=exc*4
                jump(read(gate+2,2),read(gate,2))
            else: same("unexpected fault",exceptions,[])
            same("length",length,size)
            same("next EIP",hex(next_ip),hex(dest))
            for name,g,a in zip("eax ecx edx ebx esp ebp esi edi".split(),REG,regs):same(name,hex(a),hex(get(g)))
            same(f"EFLAGS/{mask:x}",hex(flags&mask),hex(get(FLAGS)&mask))
            same("writes",actual,expected)
            actual.clear()
            while results and queue: fcheck(results.pop(0),queue.pop(0))
            if not busy and not queue: fcheck(v[16:],fp())
            ip=dest
            steps+=1
        except Exception as ex:
            raise RuntimeError(f"event={steps} cycle={tick} ip={ip:x} {desc}: {ex}") from ex
    need(end and steps and not (actual or exceptions or queue or results),"incomplete trace")
    print(f"PASS events={steps} stores={stores} faults={traps} sync={sync}")

if __name__=="__main__":
    rom=b"".join(int(w,16).to_bytes(2,"little") for w in Path(sys.argv[1]).read_text().split())
    compare(rom,Path(sys.argv[2]).read_text())
