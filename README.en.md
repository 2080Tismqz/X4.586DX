# X4.586DX

[简体中文](README.md) · [English](README.en.md)

A Pentium P5 (i586) compatible SoC for the MicroPhase（微相）Mizar Z7 board (Xilinx Zynq-7020 / `xc7z020clg400-2`).

Version 2.0 replaced v1.0's `ao486`-derived sequential microcode core ([X4.586SX](https://github.com/2080Tismqz/X4.586SX)) with an 8-stage pipelined integer core built on [TetriumSX](https://github.com/ZbuntowanyKamulec/Tetrium) plus Pentium P5 ISA extensions. **Version 2.1 pipelines the critical alignment/rounding paths and parallelizes the Radix-4 trial subtractors inside the fused 80-bit hardware x87 FPU ([i86767](https://github.com/2080Tismqz/i86767)), raising the FPU clock from 40 MHz (÷2) to a full 1:1 synchronous 80 MHz**, while upgrading the 128 KiB write-through L2 cache to a **64-deep FIFO with 16-outstanding streamed AXI3 writes** so physical Zynq `S_AXI_HP0` DDR3 store latency is completely hidden.

## v2.1 Architecture

- **Integer & system core (80 MHz, TetriumSX + Pentium P5 ISA)**:
  - 8-stage integer pipeline (`F1–F2 / D1–D2 / A1–A2 / M / E / W`, excluding upstream `tetrium_fpu.sv`) with 16 KiB 4-way L1I, 32 KiB 8-way dual-bank L1D, 1024-entry 4-way BRAM L2 TLB, and 2-way BTB + gshare + indirect target cache + 8-entry RAS.
  - **Pentium P5 (P54C) extensions**: `EFLAGS.ID` (bit 21), `CPUID` (`"GenuineIntel"`, signature `0x0000052C`, exact implemented feature mask `0x00000139`: `FPU|PSE|TSC|MSR|CX8`), `LOCK CMPXCHG8B m64` (cross-4 KiB-page write pre-check and clean `#PF` restart), 64-bit `RDTSC` (`CR4.TSD` gated), `RDMSR`/`WRMSR` (`0x00, 0x01, 0x10..0x13`), `CR4` (mask `0x14`), and a dedicated 4-entry fully-associative **4 MiB `PSE` large-page TLB**.
