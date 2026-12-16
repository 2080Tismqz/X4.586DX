"""Run standard C Dhrystone 2.1 (N=200000) on the live Mizar Z7 board via JTAG volatile ROM."""
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
XSDB = r"C:\AMDDesignTools\2026.1\Vivado\bin\xsdb.bat"
rom_bin = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else (ROOT / "build" / "dhry21_rom.bin")
bios_bin = ROOT / "build" / "bios_v2_rom.bin"

if not bios_bin.exists():
    words = [int(l.strip(), 16) for l in (ROOT / "sw" / "bios_rom.hex").read_text().splitlines() if l.strip()]
    b = bytearray()
    for w in words:
        b.append(w & 0xFF)
        b.append((w >> 8) & 0xFF)
    bios_bin.write_bytes(b)

tcl = "\n".join([
    "connect",
    "configparams force-mem-accesses 1",
    'targets -set -filter {name =~ "ARM Cortex-A9 MPCore #0"}',
    "catch {stop}",
    'targets -set -filter {name =~ "APU*"}',
    "mwr -force 0x43C0000C 1",
    "after 20",
    f"dow -data {rom_bin.as_posix()} 0x43C10000",
    "mwr -force 0x43C0000C 4",
    "mwr -force 0x43C0000C 0",
    "set out {}",
    "set idx 0",
    "set nl 0",
    "set t 0",
    "while {$t < 2000} {",
    "    set s [lindex [mrd -value -force 0x43C00000] 0]",
    "    if {($s & 0x1) != 0} {",
    "        set v [expr {[lindex [mrd -value -force 0x43C00004] 0] & 0xFF}]",
    "        if {$idx > 0} {",
    "            if {$v == 0} break",
    "            lappend out $v",
    "            if {$v == 10} { incr nl; if {$nl >= 2} break }",
    "        }",
    "        incr idx",
    "    } else {",
    "        after 10",
    "        incr t",
    "    }",
    "}",
    'puts "RAW_BYTES: $out"',
    "mwr -force 0x43C0000C 1",
    "after 20",
    f"dow -data {bios_bin.as_posix()} 0x43C10000",
    "mwr -force 0x43C0000C 4",
    "mwr -force 0x43C0000C 0",
    'targets -set -filter {name =~ "ARM Cortex-A9 MPCore #0"}',
    "con",
    "disconnect",
    "exit",
]) + "\n"

tcl_path = ROOT / "build" / "run_dhry21_jtag.tcl"
tcl_path.write_text(tcl, encoding="ascii")
res = subprocess.run([XSDB, str(tcl_path)], capture_output=True, text=True)
raw = res.stdout + "\n" + res.stderr
m = re.search(r"RAW_BYTES:\s*([0-9 ]*)", raw)
if not m:
    print("No output captured:\n", raw)
    sys.exit(1)
bs = bytes(int(x) for x in m.group(1).split() if x)
text = bs.decode("ascii", errors="replace")
print(text.strip())

m_n = re.search(r"N=(\d+)", text)
m_c = re.search(r"CYC=0x([0-9A-Fa-f]+)", text)
if m_n and m_c and "DHRY21_PASS" in text:
    runs = int(m_n.group(1))
    cyc = int(m_c.group(1), 16)
    freq_hz = 80_000_000.0
    sec = cyc / freq_hz
    dhry_per_sec = runs / sec
    dmips = dhry_per_sec / 1757.0
    dmips_per_mhz = dmips / 80.0
    cyc_per_dhry = cyc / runs
    print(f"Runs           : {runs:,}")
    print(f"Cycles @ 80MHz : {cyc:,} ({sec:.4f} s, {cyc_per_dhry:.2f} cyc/Dhrystone)")
    print(f"Dhrystones/sec : {dhry_per_sec:,.1f}")
    print(f"DMIPS (VAX)    : {dmips:.2f} DMIPS")
    print(f"DMIPS/MHz      : {dmips_per_mhz:.4f} DMIPS/MHz")
else:
    sys.exit(1)
