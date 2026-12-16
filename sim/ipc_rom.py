"""Self-check the exact v2.4 ALU loop plus directed RAW and partial-write cases."""
from pathlib import Path
import struct

code = bytearray()
def emit(x):
    code.extend(bytes.fromhex(x))
def expect(op, value, width=2):
    emit(op)
    code.extend(value.to_bytes(width, "little"))
    emit("74 05 b0 ee e6 80 f4")

emit("fa 31 c0 8e d0 bc 007c 8e d8 8e c0 fc")
# Keep offsets identical to bench_v24_rom.bin, including the LOOP target.
emit("90 "*(29-len(code)))
emit("ba 0100 b9 8000 31 c0 bb 3512")
assert len(code)==0x28
emit("01d8 31c8 83c007 40 48 01c3 29cb 83c801 81e3ff7f e2ea")
a,b=0,0x1235
for c in range(128,0,-1):
    a=(((a+b)&65535)^c)+7 & 65535
    b=(b+a-c)&32767
    a|=1
expect("3d",a)
expect("81fb",b)
expect("81f9",0)
# Newest writer wins, both operands dependent. Preserve upper half across AX.
emit("66b8 ffff3412 40 40 01c0 66 83c0 01")
expect("66 3d",0x12340003,4)
emit("b4ff 40 04ff 40")
expect("66 3d",0x1234ff04,4)
# Independent sources from EX and WB, then a read of a register stored to RAM.
emit("66 31c0 66 31db 66 40 66 43 66 03c3 66 01c3 66 891e 0020 66 0306 0020")
expect("66 3d",5,4)
# CMP must not forward a subtraction. ADC must observe carry from prior ADD.
emit("b8 ffff 83c0 01 83d0 02 83f8 07 40")
expect("3d",4)
# Fixed-seed mixed-width chains. Check all eight registers after each block.
from random import Random
rng = Random(241)
regs = [rng.getrandbits(32) for _ in range(8)]
for i, v in enumerate(regs):
    code.extend([0x66, 0xb8+i])
    code.extend(v.to_bytes(4, "little"))
for block in range(8):
    dst = block
    for j in range(40):
        src = dst
        dst = rng.randrange(8) if j % 3 else src
        wide = rng.randrange(2)
        mask = 0xffffffff if wide else 0xffff
        if wide:
            code.append(0x66)
        a, b = regs[dst], regs[src]
        op = rng.choice([0, 1, 4, 5, 6, 8, 9])
        if op >= 8:
            code.append((0x40 if op == 8 else 0x48)+dst)
            v = a+1 if op == 8 else a-1
        else:
            if j % 5 == 0:
                b = rng.randrange(-128,128)
                code.extend([0x83, 0xc0+8*op+dst, b & 255])
            elif j % 2:
                code.extend([8*op+3, 0xc0+8*dst+src])
            else:
                code.extend([8*op+1, 0xc0+8*src+dst])
            v = {0:a+b, 1:a|b, 4:a&b, 5:a-b, 6:a^b}[op]
        regs[dst] = (a & ~mask) | (v & mask)
    for i, v in enumerate(regs):
        expect(f"66 81 {0xf8+i:02x}",v,4)
emit("b0 aa e6 80 f4")
code.extend(bytes(0xfff0-len(code)))
emit("ea 0000 00f0")
code.extend(bytes(65536-len(code)))
Path("ipc.hex").write_text("".join(f"{w:04x}\n" for w, in struct.iter_unpack("<H",code)))
