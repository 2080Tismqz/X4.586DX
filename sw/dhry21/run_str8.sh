#!/bin/sh
set -eu
cd /tmp/dhry21
clang --target=i486-none-elf -march=i486 -O2 -ffreestanding -fno-builtin -fno-pic -fno-stack-protector -nostdlib -c test_str8.c -o test_str8.o
ld -m elf_i386 -T dhry21.ld -nostdlib test_str8.o -o test_str8.elf
objcopy -O binary test_str8.elf test_str8.bin
python3 - <<'EOF'
import subprocess, os
b = bytearray(65536)
b[:256] = open("boot32.bin", "rb").read()
c = open("test_str8.bin", "rb").read()
b[256:256+len(c)] = c
b[0xFFF0:0xFFF5] = bytes.fromhex("ea000000f0")
open("p5.hex", "w").write("".join(f"{b[i+1]:02x}{b[i]:02x}\n" for i in range(0, 65536, 2)))

for tag, bin_path in [
    ("v2.5", os.path.expanduser("~/ao486-v25.5JangH/build/lockstep/obj/Vtb_i486_soc")),
    ("exp2_str8", os.path.expanduser("~/ao486-stage3/build/lockstep/obj/Vtb_i486_soc")),
]:
    p = subprocess.run([bin_path], capture_output=True, text=True)
    chars = []
    for line in p.stdout.splitlines():
        if line.startswith("R "):
            cols = line.split()
            if len(cols) > 10 and cols[5].endswith("ee") and cols[10] == "000003f8":
                v = int(cols[8][-2:], 16)
                if v: chars.append(chr(v))
    print(f"{tag:10s}: {''.join(chars).strip()}")
EOF
