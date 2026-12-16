# X4.586DX

[简体中文](README.md) · [English](README.en.md)

面向 MicroPhase（微相）Mizar Z7（Xilinx Zynq-7020 / `xc7z020clg400-2`）的 Pentium P5（i586）兼容完整 SoC。

2.0 将 1.0 触及顺序微码瓶颈的 `ao486` 派生整数核（[X4.586SX](https://github.com/2080Tismqz/X4.586SX)）替换为基于 [TetriumSX](https://github.com/ZbuntowanyKamulec/Tetrium) 扩展的 8 级流水线整数核并补齐 Pentium P5 指令集；**2.1 版进一步切分 [i86767](https://github.com/2080Tismqz/i86767) 80 位硬件 x87 FPU 的对阶/舍入关键路径、引入 Radix-4 并行试减，将 FPU 主频从 40 MHz（÷2）提升至 80 MHz（与 CPU 1:1 全同步同频）**，同时将片上 128 KB Write-Through L2 的写缓冲升级为 **64 深度 + 16 笔 Outstanding 流式 AXI 写**，消除了 Zynq `S_AXI_HP0` 物理 DDR3 的单笔写应答等待。

## 2.1 架构组成

- **整数与系统核（80 MHz，TetriumSX + Pentium P5 ISA）**：
  - 8 级整数流水线（`F1–F2 / D1–D2 / A1–A2 / M / E / W`，不含上游 `tetrium_fpu.sv`），配备 16 KB 4 路 L1I、32 KB 8 路双体 L1D、1024 项 4 路 BRAM L2 TLB，以及 2 路 BTB + gshare + 间接跳转目标缓存 + 8 深度 RAS。
  - **Pentium P5（P54C）扩展**：`EFLAGS.ID`（位 21）、`CPUID`（`"GenuineIntel"`，签名 `0x0000052C`，特性字按实装宣告 `0x00000139`：`FPU|PSE|TSC|MSR|CX8`）、`LOCK CMPXCHG8B m64`（跨 4 KB 页写权限预检与 `#PF` 干净重执行）、64 位 `RDTSC`（支持 `CR4.TSD`）、`RDMSR`/`WRMSR`（`0x00, 0x01, 0x10..0x13`）、`CR4`（可写掩码 `0x14`）及独立 4 项全相联 **4 MB `PSE` 大页 TLB**。
- **深度融合 80 位硬件 x87 FPU（80 MHz 1:1 同频，[i86767](https://github.com/2080Tismqz/i86767) v0.3.0）**：
  - 通过全寄存边界的 `tetrium_i86767_fusion.sv`（`DIRECT_MEM=1`）1:1 同频接入执行级，省去分频与跨频握手延迟；CPU AGU/MMU 与 32 KB L1D 直接承担 `ESC`/`WAIT` 译码、段页权限检查及单拍 80 位操作数读写。
  - 16 个 `DSP48E1` 级联 64×64 乘法阵列、单级进位链并行试减 0-ULP Radix-4 `FDIV`/`FSQRT`（按 `CW.PC` 24/53/64 位动态早停）、独立对阶/加减/下溢/并行舍入流水状态、BRAM CORDIC/BKM 超越函数、串行 BCD、全部 4 种 16/32 位实模式与保护模式 `FLDENV`/`FNSTENV`/`FRSTOR`/`FNSAVE` 布局、`#NM`/`#MF`/`FERR#`/`IGNNE#`（`0xF0`）及前瞻非阻塞命令队列。
- **存储与外设（80 MHz / 独立像素时钟）**：
  - 32 位流水线 Wishbone B4 桥（16 深度寄存应答队列 + `DOA_REG=1` 单拍突发 BIOS ROM）→ 128 KB 片上 BRAM Write-Through L2 + **64 深度 FIFO / 16-Outstanding 流式 AXI3 写通道** → 直连 Zynq PS7 `S_AXI_HP0`（保持与 ARM / SD0 共享 DDR3 硬件一致性，同时打满 `S_AXI_HP0` 硬核写队列）。
  - HDMI 640×480@60Hz 80×30 文本控制台（25/125 MHz 独立 MMCM，双口 BRAM 异步隔离）、16550 UART、PIT 8254、PIC 8259A 及 GP0 启动/调试寄存器（`SoC ID = 0x80486087`）。

## Vivado 2026.1 资源与时序（MicroPhase Mizar Z7 / `xc7z020clg400-2`）

| 指标 | `v1.0` (`ao486`改 + 40M FPU) | `v2.0` (`Tetrium+P5` 80M + 40M FPU) | `v2.1` (`Tetrium+P5` 80M + **80M 1:1 FPU**) | 上游 `TetriumDX`（仅 CPU+内置 FPU，无 L2/外设） |
|---|---|---|---|---|
| Slice LUTs（XC7Z020 共 53,200） | 39,188 (73.66%) | 39,375 (74.01%) | **40,125 (75.42%)** | ~27.8k（`xc7a100t-1` 仅核） |
| Slice Registers（共 106,400） | 12,860 (12.09%) | 17,250 (16.21%) | **17,880 (16.80%)** | ~11.7k |
| Block RAM Tile（共 140） | 71.5 (51.07%) | 92.5 (66.07%) | **92.5 (66.07%，73×RAMB36 + 39×RAMB18)** | 44 BRAM36（无 128 KB L2 / ROM / VRAM） |
| DSP48E1（共 220） | 20 (4 CPU + 16 FPU) | 20 (4 CPU + 16 FPU) | **20 (4 CPU + 16 FPU)** | 25 |
| CPU / FPU 工作频率 | 80 MHz / 40 MHz | 80 MHz / 40 MHz | **80.0 MHz / 80.0 MHz（1:1 同源）** | 83.8–86.9 MHz（1:1，虚拟引脚） |
| 慢角时序余量（TNS/THS = 0） | WNS `+0.000 ns` | CPU `+0.279 ns` / FPU `+3.188 ns` | **整片（含 FPU）WNS `+0.325 ns` / WHS `+0.105 ns`** | 0 违例（等效 Fmax：本工程整机 `82.14 MHz`） |

2.1 版层次化 LUT 拆分：`tetrium_core` 整数与系统管线 `21,467` LUT + `4` DSP；`i86767` 80 MHz 浮点与融合层 `16,925` LUT（`u_trans` 6,657、`u_arith` 5,154、`u_i86767` 顶层 2,671、`u_conv` 2,395、融合桥 55）+ `16` DSP；128 KB L2、Wishbone/AXI 桥及音视频外设合计 `1,733` LUT。

## 性能数据：Mizar Z7 实板实测值 vs 理想值 vs 上游 `TetriumDX`

下表同时列出 **Mizar Z7 板载物理 DDR3 实测值**（80 MHz `RDTSC` 硬件计时，`POST = 0xAA`）、**零等待内存/纯算子热缓存理想值**，以及上游 **`TetriumDX` 在同频 80 MHz（1:1）口径下的参考值**：

| 测试项 / 指标 | `X4.586DX v2.0` 实板实测 (80/40 MHz) | `X4.586DX v2.1` **实板 DDR3 实测 (80/80 MHz)** | `X4.586DX v2.1` **理想值 (零等待内存 / 纯算子热缓存)** | 上游 `TetriumDX` (折算同频 80 MHz 1:1 参考) |
|---|---|---|---|---|
| 1. 整数 ALU 循环（100 万条指令） | `1,004,376` 拍 — 79.65 MIPS (`0.996 IPC`) | **`1,004,376` 拍 — 79.65 MIPS (`0.996 IPC`)** | `1,000,000` 拍 — **80.00 MIPS (`1.000 IPC`)** | 80.00 MIPS (`1.000 IPC`) |
| 2. **Dhrystone 2.1（标准 `REP MOVSD` + 32 位串）** | `1,764.00` 拍/轮 — 25.81 DMIPS (`0.3226 /MHz`) | **`720.01` 拍/轮 — 63.24 DMIPS (`0.7905 /MHz`)** | 同二进制 32b 零等待：**`720.00` 拍/轮 (`0.7905 /MHz`)**；64b+`gcc 13` 理论理想：**`~681` 拍/轮 (`0.836 /MHz`)** | `~681` 拍/轮 — 66.88 DMIPS (`0.836 /MHz`，64b 理想仿真 RAM) |
| 3. **Dhrystone 2.1（纯 C 逐字节循环，`noinline`）** | `1,736.01` 拍/轮 — 26.23 DMIPS (`0.3279 /MHz`) | **`830.01` 拍/轮 — 54.86 DMIPS (`0.6857 /MHz`)** | `830.00` 拍/轮 — **54.86 DMIPS (`0.6857 /MHz`)** | — |
| 4. 16 位整数 `MUL + DIV`（20 万次） | `2,800,164` 拍 — 5.71 Mops/s | **`2,800,164` 拍 — 5.71 Mops/s**（含循环 `28 拍/对`） | 纯算子 `MUL=4 拍, DIV16=20 拍` — **6.67 Mops/s** | 纯算子 `MUL=4 拍, DIV16=20 拍` — 6.67 Mops/s |
| 5. 内存搬运与栈（3.93 MB `REP MOVSW` + 栈） | `5,571,504` 拍 — 56.46 MB/s | **`2,293,565` 拍 — 137.15 MB/s**（提升 `2.43×`） | 16 位 `REP MOVSW` 每拍 2 B 理论峰值：**160.00 MB/s** | 1 拍/元素（64 位理想总线） |
| 6. 80 位 `FADD + FMUL`（50 万次 / 有限数稳态 5 万次） | `3,178,619` 拍 — 12.58 MFLOPS（有限数稳态 5.30 MFLOPS） | **`1,599,318` 拍 — 25.01 MFLOPS**（有限数稳态 `404,359` 拍 — **9.89 MFLOPS**） | 纯规格化算子 `FADD=7 拍, FMUL=9 拍`（**10.00 MFLOPS**）；特殊值快路径 `2–3 拍`（**26.7+ MFLOPS**） | 微码共享通路 `FADD=4 拍, FMUL=4 拍`（20.00 MFLOPS） |
| 7. 80 位 `FDIV + FSQRT + FADD`（15 万 FLOPs，64b） | `8,500,076` 拍 — 1.412 MFLOPS (`170 拍/组`) | **`4,300,086` 拍 — 2.791 MFLOPS (`86.0 拍/组`)** | 纯算子 `39 + 38 + 7 = 84 拍/组` — **2.857 MFLOPS** | 纯算子 `69 + 68 + 4 = 141 拍/组` — 1.702 MFLOPS |
| 8. 单精度 `FDIV`（`CW.PC=24b`，5 万次） | `2,000,234` 拍 — 2.000 Mops/s (`40.0 拍/次`) | **`1,000,125` 拍 — 4.000 Mops/s (`20.0 拍/次`)** | 纯算子 `~19 拍` — **4.211 Mops/s** | 纯算子 `29 拍` — 2.759 Mops/s |
| 9. 三档 `FDIV` 355/113（`24b / 53b / 64b` 拍数） | 含栈循环 `44 / 72 / 84` CPU 拍 | **含栈循环 `22.0 / 36.0 / 42.0` CPU 拍** | 纯算子 **`~19 / 33 / 39` 拍**（`FSQRT` **`18 / 33 / 38` 拍**） | `FDIV` **`29 / 58 / 69` 拍**；`FSQRT` **`28 / 57 / 68` 拍** |
| 10. 80 位 `FPTAN + FPATAN`（5 万次 = 2.5 万对） | `9,800,046` 拍 — 408.16 Kops/s (`392.0 拍/对`) | **`4,900,046` 拍 — 816.32 Kops/s**（稳态 **816.33 Kops/s**，`196.0 拍/对`） | 同循环仿真 **817.57 Kops/s** (`195.7 拍/对`)；纯算子 `~180 拍/对` (**888.9 Kops/s**)，**0-ULP** | 纯算子平均 `262 拍/对` (`103+159`，610.7 Kops/s，最坏 `495 拍/对`，3–12% 1-ULP 误差) |
| 11. `FDIV (64b) + 20 INC` 整浮并发（5 万组） | `4,000,048` 拍 — 1.000 M 组/s (`80.0 拍/组`) | **`2,000,047` 拍 — 2.000 M 组/s (`40.0 拍/组`)** | `40.0 拍/组` — **2.000 M 组/s**（20 条整数指令零额外周期） | 支持并发 |

口径说明：
1. **实板 vs 理想一致性**：升级 64 深 16-Outstanding L2 写流式通道后，实板物理 DDR3 跑完 20 万轮 `dhry21_std`（`clang -march=i486 -O2 -fno-builtin`，全部业务与串函数 `noinline`）的实测值（`720.01 拍/轮`）与 XSim 零等待理想内存热缓存值（`720.00 拍/轮`）完全重合；与上游 `Tetrium` 标称 `0.836 DMIPS/MHz`（`~681 拍/轮`）之间仅剩约 5.4% 的 `clang noinline` + 32 位总线 vs `gcc 13 -O2` + 64 位总线生成代码差异。
2. **与 `TetriumDX` FPU 的取舍对比**：`TetriumDX` 采用微码复用单条 68 位通路与 BRAM 寄存器堆，FPU 额外面积仅约 6k LUT，且简单 `FADD`/`FMUL` 仅需 4 拍；`X4.586DX v2.1` 融合的独立硬件 `i86767` 面积更大（~16.9k LUT，整片总 DSP 反而少 5 个），但在同为 80 MHz 下凭借并行试减 Radix-4 与硬件 CORDIC/BKM，在 **`FDIV`（快 1.53×–1.77×）、`FSQRT`（快 1.56×–1.79×）、`FPTAN+FPATAN`（快 1.34×–1.46× 且 0-ULP 舍入）** 上取得明显优势，同时支持 Pentium P5 整数与 4 MB 大页指令集。

## 目录结构

- `rtl/tetrium/`、`rtl/tetrium/gen/`：TetriumSX + Pentium P5 整数核与 80 MHz 1:1 融合桥（SystemVerilog）
- `ucode/`：整数与系统微码生成器（`python ucode/ucgen.py --out rtl/tetrium/gen`）
- `rtl/i8087/`：[i86767](https://github.com/2080Tismqz/i86767) 80 位硬件 x87 FPU（Verilog，`DIRECT_MEM` 双模式）
- `rtl/soc/`、`rtl/periph/`、`rtl/video/`：32 位 Wishbone B4 桥、128 KB 16-Outstanding 流式 L2 AXI3、HDMI 文本控制器与 PC 外设
- `constraints/`、`vivado/`：微相 MicroPhase Mizar Z7 80 MHz 1:1 时序约束与 Vivado 2026.1 构建/零违例签核脚本
- `sw/`、`sim/`、`scripts/`：裸机自检 BIOS ROM、Dhrystone 2.1、XSim / Icarus 仿真回归与 JTAG / QSPI 实板脚本

## 仿真、构建与烧录

Windows 下运行 Vivado XSim 整机回归（如 P5 + 80 MHz 1:1 整浮并发 + 4 MB PSE 自检，或附加 `-IPC` / `-Post` / `-Extra` / `-Stall`）：

    powershell -ExecutionPolicy Bypass -File scripts/sim_p5.ps1

使用 Vivado 2026.1 一键综合、布局布线并执行零违例签核：

    vivado -mode batch -source vivado/build_x4586dx_v20.tcl

Release 页面提供微相 MicroPhase Mizar Z7（XC7Z020）预编译的比特流、`BOOT` QSPI 固化镜像（已实板验证冷启动 `POST = 0xAA`）及布局布线时序/资源报告。

## 致谢与许可

- 整数核基于 ZbuntowanyKamulec 的 [Tetrium](https://github.com/ZbuntowanyKamulec/Tetrium)（`GPL-3.0-or-later`，原版权声明完整保留）构建并扩展 Pentium P5 指令集。
- 80 位硬件浮点协处理器来自 [i86767](https://github.com/2080Tismqz/i86767)（`Apache-2.0`，与 GPLv3 单向兼容）。
- 本项目整体按 [GPL-3.0](LICENSE) 发布。
