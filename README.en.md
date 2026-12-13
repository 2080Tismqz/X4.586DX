# X4.586DX

[简体中文](README.md) · [English](README.en.md)

A minimal 486DX/P5-class SoC for MicroPhase Mizar Z7 (Xilinx Zynq-7020 / `xc7z020clg400-2`), combining the integer-only [X4.586SX](https://github.com/2080Tismqz/X4.586SX) core and the standalone 80-bit hardware x87 FPU [i86767](https://github.com/2080Tismqz/i86767) with a 128 KiB on-chip BRAM L2 cache, direct AXI3 HP0 access to 128 MiB DDR3, 640×480@60Hz HDMI text console, UART, PIT 8254, PIC 8259 and bare-metal POST BIOS ROM.

## System overview

- **CPU (80 MHz, [X4.586SX](https://github.com/2080Tismqz/X4.586SX))**: `ao486`-derived 5-stage sequential microcode core with Pentium P5 integer/system ISA (`CPUID`, `RDTSC`, `RDMSR`/`WRMSR`, `CMPXCHG8B`, `CR4`, 4 MiB PSE large pages), 4-way 4 KiB TLB + 4-entry 4 MiB TLB, 64 KiB L1I, 256-entry BHT + 8-entry RAS, and 8-byte aligned `REP MOVSW/D & STOSW/D`.
- **FPU (40 MHz synchronous ÷2, [i86767](https://github.com/2080Tismqz/i86767))**: full 80-bit extended-precision x87 (16-DSP 64×64 multiplier, 0-ULP Radix-4 `FDIV`/`FSQRT` with `CW.PC` early-stop, 387/P5 transcendentals and serial BCD), with a 1-entry non-blocking command buffer for integer/FPU overlap and zero-CDC synchronous `BUFGCE` clocking.
- **Memory hierarchy (80 MHz)**: 128 KiB on-chip BRAM write-back unified L2 cache + 8-deep posted write buffer + native AXI3 HP0 master (270 LUTs, no SmartConnect overhead).
- **Minimal peripherals (PL)**: 80×30 HDMI 640×480@60Hz text display (isolated 25/125 MHz MMCM via dual-port BRAM), 16550 UART bridge, PIT 8254, PIC 8259, and AXI-Lite GP0 control/boot port.

## Status (v1.0)

Integer IPC on an `ao486`-like sequential microcode pipeline has reached its practical ceiling (~0.187 DMIPS/MHz on standard-libc Dhrystone 2.1). This repository archives the complete minimal Mizar Z7 host as v1.0.

## Measured reference (Mizar Z7 / XC7Z020-2)

- **Clocks**: CPU / L2 / HP0 `80 MHz`, x87 FPU `40 MHz` (synchronous ÷2), HDMI `25 / 125 MHz` (async isolated)
- **Typical routed utilization**: ~38k–40k / 53,200 Slice LUTs (~71–75%), ~12.5k FFs, 71.5 BRAM36, 20 DSP48E1
- **Hardware x87 throughput (40 MHz FPU, `RDTSC`)**:
  - `FADD + FMUL`: **10.93 MFLOPS**
  - `FDIV + FSQRT + FADD`: **1.41 MFLOPS**
  - `FPTAN + FPATAN`: **404.04 Kops/s**
  - `FDIV (PC=24b)`: **2.00 Mops/s**
  - `FDIV (64b) + 20 INC` concurrent: **1.00 M groups/s**
- **Integer and memory**:
  - Dhrystone 2.1 (`clang -march=i486 -O2 -fno-builtin`, benchmark functions `noinline`): ~12.3 DMIPS byte-loop, ~15.0 DMIPS (`~0.187 DMIPS/MHz`) with `REP MOVSD` + 32-bit `strcpy/strcmp`
  - Aligned 2 KiB string bursts: 2.74× on `REP MOVSW`, 1.99× on `REP STOSW`, 1.40× on `REP MOVSD`

## Build and release

Run Vivado 2026.1 from the repository root:

    vivado -mode batch -source vivado/build_v26.tcl

Prebuilt Mizar Z7 artifacts (`.bit`, `BOOT.bin`, timing/utilization reports) are attached on the Releases page.

## License

Built on upstream `ao486` (BSD-2-Clause notices retained in original source files). Released under [AGPL-3.0-only](LICENSE).
