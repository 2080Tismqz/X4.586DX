"""Separate finite-number and mixed-workload benchmark. Only --run changes the running board (volatile ROM)."""
from pathlib import Path
import re
import struct
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "sw"))
import asm8086

short = "--smoke" in sys.argv
if short and "--run" in sys.argv:
    raise SystemExit("Smoke ROM is simulation-only")
n = 8 if short else 25000
labels = ["bounded add/mul", "355/113 PC24", "355/113 PC64", "mixed integer",
          "tan/atan A", "tan/atan B", "355/113 PC53", "mixed integer B"]
code = """
        ORG 0000h
        CLI
        XOR AX, AX
        MOV SS, AX
        MOV DS, AX
        MOV ES, AX
        MOV SP, 7C00h
        CLD
        MOV WORD PTR [0700h], 355
        MOV WORD PTR [0702h], 113
        MOV WORD PTR [0704h], 0
        MOV WORD PTR [0706h], 3F00h
"""

def check80(bits):
    # Store as extended precision. Fail before sending the last marker.
    result = "        DB 219,62,16,7\n        WAIT\n"  # DB /7 [0710h]
    for k in range(5):
        result += check_word(f"WORD PTR [{0x710+2*k}]", (bits >> (16*k)) & 65535)
    return result

def check_word(operand, value):
    return f"        CMP {operand}, {value}\n        DB 116,5,176,238,230,128,244\n"

def ratio80(pc):
    # 355/113 is in [2,4). Round the significand to nearest, ties to even.
    q, r = divmod(355 << (pc-2), 113)
    q += (2*r > 113) or (2*r == 113 and q & 1)
    return (0x4000 << 64) | (q << (64-pc))

for i in range(1,9):
    code += f"        MOV AL, '{i}'\n        CALL putc\n"
    if i == 1:
        # x=(x+1)*0.5 with x0=1. Every intermediate is finite and exact.
        code += f"""
        FINIT
        DB 217,6,4,7
        FLD1
        FLD1
        MOV CX, {n}
.finite:
        FADD ST(0), ST(1)
        FMUL ST(0), ST(2)
        LOOP .finite
        WAIT
""" + check80(0x3fff8000000000000000)
    elif i in (2,3,7):
        pc, cw = {2:(24,127),3:(64,895),7:(53,639)}[i]
        code += f"""
        FINIT
        MOV WORD PTR [0708h], {cw}
        FLDCW WORD PTR [0708h]
        FILD WORD PTR [0702h]
        FILD WORD PTR [0700h]
        MOV CX, {n}
.div{i}:
        FLD ST(0)
        FDIV ST(0), ST(2)
        LOOP .pop{i}
        JMP .end{i}
.pop{i}:
        FSTP ST(0)
        JMP .div{i}
.end{i}:
        WAIT
""" + check80(ratio80(pc))
    elif i in (4,8):
        # Walk 128 words, read after writing, and branch on the loaded value.
        seed = 2381 if i == 4 else 31873
        x, total = seed, 0
        for _ in range(n):
            x = ((x << 1) | (x >> 15)) & 65535
            x ^= 0xb401
            total = ((total+x) if (x & 1) else (total ^ x)) & 65535
        code += f"""
        MOV BX, {seed}
        XOR SI, SI
        XOR DI, DI
        MOV CX, {n}
.mix{i}:
        ROL BX, 1
        XOR BX, 0B401h
        MOV [SI+1000h], BX
        MOV AX, [SI+1000h]
        TEST AX, 1
        JZ .even{i}
        ADD DI, AX
        JMP .next{i}
.even{i}:
        XOR DI, AX
.next{i}:
        ADD SI, 2
        AND SI, 254
        LOOP .mix{i}
""" + check_word("DI",total)
    else:
        pairs = (4 if i==5 else 68) if short else (5000 if i==5 else 25000)
        code += f"""
        FINIT
        MOV CX, {pairs}
.trig{i}:
        FLD1
        FPTAN
        FPATAN
        FSTP ST(0)
        LOOP .trig{i}
        WAIT
"""
code += """
        MOV AL, 'D'
        CALL putc
        MOV SI, 0600h
        MOV CX, 72
        MOV DX, 03F8h
.dump:
        LODSB
        OUT DX, AL
        LOOP .dump
        XOR AL, AL
        OUT DX, AL
.halt:
        HLT
        JMP .halt
putc:
        PUSH DX
        MOV DX, 03F8h
        OUT DX, AL
        POP DX
        RET
"""
# Every boundary occurs with DS=0. No live DX or AX across markers.
for i, marker in enumerate("12345678D"):
    address = 0x600 + 8*i
    pattern = f"MOV AL, '{marker}'"
    stamp = bytes.fromhex("0f31 66a3") + struct.pack("<H", address)
    stamp += bytes.fromhex("668916") + struct.pack("<H", address+4)
    code = code.replace(pattern, "DB " + ",".join(str(b) for b in stamp) + "\n        " + pattern)