- **Deeply fused 80-bit hardware x87 FPU (80 MHz 1:1 synchronous, [i86767](https://github.com/2080Tismqz/i86767) v0.3.0)**:
  - Coupled 1:1 at 80 MHz to `tetrium_exec` through fully registered boundary flops in `tetrium_i86767_fusion.sv` (`DIRECT_MEM=1`): the CPU frontend, AGU/MMU, and 32 KiB L1D handle `ESC`/`WAIT` decoding, segment/page checks, and single-cycle 80-bit operand loads/stores with zero divider or clock-crossing overhead.
  - 16-`DSP48E1` 64×64 pipelined multiplier, parallel speculative single-carry-chain 0-ULP Radix-4 `FDIV`/`FSQRT` with `CW.PC` (`24/53/64-bit`) dynamic early-stop, split alignment/add/underflow/parallel-round states, BRAM CORDIC/BKM transcendentals, serial BCD, all four 16/32-bit real and protected `FLDENV`/`FNSTENV`/`FRSTOR`/`FNSAVE` layouts, `#NM`/`#MF`/`FERR#`/`IGNNE#` (port `0xF0`), and a non-blocking lookahead command queue.
- **Memory & minimal peripherals (80 MHz / isolated pixel clocks)**:
  - 32-bit pipelined Wishbone B4 bridge (16-entry registered ack queue + `DOA_REG=1` burst BIOS ROM) → 128 KiB on-chip BRAM write-through L2 cache + **64-deep posted write FIFO / 16-outstanding AXI3 write streamer** → native AXI3 master driving Zynq PS7 `S_AXI_HP0` (100% hardware coherent with ARM / SD0 DDR3 transfers while streaming stores at 1 word/clock into `S_AXI_HP0` hardware FIFOs).
  - 80×30 HDMI 640×480@60Hz text display (isolated 25/125 MHz MMCM via dual-port BRAM), 16550 UART, PIT 8254, PIC 8259A, and GP0 AXI-Lite control/boot registers (`SoC ID = 0x80486087`).

## Routed FPGA Utilization & Timing (Vivado 2026.1, MicroPhase Mizar Z7 / `xc7z020clg400-2`)

| Metric | `v1.0` (`ao486`-mod + 40M FPU) | `v2.0` (`Tetrium+P5` 80M + 40M FPU) | `v2.1` (`Tetrium+P5` 80M + **80M 1:1 FPU**) | Upstream `TetriumDX` (CPU + built-in FPU only, no L2/SoC) |
|---|---|---|---|---|
| Slice LUTs (of 53,200) | 39,188 (73.66%) | 39,375 (74.01%) | **40,125 (75.42%)** | ~27.8k (`xc7a100t-1`, core only) |
| Slice Registers (of 106,400) | 12,860 (12.09%) | 17,250 (16.21%) | **17,880 (16.80%)** | ~11.7k |
| Block RAM Tiles (of 140) | 71.5 (51.07%) | 92.5 (66.07%) | **92.5 (66.07%, 73×RAMB36 + 39×RAMB18)** | 44 BRAM36 (no 128 KiB L2 / ROM / VRAM) |
| DSP48E1 (of 220) | 20 (4 CPU + 16 FPU) | 20 (4 CPU + 16 FPU) | **20 (4 CPU + 16 FPU)** | 25 |
| CPU / FPU Clock | 80 MHz / 40 MHz | 80 MHz / 40 MHz | **80.0 MHz / 80.0 MHz (1:1 single clock)** | 83.8–86.9 MHz (1:1, virtual I/O) |
| Slow-Corner Slack (TNS/THS = 0) | WNS `+0.000 ns` | CPU `+0.279 ns` / FPU `+3.188 ns` | **Full SoC (incl. FPU) WNS `+0.325 ns` / WHS `+0.105 ns`** | 0 violations (routed SoC Fmax here: `82.14 MHz`) |

Routed LUT breakdown in v2.1: `tetrium_core` integer/system pipeline `21,467` LUTs + `4` DSPs; `i86767` 80 MHz FPU + fusion wrapper `16,925` LUTs (`u_trans` 6,657, `u_arith` 5,154, `u_i86767` top 2,671, `u_conv` 2,395, fusion 55) + `16` DSPs; 128 KiB L2, Wishbone/AXI bridge, and video/peripherals `1,733` LUTs.

## Performance: Measured Mizar Z7 Silicon vs. Ideal Values vs. Upstream `TetriumDX`

Both **measured Mizar Z7 DDR3 hardware values** (`RDTSC` at 80 MHz, `POST = 0xAA`) and **ideal zero-wait memory / warm bare-operator values** are listed side by side against upstream **`TetriumDX` normalized to the same 80 MHz 1:1 clock**:

| Benchmark / Metric | `X4.586DX v2.0` Measured (80/40 MHz) | `X4.586DX v2.1` **Measured DDR3 Silicon (80/80 MHz)** | `X4.586DX v2.1` **Ideal (Zero-Wait RAM / Bare Operator)** | Upstream `TetriumDX` (80 MHz 1:1 Reference) |
|---|---|---|---|---|
| 1. Integer ALU loop (1M insns) | `1,004,376` cyc — 79.65 MIPS (`0.996 IPC`) | **`1,004,376` cyc — 79.65 MIPS (`0.996 IPC`)** | `1,000,000` cyc — **80.00 MIPS (`1.000 IPC`)** | 80.00 MIPS (`1.000 IPC`) |
| 2. **Dhrystone 2.1 (std `REP MOVSD` + 32b str)** | `1,764.00` cyc/run — 25.81 DMIPS (`0.3226 /MHz`) | **`720.01` cyc/run — 63.24 DMIPS (`0.7905 /MHz`)** | Same 32b `clang` binary zero-wait: **`720.00` cyc/run (`0.7905 /MHz`)**; 64b + `gcc 13` ideal: **`~681` cyc/run (`0.836 /MHz`)** | `~681` cyc/run — 66.88 DMIPS (`0.836 /MHz`, 64b ideal sim RAM) |
| 3. **Dhrystone 2.1 (pure-C byte loop, `noinline`)** | `1,736.01` cyc/run — 26.23 DMIPS (`0.3279 /MHz`) | **`830.01` cyc/run — 54.86 DMIPS (`0.6857 /MHz`)** | `830.00` cyc/run — **54.86 DMIPS (`0.6857 /MHz`)** | — |
| 4. 16-bit `MUL + DIV` (200k ops) | `2,800,164` cyc — 5.71 Mops/s | **`2,800,164` cyc — 5.71 Mops/s** (`28 cyc/pair` w/ loop) | Bare `MUL=4 cyc, DIV16=20 cyc` — **6.67 Mops/s** | Bare `MUL=4 cyc, DIV16=20 cyc` — 6.67 Mops/s |
| 5. Memory copy & stack (`3.93 MB` `REP MOVSW` + stack) | `5,571,504` cyc — 56.46 MB/s | **`2,293,565` cyc — 137.15 MB/s** (`2.43×` speedup) | 16-bit `REP MOVSW` 2 B/cyc theoretical peak: **160.00 MB/s** | 1 cyc/element (64-bit ideal bus) |
| 6. 80-bit `FADD + FMUL` (500k / 50k finite bounded) | `3,178,619` cyc — 12.58 MFLOPS (finite bounded 5.30 MFLOPS) | **`1,599,318` cyc — 25.01 MFLOPS** (finite bounded `404,359` cyc — **9.89 MFLOPS**) | Normal finite `FADD=7 cyc, FMUL=9 cyc` (**10.00 MFLOPS**); special-value fast path `2–3 cyc` (**26.7+ MFLOPS**) | Microcoded `FADD=4 cyc, FMUL=4 cyc` (20.00 MFLOPS) |
| 7. 80-bit `FDIV + FSQRT + FADD` (150k FLOPs, 64b) | `8,500,076` cyc — 1.412 MFLOPS (`170 cyc/grp`) | **`4,300,086` cyc — 2.791 MFLOPS (`86.0 cyc/grp`)** | Bare `39 + 38 + 7 = 84 cyc/grp` — **2.857 MFLOPS** | Bare `69 + 68 + 4 = 141 cyc/grp` — 1.702 MFLOPS |
| 8. Single-precision `FDIV` (`CW.PC=24b`, 50k ops) | `2,000,234` cyc — 2.000 Mops/s (`40.0 cyc/op`) | **`1,000,125` cyc — 4.000 Mops/s (`20.0 cyc/op`)** | Bare `~19 cyc` — **4.211 Mops/s** | Bare `29 cyc` — 2.759 Mops/s |
| 9. `FDIV` 355/113 (`24b / 53b / 64b` cycles) | `44 / 72 / 84` CPU cyc w/ stack loop | **`22.0 / 36.0 / 42.0` CPU cyc w/ stack loop** | Bare **`~19 / 33 / 39` cyc** (`FSQRT` **`18 / 33 / 38` cyc**) | `FDIV` **`29 / 58 / 69` cyc**; `FSQRT` **`28 / 57 / 68` cyc** |
| 10. 80-bit `FPTAN + FPATAN` (50k ops = 25k pairs) | `9,800,046` cyc — 408.16 Kops/s (`392.0 cyc/pair`) | **`4,900,046` cyc — 816.32 Kops/s** (steady **816.33 Kops/s**, `196.0 cyc/pair`) | Same-loop sim **817.57 Kops/s** (`195.7 cyc/pair`); bare `~180 cyc/pair` (**888.9 Kops/s**), **0-ULP** | Bare avg `262 cyc/pair` (`103+159`, 610.7 Kops/s, worst `495 cyc/pair`, 3–12% 1-ULP diff) |
| 11. `FDIV (64b) + 20 INC` concurrent (50k groups) | `4,000,048` cyc — 1.000 M grp/s (`80.0 cyc/grp`) | **`2,000,047` cyc — 2.000 M grp/s (`40.0 cyc/grp`)** | `40.0 cyc/grp` — **2.000 M grp/s** (all 20 integer ops hidden) | Concurrent overlap supported |

Notes:
1. **Measured DDR3 vs. zero-wait ideal**: With the 64-deep 16-outstanding streamed L2 write queue, 200,000 iterations of `dhry21_std` (`clang -march=i486 -O2 -fno-builtin`, all benchmark and string procedures `noinline`) on physical Zynq DDR3 (`720.01 cyc/run`) match zero-wait ideal RAM simulation (`720.00 cyc/run`) to within 0.01 cycle. The remaining ~5.4% gap to upstream `Tetrium`'s `0.836 DMIPS/MHz` (`~681 cyc/run`) comes strictly from `clang noinline` + 32-bit bus/64B lines vs. `gcc 13 -O2` + 64-bit bus/128B lines.
2. **Tradeoffs vs. `TetriumDX` FPU**: `TetriumDX` microcodes a single shared 68-bit datapath with BRAM register copies (~6k extra LUTs, 4-cycle `FADD`/`FMUL`). `X4.586DX v2.1` spends more LUTs (~16.9k LUTs, 5 fewer total DSPs) on the dedicated `i86767` hardware engine, and at the same 80 MHz clock outperforms `TetriumDX` on **`FDIV` (`1.53×–1.77×`), `FSQRT` (`1.56×–1.79×`), and `FPTAN+FPATAN` (`1.34×–1.46×` with 0-ULP rounding)** while adding Pentium P5 integer and 4 MiB `PSE` support.

## Repository Layout

- `rtl/tetrium/`, `rtl/tetrium/gen/`: TetriumSX + Pentium P5 integer core and 80 MHz 1:1 fusion wrapper (SystemVerilog)
- `ucode/`: Integer/system microcode generator (`python ucode/ucgen.py --out rtl/tetrium/gen`)
- `rtl/i8087/`: [i86767](https://github.com/2080Tismqz/i86767) 80-bit hardware x87 FPU (Verilog, dual `DIRECT_MEM` mode)
- `rtl/soc/`, `rtl/periph/`, `rtl/video/`: 32-bit Wishbone B4 bridge, 128 KiB 16-outstanding streamed L2 AXI3, HDMI text console, and PC peripherals
- `constraints/`, `vivado/`: MicroPhase Mizar Z7 80 MHz 1:1 constraints and Vivado 2026.1 build / zero-violation signoff scripts
- `sw/`, `sim/`, `scripts/`: Bare-metal POST BIOS ROM, Dhrystone 2.1, XSim / Icarus regressions, and Mizar Z7 JTAG / QSPI scripts

## Simulation & FPGA Build

Run the full-SoC XSim regression on Windows (P5 + 80 MHz 1:1 FPU overlap + 4 MiB PSE; add `-IPC`, `-Post`, `-Extra`, or `-Stall` for the remaining suites):

    powershell -ExecutionPolicy Bypass -File scripts/sim_p5.ps1

Build and sign off the bitstream with Vivado 2026.1:

    vivado -mode batch -source vivado/build_x4586dx_v20.tcl

Prebuilt MicroPhase Mizar Z7 (`XC7Z020`) artifacts (`.bit`, QSPI `BOOT.bin` verified cold-booting to `POST = 0xAA`, and routed timing/utilization reports) are attached on the Releases page.

## Credits & License

- Integer CPU core derived from [Tetrium](https://github.com/ZbuntowanyKamulec/Tetrium) by ZbuntowanyKamulec (`GPL-3.0-or-later`, copyright notices retained) with Pentium P5 extensions.
- 80-bit hardware x87 FPU from [i86767](https://github.com/2080Tismqz/i86767) (`Apache-2.0`, compatible with GPLv3).
- Distributed as a combined work under [GPL-3.0](LICENSE).
