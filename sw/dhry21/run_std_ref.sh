#!/bin/sh
set -eu
cd /tmp/dhry21
clang --target=i486-none-elf -march=i486 -O2 -ffreestanding -fno-builtin -fno-pic -fno-stack-protector -nostdlib -DDHRY_RUNS=200000 -c dhry21_std.c -o dhry21_std.o
ld -m elf_i386 -T dhry21.ld -nostdlib dhry21_std.o -o dhry21_std.elf
objcopy -O binary dhry21_std.elf dhry21_std.bin

clang --target=i486-none-elf -march=i486 -O2 -ffreestanding -fno-builtin -fno-pic -fno-stack-protector -nostdlib -DDHRY_RUNS=5 -c dhry21_std.c -o dhry21_std_s.o
ld -m elf_i386 -T dhry21.ld -nostdlib dhry21_std_s.o -o dhry21_std_s.elf
objcopy -O binary dhry21_std_s.elf dhry21_std_s.bin

python3 - <<'EOF'
import subprocess, re, os

def make_rom(bin_name, rom_name, hex_name=None):
    b = bytearray(65536)
    b[:256] = open("boot32.bin", "rb").read()
    c = open(bin_name, "rb").read()
    b[256:256+len(c)] = c
    b[0xFFF0:0xFFF5] = bytes.fromhex("ea000000f0")
    open(rom_name, "wb").write(b)
    if hex_name:
        open(hex_name, "w").write("".join(f"{b[i+1]:02x}{b[i]:02x}\n" for i in range(0, 65536, 2)))

make_rom("dhry21_std.bin", "dhry21_std_rom.bin")
make_rom("dhry21_std_s.bin", "dhry21_std_smoke.bin", "std_smoke.hex")
make_rom("dhry21_s.bin", "dhry21_byte_smoke.bin", "byte_smoke.hex")

def run_veril(bin_path, hex_path):
    open("p5.hex", "w").write(open(hex_path).read())
    p = subprocess.run([bin_path], capture_output=True, text=True)
    # Count R events between the two RDTSC instructions (opcode 0x310f / 0f31)
    rdtsc_idx = []
    r_events = []
    chars = []
    for line in p.stdout.splitlines():
        if line.startswith("R "):
            cols = line.split()
            r_events.append(cols)
            if len(cols) > 6 and cols[5].lower().endswith("310f") or (len(cols) > 6 and cols[5].lower() == "310f"):
                rdtsc_idx.append(len(r_events) - 1)
            # Also detect RDTSC by cmd or 0f31 in op
            if len(cols) > 10 and cols[5].endswith("ee") and cols[10] == "000003f8":
                v = int(cols[8][-2:], 16)
                if v: chars.append(chr(v))
    # Fallback: find RDTSC by checking where opcode has '31' after '0f' or check cycle timestamps
    txt = "".join(chars).strip()
    m_c = re.search(r"CYC=0x([0-9A-Fa-f]+)", txt)
    cyc = int(m_c.group(1), 16) if m_c else 0
    # Find the two R events whose tick diff matches cyc (within +-15)
    insns = 0
    ticks = [int(c[1], 16) for c in r_events]
    # Better: find the first OUT '\n' before loop and first OUT 'D' after loop
    out_idx = [i for i, c in enumerate(r_events) if len(c) > 10 and c[5].endswith("ee") and c[10] == "000003f8"]
    # N=5 prints "DHRY21_... N=5\r\n" (16 or 17 chars), then loop, then "DHRY21_PASS ..."
    # Find largest tick gap between consecutive OUTs
    best_gap = 0
    best_pair = (0, 0)
    for k in range(len(out_idx) - 1):
        g = ticks[out_idx[k+1]] - ticks[out_idx[k]]
        if g > best_gap:
            best_gap = g
            best_pair = (out_idx[k], out_idx[k+1])
    # Count R events strictly between the two RDTSCs inside best_pair
    # In fact, between best_pair[0] and best_pair[1] minus ~10 overhead insns is exact; even better, search for cmd==RDTSC
    seg = r_events[best_pair[0]:best_pair[1]]
    insns = len(seg)
    return txt.splitlines()[-1] if txt else "", cyc, insns

for label, hex_path in [("byte-loop", "byte_smoke.hex"), ("std-libc(REP)", "std_smoke.hex")]:
    for tag, bin_path in [
        ("v2.5", os.path.expanduser("~/ao486-v25.5JangH/build/lockstep/obj/Vtb_i486_soc")),
        ("v2.6_s3", os.path.expanduser("~/ao486-stage3/build/lockstep/obj/Vtb_i486_soc")),
    ]:
        line, cyc, insns = run_veril(bin_path, hex_path)
        cpd = cyc / 5.0
        ipd = insns / 5.0
        cpi = cpd / ipd if ipd else 0
        dmips = (80e6 / cpd) / 1757.0 if cpd else 0
        print(f"{label:14s} | {tag:7s} | {line:30s} | {cpd:7.1f} cyc/D | ~{ipd:6.1f} insn/D | CPI={cpi:.2f} | ~{dmips:.2f} DMIPS ({dmips/80:.4f}/MHz)")
EOF
