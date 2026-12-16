"""Build rev 2.4 benchmark. Only --run changes the running board (volatile ROM)."""
import ast
from pathlib import Path
import re
import struct
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "sw"))
import asm8086

# Reuse the six historical loops verbatim without executing the v2.3 JTAG script.
baseline = ast.parse(Path(__file__).with_name("run_benchmark_v23_jtag.py").read_text())
code = next(ast.literal_eval(n.value) for n in baseline.body if isinstance(n, ast.Assign)
            and getattr(n.targets[0], "id", None) == "bench_rom_asm")
code = code.split("        ; Done marker")[0] + """
        XOR AX, AX
        MOV DS, AX
        MOV AL, '7'
        CALL putc
        FINIT
        MOV WORD PTR [0500h], 007Fh
        FLDCW WORD PTR [0500h]
        FLD1
        FLDPI
        MOV CX, 50000
.b7:
        FDIV ST(0), ST(1)
        LOOP .b7
        WAIT
        MOV AL, '8'
        CALL putc
        FINIT
        FLD1
        FLDPI
        MOV CX, 50000
.b8:
        FDIV ST(0), ST(1)
""" + "        INC BX\n" * 20 + """
        LOOP .b8
        WAIT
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
if "--smoke" in sys.argv:
    code = re.sub(r"MOV (CX|DX|SI), (?:20|40|50|80|500|1000|4000|5000|50000|8192)\b", r"MOV \1, 2", code)
_, binary, _ = asm8086.assemble(code)
rom = bytearray(65536)
rom[:len(binary)] = binary
rom[-16:-11] = bytes.fromhex("ea000000f0")
out = ROOT / "build"
out.mkdir(exist_ok=True)
if "--smoke" in sys.argv:
    Path("smoke.hex").write_text("".join(f"{hi:02x}{lo:02x}\n" for lo,hi in zip(rom[::2],rom[1::2])))
    sys.exit(0)
bench = out / "bench_v24_rom.bin"
bench.write_bytes(rom)
bios = out / "bios_v24_rom.bin"
bios.write_bytes(b"".join(struct.pack("<H", int(w,16)) for w in
                         (ROOT/"sw/bios_rom.hex").read_text().split()))
assert len(bios.read_bytes()) == 65536
print(f"Built {bench}, {len(binary)} code bytes")
if "--run" not in sys.argv:
    sys.exit(0)

tcl = out / "run_bench_v24.tcl"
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
print("UART latch samples (diagnostic only):", [int(r[1]) for r in rx[:9]])
for i, name in enumerate(("ALU","MUL/DIV","ADD/MUL","DIV/SQRT/ADD","TAN/ATAN",
                          "Memory","FDIV PC24","FDIV PC64 + 20 INC")):
    delta = (ticks[i+1]-ticks[i]) % 2**64
    print(f"{name:23} {delta:12} cycles  {delta/80000:.3f} ms at 80 MHz")
