#!/bin/sh
set -eu
cd /tmp/dhry21
python3 - <<'EOF'
import subprocess, re, os

for tag, bin_path in [
    ("v2.5", os.path.expanduser("~/ao486-v25.5JangH/build/lockstep/obj/Vtb_i486_soc")),
    ("exp1_bpred", os.path.expanduser("~/ao486-stage3/build/lockstep/obj/Vtb_i486_soc")),
]:
    p = subprocess.run([bin_path], capture_output=True, text=True)
    # Extract OUT 0x3F8 bytes (opcode 0xee at dx=0x03f8)
    chars = []
    for line in p.stdout.splitlines():
        if line.startswith("R "):
            cols = line.split()
            if len(cols) > 10 and cols[5].endswith("ee") and cols[10] == "000003f8":
                b = int(cols[8][-2:], 16)
                if b:
                    chars.append(chr(b))
    txt = "".join(chars).strip()
    m_n = re.search(r"N=(\d+)", txt)
    m_c = re.search(r"CYC=0x([0-9A-Fa-f]+)", txt)
    if m_n and m_c:
        n = int(m_n.group(1))
        cyc = int(m_c.group(1), 16)
        cpd = cyc / n
        dmips = (80e6 / cpd) / 1757.0
        print(f"{tag:12s}: {txt.splitlines()[-1]}  ({cpd:.2f} cyc/Dhry, ~{dmips:.2f} DMIPS @ 80MHz)")
    else:
        print(f"{tag:12s}: {txt!r}")
EOF
