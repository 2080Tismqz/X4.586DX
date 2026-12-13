#!/bin/sh
set -eu
cd "$(dirname "$0")"
nasm -f bin boot32.asm -o boot32.bin
clang --target=i486-none-elf -march=i486 -O2 -ffreestanding -fno-builtin -fno-pic -fno-stack-protector -nostdlib -DDHRY_RUNS=200000 -c dhry21.c -o dhry21.o
ld -m elf_i386 -T dhry21.ld -nostdlib dhry21.o -o dhry21.elf
objcopy -O binary dhry21.elf dhry21.bin

clang --target=i486-none-elf -march=i486 -O2 -ffreestanding -fno-builtin -fno-pic -fno-stack-protector -nostdlib -DDHRY_RUNS=5 -c dhry21.c -o dhry21_s.o
ld -m elf_i386 -T dhry21.ld -nostdlib dhry21_s.o -o dhry21_s.elf
objcopy -O binary dhry21_s.elf dhry21_s.bin

python3 - <<'EOF'
def make_rom(bin_name, rom_name, hex_name=None):
    b = bytearray(65536)
    b[:256] = open("boot32.bin", "rb").read()
    c = open(bin_name, "rb").read()
    b[256:256+len(c)] = c
    b[0xFFF0:0xFFF5] = bytes.fromhex("ea000000f0")
    open(rom_name, "wb").write(b)
    if hex_name:
        open(hex_name, "w").write("".join(f"{b[i+1]:02x}{b[i]:02x}\n" for i in range(0, 65536, 2)))
    print(f"Built {rom_name} ({len(c)} bytes)")

make_rom("dhry21.bin", "dhry21_rom.bin")
make_rom("dhry21_s.bin", "dhry21_smoke.bin", "p5.hex")
EOF

~/ao486-stage3/build/lockstep/obj/Vtb_i486_soc > smoke.trc 2>&1 || true
head -n 25 smoke.trc
tail -n 10 smoke.trc
