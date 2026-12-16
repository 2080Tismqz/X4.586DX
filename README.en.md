# X4.586DX

[简体中文](README.md) · [English](README.en.md)

A Pentium P5 (i586) compatible SoC for the MicroPhase（微相）Mizar Z7 board (Xilinx Zynq-7020 / `xc7z020clg400-2`).

Version 2.0 replaces v1.0's `ao486`-derived sequential microcode integer core ([X4.586SX](https://github.com/2080Tismqz/X4.586SX)) with an 8-stage pipelined integer core built on [TetriumSX](https://github.com/ZbuntowanyKamulec/Tetrium), adds full Pentium P5 integer and system ISA support, and fuses the 80-bit hardware x87 FPU [i86767](https://github.com/2080Tismqz/i86767) directly into the CPU's M/E/W pipeline and 32 KiB dual-bank L1 data cache. The SoC includes a 128 KiB on-chip BRAM L2 cache, direct AXI3 `S_AXI_HP0` access to 128 MiB DDR3, 640×480@60Hz HDMI text console, 16550 UART, PIT 8254, PIC 8259A, and a bare-metal POST BIOS ROM.

## v2.0 Architecture

- **Integer & system core (80 MHz, TetriumSX + Pentium P5 ISA)**:
  - Built on upstream `Tetrium`'s integer pipeline (`F1–F2 / D1–D2 / A1–A2 / M / E / W`, excluding upstream `tetrium_fpu.sv`), configured with a 16 KiB 4-way L1I, 32 KiB 8-way dual-bank L1D, 1024-entry 4-way BRAM L2 TLB, and 2-way BTB + gshare + indirect target cache + 8-entry RAS.
  - **Pentium P5 (P54C) extensions**: `EFLAGS.ID` (bit 21), `CPUID` (`"GenuineIntel"`, signature `0x0000052C`, exact implemented feature mask `0x00000139`: `FPU|PSE|TSC|MSR|CX8`), `LOCK CMPXCHG8B m64` (with cross-4 KiB-page write-permission pre-check and clean `#PF` restart), 64-bit `RDTSC` (honoring `CR4.TSD` in Ring 3), `RDMSR`/`WRMSR` (`0x00, 0x01, 0x10..0x13`), `CR4` (writable mask `0x14`), and a dedicated 4-entry fully-associative **4 MiB `PSE` large-page TLB** (`PDE.PS=1` single-level walk, atomic `A/D` writeback, and subpage `INVLPG` invalidation).
