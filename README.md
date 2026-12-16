# X4.586DX

[简体中文](README.md) · [English](README.en.md)

面向 MicroPhase（微相）Mizar Z7（Xilinx Zynq-7020 / `xc7z020clg400-2`）的 Pentium P5（i586）兼容完整 SoC。

2.0 版将 1.0 版触及顺序微码瓶颈的 `ao486` 派生整数核（[X4.586SX](https://github.com/2080Tismqz/X4.586SX)）整体替换为基于 [TetriumSX](https://github.com/ZbuntowanyKamulec/Tetrium) 扩展的 8 级流水线整数核，补齐 Pentium P5 整数与系统指令集，并将独立 80 位硬件 x87 浮点单元 [i86767](https://github.com/2080Tismqz/i86767) 直接融合进 CPU 的 M/E/W 流水线与 32 KB 双体 L1 数据缓存。整机仍搭配片上 128 KB BRAM L2 缓存、直连 PS7 `S_AXI_HP0` 的 128 MB DDR3 主存、HDMI 640×480@60Hz 文本显示、16550 UART、PIT 8254、PIC 8259 及裸机自检 BIOS ROM。

## 2.0 架构组成

- **整数与系统核（80 MHz，TetriumSX + Pentium P5 ISA）**：
  - 基于上游 `Tetrium` 纯整数流水线（`F1–F2 / D1–D2 / A1–A2 / M / E / W`，不含上游 `tetrium_fpu.sv`），配备 16 KB 4 路组相联 L1I、32 KB 8 路双体 L1D、1024 项 4 路 BRAM L2 TLB，以及 2 路 BTB + gshare + 间接跳转目标缓存 + 8 深度 RAS。
  - **Pentium P5（P54C）指令与分页扩展**：`EFLAGS.ID`（位 21）、`CPUID`（`"GenuineIntel"`，签名 `0x0000052C`，特性字严格按实装宣告 `0x00000139`：`FPU|PSE|TSC|MSR|CX8`）、`LOCK CMPXCHG8B m64`（含跨 4 KB 页写权限预检与 `#PF` 干净重执行）、64 位 `RDTSC`（支持 `CR4.TSD` Ring-3 权限控制）、`RDMSR`/`WRMSR`（`0x00, 0x01, 0x10..0x13`）、`CR4`（可写掩码 `0x14`）以及独立 4 项全相联 **4 MB `PSE` 大页 TLB**（支持 `PDE.PS=1` 单级转换、原子 `A/D` 回写与子页 `INVLPG` 失效）。
- **深度融合 80 位硬件 x87 FPU（40 MHz 同源 ÷2，[i86767](https://github.com/2080Tismqz/i86767)）**：
  - 通过 `tetrium_i86767_fusion.sv`（`DIRECT_MEM=1`）接入 TetriumSX 执行级：由 CPU 前端与 AGU/MMU 统一完成 `ESC`/`WAIT` 译码、段限/页权限预校验及 32 KB L1D 单拍 80 位操作数搬运，省去外部总线仲裁。
  - 保留 16 个 `DSP48E1` 级联 64×64 乘法阵列、0 ULP Radix-4 `FDIV`/`FSQRT`（按 `CW.PC` 24/53/64 位动态早停）、387/P5 超越函数、串行 BCD、全部 4 种 16/32 位实模式与保护模式 `FLDENV`/`FNSTENV`/`FRSTOR`/`FNSAVE` 布局、`#NM`/`#MF`/`FERR#`/`IGNNE#`（端口 `0xF0`）及前瞻非阻塞命令队列（长浮点与后续整数指令并发执行）。
- **存储与外设（80 MHz / 独立像素时钟）**：
  - 32 位流水线 Wishbone B4 桥（16 深度寄存应答队列 + `DOA_REG=1` 单拍突发 BIOS ROM）→ 128 KB 片上 BRAM Write-Through L2 缓存 + 8 深度 Posted Write Buffer → 原生 AXI3 直连 Zynq PS7 `S_AXI_HP0`（与 ARM / SD0 共享 DDR3 保持硬件一致性）。
  - HDMI 640×480@60Hz 80×30 文本控制台（25/125 MHz 独立 MMCM，双口 BRAM 异步隔离）、16550 UART 桥、PIT 8254、PIC 8259A 及 GP0 AXI-Lite 启动/调试寄存器（`SoC ID = 0x80486087`）。

## Vivado 2026.1 资源与时序对比（MicroPhase Mizar Z7 / `xc7z020clg400-2`）

| 指标 | `X4.586DX v1.0`（`X4.586SX` + `i86767`） | `X4.586DX v2.0`（`TetriumSX+P5` + 融合 `i86767`） | 变化 |
|---|---|---|---|
| Slice LUTs（总计 53,200） | 39,188（73.66%） | **39,375（74.01%）** | +187 LUT（基本持平） |
| Slice Registers（总计 106,400） | 12,860（12.09%） | **17,250（16.21%）** | +4,390 FF |
| Block RAM Tile（总计 140） | 71.5（51.07%） | **92.5（66.07%，73×RAMB36 + 39×RAMB18）** | +21.0 BRAM（用于 48 KB L1 + BTB/TLB/微码） |
| DSP48E1（总计 220） | 20（4 CPU + 16 FPU） | **20（4 CPU + 16 FPU）** | 持平 |
| `clk_fpga_0`（80 MHz）慢角余量 | WNS `+0.000 ns` / WHS `+0.081 ns` | **WNS `+0.279 ns` / WHS `+0.100 ns`**（TNS/THS = 0） | 零违例，余量更宽 |
| `fpu_clk`（40 MHz）慢角余量 | WNS `+3.540 ns` / WHS `+0.126 ns` | **WNS `+3.188 ns` / WHS `+0.105 ns`**（TNS/THS = 0） | 零违例 |
| 跨时钟域（`80 ↔ 40 MHz`）建立余量 | `+1.060 ns` / `+2.252 ns` | **`+1.175 ns` / `+2.624 ns`** | 同源 `BUFGCE` 零 CDC 亚稳态 |

2.0 版层次化 LUT 拆分：`tetrium_core` 整数部分 `21,470` LUT（`u_exec` 9,952、`u_dec` 3,270、`u_agu` 2,832、`u_fetch` 1,931、`u_mem` 1,643、`u_mmu` 1,363、`u_biu` 289、`u_wb` 219），`i86767` 浮点与融合层 `16,205` LUT，`l2_cache_axi` `278` LUT，其余 SoC 桥接与外设合计 `1,422` LUT。

## Mizar Z7 实板性能对比（`RDTSC` @ 80 MHz CPU / 40 MHz FPU，`POST = 0xAA`）

| 测试项 | `X4.586DX v1.0` | `X4.586DX v2.0` | 提升幅度 |
|---|---|---|---|
| 1. 整数 ALU 热循环（100 万条指令） | `1,600,461` 拍 — 49.99 MIPS（`0.625 IPC`） | **`1,004,376` 拍 — 79.65 MIPS（`0.996 IPC`）** | **+59.3%**（纯循环峰值 `1.000 IPC`） |
| 2. 16 位整数 `MUL + DIV`（20 万次） | `3,100,412` 拍 — 5.16 Mops/s | **`2,800,164` 拍 — 5.71 Mops/s** | **+10.7%** |
| 3. 80 位 `FADD + FMUL`（50 万 FLOPs） | `3,179,222` 拍 — 12.58 MFLOPS | **`3,178,619` 拍 — 12.58 MFLOPS**（有限数稳态 10.61 MFLOPS） | 持平（40 MHz FPU 满吞吐） |
| 4. 80 位 `FDIV + FSQRT + FADD`（15 万 FLOPs） | `8,500,086` 拍 — 1.412 MFLOPS | **`8,500,076` 拍 — 1.412 MFLOPS** | 持平 |
| 5. 80 位 `FPTAN + FPATAN`（5 万次） | `9,900,065` 拍 — 404.04 Kops/s | **`9,800,046` 拍 — 408.16 Kops/s** | **+1.0%** |
| 6. 内存块搬运与栈（3.93 MB `REP MOVSW` + 栈） | `10,684,413` 拍 — 29.44 MB/s | **`5,571,504` 拍 — 56.46 MB/s** | **+91.8%（1.92×）** |
| 7. 单精度 `FDIV`（`CW.PC=24b`，5 万次） | `2,000,150` 拍 — 2.00 Mops/s | **`2,000,234` 拍 — 2.00 Mops/s** | 持平 |
| 8. `FDIV (64b) + 20 INC` 整浮并发（5 万组） | `4,000,074` 拍 — 1.00 M 组/s | **`4,000,048` 拍 — 1.00 M 组/s** | 20 条整数指令完全隐藏 |
| **Dhrystone 2.1（纯 C 字节循环，`N=200,000`）** | `4,099.00 cyc/Dhry` — 11.11 DMIPS（`0.1389 DMIPS/MHz`） | **`1,736.01 cyc/Dhry` — 26.23 DMIPS（`0.3279 DMIPS/MHz`）** | **+136.1%（2.36×）** |
| **Dhrystone 2.1（标准 `REP MOVSD` + 32 位串，`N=200,000`）** | `3,283.00 cyc/Dhry` — 13.87 DMIPS（`0.1734 DMIPS/MHz`） | **`1,764.00 cyc/Dhry` — 25.81 DMIPS（`0.3226 DMIPS/MHz`）** | **+86.1%（1.86×）** |

注：两项 Dhrystone 2.1 均采用 `clang -march=i486 -O2 -fno-builtin` 编译且业务函数全部 `noinline`，与 v1.0 使用完全相同的 ROM 镜像实板跑完 20 万轮并通过全部 16 项自校验。由于 L1D 与 128 KB L2 为保持与 PS7 ARM / SD0 共享 DDR3 的硬件一致性采用了 Write-Through 直写策略，CPU 大幅提速后在写密集型 C 代码下主要受 `S_AXI_HP0` 单字写排空带宽约束，因此纯字节循环（写缓冲自动合并 4 字节）与 `REP MOVSD` 在实板上收敛到同一 ~26 DMIPS 水平。

## 目录结构

- `rtl/tetrium/`、`rtl/tetrium/gen/`：TetriumSX + Pentium P5 整数核与融合包装层（SystemVerilog）
- `ucode/`：整数与系统微码生成器（`python ucode/ucgen.py --out rtl/tetrium/gen`）
- `rtl/i8087/`：[i86767](https://github.com/2080Tismqz/i86767) 80 位硬件 x87 FPU（Verilog，`DIRECT_MEM` 双模式）
- `rtl/soc/`、`rtl/periph/`、`rtl/video/`：32 位 Wishbone B4 桥、128 KB L2 AXI3、HDMI 文本控制器与 PC 外设
- `constraints/`：微相 MicroPhase Mizar Z7 引脚与时序约束
- `vivado/`：Vivado 2026.1 批处理工程构建与零违例签核脚本
- `sw/`：裸机自检 BIOS ROM 与 Dhrystone 2.1 测试源码
- `sim/`、`scripts/`：XSim / Icarus 仿真回归与 Mizar Z7 JTAG / QSPI 实板测试脚本

## 仿真、构建与烧录

Windows 下运行 Vivado XSim 整机回归（如 P5 + 整浮并发 + 4 MB PSE 自检）：

    powershell -ExecutionPolicy Bypass -File scripts/sim_p5.ps1

使用 Vivado 2026.1 一键综合、实现并签核生成比特流：

    vivado -mode batch -source vivado/build_x4586dx_v20.tcl

Release 页面附带微相 MicroPhase Mizar Z7（XC7Z020）预编译好的 `X4.586DX-mizar-z7-v2.0.bit`、`BOOT_X4.586DX_mizar_z7_v2.0.bin` 及布局布线报告，可直接通过 JTAG 下载或烧录至板载 QSPI Flash 上电自启。

## 致谢与许可

- 整数核基于 ZbuntowanyKamulec 的 [Tetrium](https://github.com/ZbuntowanyKamulec/Tetrium)（`GPL-3.0-or-later`，原文件头版权声明完整保留）构建并扩展 Pentium P5 指令集。
- 80 位硬件浮点协处理器来自 [i86767](https://github.com/2080Tismqz/i86767)（`Apache-2.0`，与 GPLv3 单向兼容）。
- 本项目整体按 [GPL-3.0](LICENSE) 发布。