_, binary, _ = asm8086.assemble(code)
rom = bytearray(65536)
rom[:len(binary)] = binary
rom[-16:-11] = bytes.fromhex("ea000000f0")
out = ROOT / "build"
out.mkdir(exist_ok=True)
if "--smoke" in sys.argv:
    Path("smoke.hex").write_text("".join(f"{hi:02x}{lo:02x}\n" for lo,hi in zip(rom[::2],rom[1::2])))
    sys.exit(0)
bench = out / "bench_v25_extra.bin"
bench.write_bytes(rom)
bios = out / "bios_v25_rom.bin"
bios.write_bytes(b"".join(struct.pack("<H", int(w,16)) for w in
                         (ROOT/"sw/bios_rom.hex").read_text().split()))
assert len(bios.read_bytes()) == 65536
print(f"Built {bench}, {len(binary)} code bytes")
if "--run" not in sys.argv:
    sys.exit(0)

tcl = out / "run_bench_v25_extra.tcl"
tcl.write_text("""
connect
configparams force-mem-accesses 1
targets -set -filter {name =~ "ARM Cortex-A9 MPCore #0"}
catch {stop}
targets -set -filter {name =~ "APU*"}
proc bootrom {path} {
    mwr -force 0x43C0000C 1
    after 20
    dow -data $path 0x43C10000
    mwr -force 0x43C0000C 4
    mwr -force 0x43C0000C 0
}
set failed [catch {
    bootrom {@BENCH@}
    set idx 0
    for {set n 0} {$n < 20000 && $idx < 82} {incr n} {
        if {[lindex [mrd -value -force 0x43C00000] 0] & 1} {
            set stamp [lindex [mrd -value -force 0x43C00030] 0]
            set v [expr {[lindex [mrd -value -force 0x43C00004] 0] & 255}]
            puts [format "RX %d %d %d" $idx $stamp $v]
            incr idx
        }
    }
} msg]
bootrom {@BIOS@}
targets -set -filter {name =~ "ARM Cortex-A9 MPCore #0"}
con
disconnect
if {$failed} {puts $msg; exit 1}
exit
""".replace("@BENCH@",bench.as_posix()).replace("@BIOS@",bios.as_posix()), encoding="ascii")
res = subprocess.run(["C:/AMDDesignTools/2026.1/Vivado/bin/xsdb.bat", str(tcl)],
                     capture_output=True,text=True,check=True)
rx = re.findall(r"RX (\d+) (\d+) (\d+)",res.stdout)
# TX pop is registered. First byte is stale, final OUT flushes the last data byte.
data = bytes(int(v) for _,_,v in rx[1:])
if len(data) != 81 or data[:9] != b"12345678D":
    raise RuntimeError("Incomplete benchmark stream: " + data.hex())
ticks = struct.unpack("<9Q", data[9:])
print("RDTSC raw:", ticks)
print("UART latch samples (diagnostic only):", [int(r[1]) for r in rx[:9]])
for i, name in enumerate(labels):
    delta = (ticks[i+1]-ticks[i]) % 2**64
    if not 0 < delta < 2**32:
        raise RuntimeError("TSC order")
    print(f"{name:23} {delta:12} cycles  {delta/80000:.3f} ms at 80 MHz")

pairs = ticks[6]-2*ticks[5]+ticks[4]
if pairs <= 0:
    raise RuntimeError("Invalid TAN/ATAN slope")
print(f"TAN/ATAN steady: {40000*80000/pairs:.3f} Kops/s")