- **Deeply fused 80-bit hardware x87 FPU (40 MHz synchronous ÷2, [i86767](https://github.com/2080Tismqz/i86767))**:
  - Coupled directly to `tetrium_exec` via `tetrium_i86767_fusion.sv` (`DIRECT_MEM=1`): the CPU frontend and AGU/MMU handle `ESC`/`WAIT` decoding, segment/page permission checks, and single-cycle 80-bit operand loads/stores through the 32 KiB L1 D-cache.
  - Retains the 16-`DSP48E1` 64×64 pipelined multiplier, 0-ULP Radix-4 `FDIV`/`FSQRT` with `CW.PC` (`24/53/64-bit`) dynamic early-stop, full 387/P5 transcendentals, serial BCD, all four 16/32-bit real and protected `FLDENV`/`FNSTENV`/`FRSTOR`/`FNSAVE` layouts, `#NM`/`#MF`/`FERR#`/`IGNNE#` (port `0xF0`), and a non-blocking lookahead command queue for concurrent integer and FPU execution.
- **Memory & minimal peripherals (80 MHz / isolated pixel clocks)**:
  - 32-bit pipelined Wishbone B4 bridge (16-entry registered ack queue + `DOA_REG=1` 1-word/cycle burst BIOS ROM) → 128 KiB on-chip BRAM write-through L2 cache + 8-deep posted write buffer → native AXI3 master directly driving Zynq PS7 `S_AXI_HP0` (maintaining hardware DDR3 coherence with ARM / SD0).
  - 80×30 HDMI 640×480@60Hz text display (isolated 25/125 MHz MMCM via dual-port BRAM), 16550 UART bridge, PIT 8254, PIC 8259A, and GP0 AXI-Lite control/boot interface (`SoC ID = 0x80486087`).

## Routed FPGA Utilization & Timing (Vivado 2026.1, MicroPhase Mizar Z7 / `xc7z020clg400-2`)

| Metric | `X4.586DX v1.0` (`X4.586SX` + `i86767`) | `X4.586DX v2.0` (`TetriumSX+P5` + fused `i86767`) | Delta |
|---|---|---|---|
| Slice LUTs (of 53,200) | 39,188 (73.66%) | **39,375 (74.01%)** | +187 LUTs |
| Slice Registers (of 106,400) | 12,860 (12.09%) | **17,250 (16.21%)** | +4,390 FFs |
| Block RAM Tiles (of 140) | 71.5 (51.07%) | **92.5 (66.07%, 73×RAMB36 + 39×RAMB18)** | +21.0 BRAMs (48 KiB L1 + BTB/TLB/ucode) |
| DSP48E1 (of 220) | 20 (4 CPU + 16 FPU) | **20 (4 CPU + 16 FPU)** | Unchanged |
| `clk_fpga_0` (80 MHz) slow-corner slack | WNS `+0.000 ns` / WHS `+0.081 ns` | **WNS `+0.279 ns` / WHS `+0.100 ns`** (TNS/THS = 0) | 0 violations |
| `fpu_clk` (40 MHz) slow-corner slack | WNS `+3.540 ns` / WHS `+0.126 ns` | **WNS `+3.188 ns` / WHS `+0.105 ns`** (TNS/THS = 0) | 0 violations |
| Inter-clock (`80 ↔ 40 MHz`) setup slack | `+1.060 ns` / `+2.252 ns` | **`+1.175 ns` / `+2.624 ns`** | Zero-CDC synchronous `BUFGCE` |

Routed LUT breakdown in v2.0: `tetrium_core` integer pipeline `21,470` LUTs (`u_exec` 9,952, `u_dec` 3,270, `u_agu` 2,832, `u_fetch` 1,931, `u_mem` 1,643, `u_mmu` 1,363, `u_biu` 289, `u_wb` 219), `i86767` FPU + fusion wrapper `16,205` LUTs, `l2_cache_axi` `278` LUTs, and remaining SoC bridge/peripherals `1,422` LUTs.

## Live Mizar Z7 Board Benchmarks (`RDTSC` @ 80 MHz CPU / 40 MHz FPU, `POST = 0xAA`)

| Benchmark | `X4.586DX v1.0` | `X4.586DX v2.0` | Speedup |
|---|---|---|---|
| 1. Integer ALU loop (1M insns) | `1,600,461` cyc — 49.99 MIPS (`0.625 IPC`) | **`1,004,376` cyc — 79.65 MIPS (`0.996 IPC`)** | **+59.3%** (peak loop `1.000 IPC`) |
| 2. 16-bit `MUL + DIV` (200k ops) | `3,100,412` cyc — 5.16 Mops/s | **`2,800,164` cyc — 5.71 Mops/s** | **+10.7%** |
| 3. 80-bit `FADD + FMUL` (500k FLOPs) | `3,179,222` cyc — 12.58 MFLOPS | **`3,178,619` cyc — 12.58 MFLOPS** (finite steady 10.61 MFLOPS) | Same (40 MHz FPU bound) |
| 4. 80-bit `FDIV + FSQRT + FADD` (150k FLOPs) | `8,500,086` cyc — 1.412 MFLOPS | **`8,500,076` cyc — 1.412 MFLOPS** | Same |
| 5. 80-bit `FPTAN + FPATAN` (50k ops) | `9,900,065` cyc — 404.04 Kops/s | **`9,800,046` cyc — 408.16 Kops/s** | **+1.0%** |
| 6. Memory copy & stack (`3.93 MB` `REP MOVSW` + stack) | `10,684,413` cyc — 29.44 MB/s | **`5,571,504` cyc — 56.46 MB/s** | **+91.8% (1.92×)** |
| 7. Single-precision `FDIV` (`CW.PC=24b`, 50k ops) | `2,000,150` cyc — 2.00 Mops/s | **`2,000,234` cyc — 2.00 Mops/s** | Same |
| 8. `FDIV (64b) + 20 INC` concurrent (50k groups) | `4,000,074` cyc — 1.00 M groups/s | **`4,000,048` cyc — 1.00 M groups/s** | All 20 integer ops hidden |
| **Dhrystone 2.1 (pure C byte-loop, `N=200,000`)** | `4,099.00 cyc/Dhry` — 11.11 DMIPS (`0.1389 DMIPS/MHz`) | **`1,736.01 cyc/Dhry` — 26.23 DMIPS (`0.3279 DMIPS/MHz`)** | **+136.1% (2.36×)** |
| **Dhrystone 2.1 (std `REP MOVSD` + 32-bit str, `N=200,000`)** | `3,283.00 cyc/Dhry` — 13.87 DMIPS (`0.1734 DMIPS/MHz`) | **`1,764.00 cyc/Dhry` — 25.81 DMIPS (`0.3226 DMIPS/MHz`)** | **+86.1% (1.86×)** |

Notes: Both Dhrystone 2.1 runs execute the exact same `clang -march=i486 -O2 -fno-builtin` (`noinline`) ROM binaries as v1.0 for 200,000 iterations on live silicon, passing all 16 self-checks. Because both L1D and the 128 KiB L2 use a write-through policy to maintain hardware DDR3 coherence with Zynq PS7 ARM / SD0 without ACP snooping, write-intensive C code on the faster pipeline becomes bounded by single-word `S_AXI_HP0` DDR3 store drain bandwidth (~26 DMIPS across both variants).

## Repository Layout

- `rtl/tetrium/`, `rtl/tetrium/gen/`: TetriumSX + Pentium P5 integer core and fusion wrapper (SystemVerilog)
- `ucode/`: Integer/system microcode generator (`python ucode/ucgen.py --out rtl/tetrium/gen`)
- `rtl/i8087/`: [i86767](https://github.com/2080Tismqz/i86767) 80-bit hardware x87 FPU (Verilog, dual `DIRECT_MEM` mode)
- `rtl/soc/`, `rtl/periph/`, `rtl/video/`: 32-bit Wishbone B4 bridge, 128 KiB L2 AXI3, HDMI text console, and PC peripherals
- `constraints/`: MicroPhase Mizar Z7 pin and timing constraints
- `vivado/`: Vivado 2026.1 batch build and zero-violation timing signoff scripts
- `sw/`: Bare-metal POST BIOS ROM and Dhrystone 2.1 C sources
- `sim/`, `scripts/`: XSim / Icarus regressions and Mizar Z7 JTAG / QSPI board scripts

## Simulation & FPGA Build

Run the full-SoC XSim P5 + FPU overlap + 4 MiB PSE regression on Windows:

    powershell -ExecutionPolicy Bypass -File scripts/sim_p5.ps1

Build and sign off the bitstream with Vivado 2026.1:

    vivado -mode batch -source vivado/build_x4586dx_v20.tcl

Prebuilt MicroPhase Mizar Z7 (`XC7Z020`) artifacts (`X4.586DX-mizar-z7-v2.0.bit`, `BOOT_X4.586DX_mizar_z7_v2.0.bin`, and routed timing/utilization reports) are attached on the Releases page.

## Credits & License

- Integer CPU core derived from [Tetrium](https://github.com/ZbuntowanyKamulec/Tetrium) by ZbuntowanyKamulec (`GPL-3.0-or-later`, copyright notices retained) with Pentium P5 extensions.
- 80-bit hardware x87 FPU from [i86767](https://github.com/2080Tismqz/i86767) (`Apache-2.0`, compatible with GPLv3).
- Distributed as a combined work under [GPL-3.0](LICENSE).
