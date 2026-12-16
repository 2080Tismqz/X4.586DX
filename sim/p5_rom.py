"""Generate a 16-bit reset ROM for the P5 SoC regression. No assembler required."""
from pathlib import Path
rom = bytearray()
def emit(code):
    rom.extend(bytes.fromhex(code))
def check(code, branch="74"):
    emit(code + " " + branch + " 05 b0 ee e6 80 f4")
emit("fa 31 c0 8e d0 bc 00 80 8e d8")  # cli, SS:SP=0:8000, DS=0
emit("66 9c 66 58 66 35 00002000 66 50 66 9d 66 9c 66 5b")
check("66 31 d8 66 a9 00002000")
emit("66 31 c0 0f a2")
check("66 83 f8 01")
check("66 81 fb 47656e75")
check("66 81 fa 696e6549")
check("66 81 f9 6e74656c")
emit("0f a2")
check("66 3d 2c050000")
check("66 81 fa 39010000")
emit("66 b8 14000000 0f 22 e0 0f 20 e3")
check("66 83 fb 14")
emit("66 b9 11000000 66 b8 78563412 66 ba 01020304 0f30 66 31 c0 66 31 d2 0f32")
check("66 3d 78563412")
check("66 81 fa 01020304")
emit("66 49 0f30 0f32")
check("66 81 fa 01020304")
emit("66 89 c3 0f31")
check("66 39 d8","77")  # unsigned above
emit("66 31 c0 66 31 d2 66 bb 44332211 66 b9 88776655")
emit("f0 0f c7 0e fc1f") # lock cmpxchg8b [0x1ffc]
check("")
emit("0f c7 0e fc1f")
check("","75")
check("66 39 d8")
check("66 39 ca")
# Real-mode exception handlers skip the faulting opcode and increment SI.
for vector,opcode in [(6,"0fc7c8"),(13,"0f22e0"),(13,"0f32")]:
    emit(f"c706 {vector*4:02x}00 0004 c706 {vector*4+2:02x}00 00f0")
    emit("31f6 66b801000000 66b9ff000000")
    emit("c706 0005 " + ("0200" if len(opcode)==4 else "0300"))
    emit(opcode)
    check("83fe01")
emit("db e3 d9 e8 d9 eb d8 f1") # fninit, fld1, fldpi, fdiv st0,st1
emit("43 "*20)
emit("9b df e0")
check("25 0038 3d 0030")
# Queue FLD1 behind FDIV. FWAIT must see both operations.
emit("d8 f1 d9 e8 9b df e0")
check("25 0038 3d 0028")
# 16-bit Real-Mode 94-byte FNSAVE / FRSTOR round-trip of 80-bit pi
emit("db e3 d9 eb dd 36 0022 9b df e0")
check("25 0038") # FNSAVE re-initializes TOP=0
emit("dd 26 0022 db 3e 8022 9b")
check("66 813e 8022 35c26821")
check("66 813e 8422 a2da0fc9")
check("813e 8822 0040")
# Mixed paging. PDE[0] maps 0..4 MiB, PDE[1] points at PT at 0x4000.
emit("66 c706 0030 87000000 66 c706 0430 03400000 66 c706 0040 03500000")
emit("66 b8 00300000 0f22d8 2e 0f0116 2806") # CR3, LGDT
emit("0f20c0 66 0d 01000080 0f22c0")
emit("ea 0005 0800")
rom.extend(bytes(0x400-len(rom)))
emit("55 89e5 50 a10005 014602 58 5d 46 cf")
rom.extend(bytes(0x500-len(rom)))
emit("b81000 8ed8 8ed0") # flat DS and SS
emit("67 66 c705 00004000 12345678") # store via 4 KiB alias
check("66 813e 0050 12345678") # read via 4 MiB identity page
emit("c606 0050 12")  # write through large page too
check("803e 0030 e7") # large page A+D
check("803e 0040 63") # small page A+D
# INVLPG on interior subpage (0x00100000) of 0..4 MiB PSE page must flush 4M TLB + subpages
emit("c606 0030 a7 67 0f013d 00001000 c606 0050 34")
check("803e 0030 e7") # re-walked PDE[0] and re-set D bit!
# 32-bit Protected-Mode 108-byte FNSAVE / FRSTOR round-trip of 80-bit pi
emit("dbe3 d9eb 66 dd36 0024 66 dd26 0024 db3e 8024 9b")
check("66 813e 8024 35c26821")
check("66 813e 8424 a2da0fc9")
check("813e 8824 0040")
# 16-bit #PF trap gate. Second page absent, handler checks the untouched
# low dword, installs the mapping and retries the same instruction.
emit("2e 0f011e 2e06 31f6 66 31 c0 66 31 d2")
emit("66 bb 11223344 66 b9 55667788")
emit("67 f0 0fc70d fc0f4000")
check("")
check("83fe01")
check("66 813e fc5f 11223344")
check("66 813e 0060 55667788")
# IRET into ring 3, keep IOPL=3 for diagnostic OUT only.
emit("6a23 680090 680230 6a1b 680009 cf")
rom.extend(bytes(0x600-len(rom)))
emit("0000000000000000 ffff00000f9b0000 ffff000000938f00")

emit("ffff00000ffb0000 ffff000000f38f00") # ring 3 CS, DS
emit("270000060f00 770000070f00") # GDTR, IDTR
rom.extend(bytes(0x768-len(rom)))
emit("000a 1b00 0087 0000")
emit("0008 0800 0087 0000")
rom.extend(bytes(0x800-len(rom)))
emit("55 89e5")
check("837e0202")  # supervisor RMW, page not present
check("66 833e fc5f 00")
emit("66 50 0f20d0")
check("66 3d 00104000") # CR2
emit("66 58 66 c706 0440 03600000 46 5d 83c402 cf")
rom.extend(bytes(0x900-len(rom)))
emit("b82300 8ed8 31f6 66 b910000000 0f31 0f32 0f30")
check("83fe03")
emit("b0 aa e6 80 ebfe")
rom.extend(bytes(0xa00-len(rom)))
emit("55 89e5")
check("837e0200") # #GP(0)
emit("83460402 46 5d 83c402 cf")
rom.extend(bytes(0xfff0-len(rom)))
emit("ea 0000 00f0")
rom.extend(bytes(65536-len(rom)))
Path("p5.hex").write_text("".join(f"{hi:02x}{lo:02x}\n" for lo,hi in zip(rom[::2],rom[1::2])))
