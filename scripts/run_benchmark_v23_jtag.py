#!/usr/bin/env python3
"""
run_benchmark_v23_jtag.py - Cycle-accurate 6-item live hardware benchmark for Mizar Z7 rev 2.3
(ao486 @ 80 MHz + 64 KB L1I + 128 KB L2 + 8-deep Write Buffer + 40 MHz 16-DSP Radix-4 8087).
"""

import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(r"c:\ZYNQ7020-i8086")
sys.path.insert(0, str(ROOT / "sw"))
import asm8086

XSDB = r"C:\AMDDesignTools\2026.1\Vivado\bin\xsdb.bat"
CLK_HZ = 80_000_000.0

bench_rom_asm = r"""
        ORG 0000h
start:
        CLI
        XOR AX, AX
        MOV SS, AX
        MOV SP, 7C00h
        MOV DS, AX
        MOV ES, AX
        CLD

        ; --- Benchmark 1: Integer ALU (1,000,000 ops: 100k x 10 insns) ---
        MOV AL, '1'
        CALL putc
        MOV DX, 20
.b1_out:
        MOV CX, 5000
        XOR AX, AX
        MOV BX, 1235h
.b1_in:
        ADD AX, BX
        XOR AX, CX
        ADD AX, 0007h
        INC AX
        DEC AX
        ADD BX, AX
        SUB BX, CX
        OR  AX, 0001h
        AND BX, 7FFFh
        LOOP .b1_in
        DEC DX
        JNZ .b1_out

        ; --- Benchmark 2: 16-bit MUL + DIV (100,000 pairs = 200,000 ops) ---
        MOV AL, '2'
        CALL putc
        MOV SI, 20
.b2_out:
        MOV CX, 5000
.b2_in:
        MOV AX, 12345
        MOV BX, 67
        MUL BX
        MOV BX, 89
        DIV BX
        LOOP .b2_in
        DEC SI
        JNZ .b2_out

        ; --- Benchmark 3: 80-bit FPU FADD + FMUL (500,000 FLOPs: 50k pairs) ---
        MOV AL, '3'
        CALL putc
        FINIT
        FLDPI
        FLD1
        MOV DX, 50
.b3_out:
        MOV CX, 5000
.b3_in:
        FADD ST(0), ST(1)
        FMUL ST(0), ST(1)
        LOOP .b3_in
        DEC DX
        JNZ .b3_out
        WAIT

        ; --- Benchmark 4: 80-bit FPU FDIV + FSQRT + FADD (150,000 FLOPs: 10k x 3) ---
        MOV AL, '4'
        CALL putc
        FINIT
        FLDPI
        FLD1
        FADD ST(0), ST(1)
        MOV DX, 50
.b4_out:
        MOV CX, 1000
.b4_in:
        FDIV ST(0), ST(1)
        FSQRT
        FADD ST(0), ST(1)
        LOOP .b4_in
        DEC DX
        JNZ .b4_out
        WAIT

        ; --- Benchmark 5: 80-bit FPU FPTAN + FPATAN (50,000 ops: 5k pairs) ---
        MOV AL, '5'
        CALL putc
        FINIT
        MOV DX, 50
.b5_out:
        MOV CX, 500
.b5_in:
        FLD1
        FPTAN
        FPATAN
        FSTP ST(0)
        LOOP .b5_in
        DEC DX
        JNZ .b5_out
        WAIT

        ; --- Benchmark 6: Memory-Intensive (20 x 16KB REP MOVSW = 320 KB copy + 80k PUSH/POP) ---
        MOV AL, '6'
        CALL putc
        MOV AX, 1000h
        MOV DS, AX
        MOV AX, 2000h
        MOV ES, AX
        MOV DX, 80
.b6_copy:
        XOR SI, SI
        XOR DI, DI
        MOV CX, 8192            ; 8192 words = 16 KB per iteration
        REP MOVSW
        DEC DX
        JNZ .b6_copy

        MOV DX, 40
.b6_stk:
        MOV CX, 4000
.b6_stk_in:
        PUSH AX
        PUSH BX
        POP BX
        POP AX
        LOOP .b6_stk_in
        DEC DX
        JNZ .b6_stk

        ; Done marker + CRLF flush
        MOV AL, 'D'
        CALL putc
        MOV AL, 13
        CALL putc
        MOV AL, 10
        CALL putc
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

base_org, code_bytes, _ = asm8086.assemble(bench_rom_asm)
rom = bytearray(b'\x90' * 65536)
rom[base_org:base_org + len(code_bytes)] = code_bytes
rom[0xFFF0:0xFFF5] = bytes([0xEA, 0x00, 0x00, 0x00, 0xF0])

bench_rom_bin = ROOT / "build" / "bench_v23_rom.bin"
bench_rom_bin.write_bytes(rom)

bios_words = [int(line.strip(), 16) for line in (ROOT / "sw" / "bios_rom.hex").read_text().splitlines() if line.strip()]
bios_bin = bytearray()
for w in bios_words:
    bios_bin.append(w & 0xFF)
    bios_bin.append((w >> 8) & 0xFF)
bios_rom_bin = ROOT / "build" / "bios_v2_rom.bin"
bios_rom_bin.write_bytes(bios_bin)

tcl_lines = [
    'connect',
    'configparams force-mem-accesses 1',
    'targets -set -filter {name =~ "ARM Cortex-A9 MPCore #0"}',
    'catch {stop}',
    'targets -set -filter {name =~ "APU*"}',
    'mwr -force 0x43C0000C 1',
    'after 20',
    f'dow -data {bench_rom_bin.as_posix()} 0x43C10000',
    'mwr -force 0x43C0000C 4',
    'mwr -force 0x43C0000C 0',
    'set idx 0',
    'set t 0',
    'while {$t < 20000} {',
    '    set s [lindex [mrd -value -force 0x43C00000] 0]',
    '    if {($s & 0x1) != 0} {',
    '        set cnow [lindex [mrd -value -force 0x43C00028] 0]',
    '        set v [expr {[lindex [mrd -value -force 0x43C00004] 0] & 0xFF}]',
    '        puts [format "PULSE %d %u 0x%02X" $idx $cnow $v]',
    '        incr idx',
    '        if {$idx >= 8} break',
    '    } else {',
    '        incr t',
    '    }',
    '}',
    'mwr -force 0x43C0000C 1',
    'after 20',
    f'dow -data {bios_rom_bin.as_posix()} 0x43C10000',
    'mwr -force 0x43C0000C 4',
    'mwr -force 0x43C0000C 0',
    'targets -set -filter {name =~ "ARM Cortex-A9 MPCore #0"}',
    'con',
    'disconnect',
    'exit',
]

tcl_path = ROOT / "build" / "run_bench_v23_jtag.tcl"
tcl_path.write_text("\n".join(tcl_lines) + "\n", encoding="ascii")

res = subprocess.run([XSDB, str(tcl_path)], capture_output=True, text=True)
out = res.stdout + "\n" + res.stderr

pulses = []
for m in re.finditer(r"PULSE\s+(\d+)\s+(\d+)", out):
    pulses.append(int(m.group(2)))

if len(pulses) < 7:
    print("Benchmark did not complete. Raw output:")
    print(out)
    sys.exit(1)

def delta_cyc(i, j):
    return (pulses[j] - pulses[i]) & 0xFFFFFFFF

c1 = delta_cyc(0, 1)
c2 = delta_cyc(1, 2)
c3 = delta_cyc(2, 3)
c4 = delta_cyc(3, 4)
c5 = delta_cyc(4, 5)
c6 = delta_cyc(5, 6)

print("=== Mizar Z7 (XC7Z020) rev 2.3 LIVE HARDWARE BENCHMARK (80 MHz ao486 + 64KB L1I + 128KB L2 + 40 MHz 16-DSP 8087) ===")
print(f"1. 80486 Integer ALU (1,000,000 insns):        {c1:10d} cyc | {c1/CLK_HZ*1000:8.2f} ms | {1_000_000/(c1/CLK_HZ)/1e6:6.2f} MIPS   ({c1/1_000_000:5.2f} cyc/insn)")
print(f"2. 80486 16-bit MUL+DIV (200,000 ops):         {c2:10d} cyc | {c2/CLK_HZ*1000:8.2f} ms | {200_000/(c2/CLK_HZ)/1e3:6.2f} Kops/s ({c2/200_000:5.2f} cyc/op)")
print(f"3. 8087  80-bit FADD+FMUL (500,000 FLOPs):     {c3:10d} cyc | {c3/CLK_HZ*1000:8.2f} ms | {500_000/(c3/CLK_HZ)/1e6:6.2f} MFLOPS ({c3/500_000:5.2f} cyc/FLOP)")
print(f"4. 8087  80-bit FDIV+FSQRT+FADD (150,000 FLOP): {c4:10d} cyc | {c4/CLK_HZ*1000:8.2f} ms | {150_000/(c4/CLK_HZ)/1e3:6.2f} KFLOPS ({c4/150_000:5.2f} cyc/FLOP)")
print(f"5. 8087  FPTAN+FPATAN (50,000 ops):            {c5:10d} cyc | {c5/CLK_HZ*1000:8.2f} ms | {50_000/(c5/CLK_HZ)/1e3:6.2f} Kops/s ({c5/50_000:5.2f} cyc/op)")
# 320 KB read + 320 KB write (REP MOVSW) + 160 KB write + 160 KB read (80k PUSH/POP) = 960 KB total memory traffic
mem_mb = (1280 * 2 + 640 * 2) / 1024.0
print(f"6. Memory-Intensive (1.28MB memcpy+320k P/P):    {c6:10d} cyc | {c6/CLK_HZ*1000:8.2f} ms | {mem_mb/(c6/CLK_HZ):6.2f} MB/s   (3.84 MB R+W)")
