# X4.586DX

[简体中文](README.md) · [English](README.en.md)

面向 MicroPhase（微相）Mizar Z7（Xilinx Zynq-7020 / `xc7z020clg400-2`）的精简 486DX/P5 级完整 SoC：由纯整数核 [X4.586SX](https://github.com/2080Tismqz/X4.586SX) 与独立 80 位硬件浮点协处理器 [i86767](https://github.com/2080Tismqz/i86767) 组合，配片上 128 KB BRAM L2 缓存、直连 PS HP0 AXI3 的 128 MB DDR3 主存、HDMI 640×480@60Hz 文本输出、UART、PIT 8254、PIC 8259 及裸机自检 BIOS ROM。

## 系统结构

- **CPU（80 MHz，[X4.586SX](https://github.com/2080Tismqz/X4.586SX)）**：基于 `ao486` 改写的 5 级顺序微码核，补齐 Pentium P5 常用整数/系统指令（`CPUID`、`RDTSC`、`RDMSR`/`WRMSR`、`CMPXCHG8B`、`CR4`、4 MB PSE 大页），4 路 4 KB TLB + 4 项 4 MB TLB、64 KB L1I、256 项 BHT + 8 项 RAS 分支预测及 8 字节对齐 `REP MOVSW/D & STOSW/D`。
- **FPU（40 MHz 同源 ÷2，[i86767](https://github.com/2080Tismqz/i86767)）**：完整 80 位扩展精度硬件 x87（16-DSP 64×64 乘法阵列、0 ULP Radix-4 `FDIV`/`FSQRT` + `CW.PC` 动态早停、387/P5 全超越函数与串行 BCD），通过 1 项非阻塞命令缓冲与 CPU 整浮并发，同源 `BUFGCE` 分频零 CDC 亚稳态。
- **存储子系统（80 MHz）**：128 KB 片上 BRAM Write-Back 统一 L2 缓存 + 8 深度 Posted Write Buffer + 原生 AXI3 HP0 主接口（省去 SmartConnect 协议转换，仅占 270 LUT）。
- **精简主机外设（PL）**：HDMI 640×480@60Hz 80×30 文本显示（独立 25/125 MHz MMCM，双口 BRAM 隔离）、16550 串口桥、PIT 8254、PIC 8259 及 AXI-Lite GP0 调试/启动控制口。

## 为什么停在 v1.0

`ao486`-like 顺序微码结构在整数 IPC 上已经触顶（Dhrystone 2.1 标准库口径约 `0.187 DMIPS/MHz`），继续打补丁无法追上重写前端/后端的 `z486` 或 `TetriumDX`。本仓库作为 Mizar Z7（XC7Z020）上的完整精简主机方案按 v1.0 归档发布。

## 资源与实板参考（Mizar Z7 / XC7Z020-2）

- **时钟**：CPU / L2 / HP0 `80 MHz`，x87 FPU `40 MHz`（同源 ÷2），HDMI `25 / 125 MHz`（异步隔离）
- **典型整片资源**（含 PS7 + GP0 + 全部外设）：~38k–40k / 53,200 Slice LUT（~71–75%）、~12.5k FF、71.5 BRAM36、20 DSP48E1
- **硬件浮点实测（40 MHz FPU，`RDTSC` 计时）**：
  - `FADD + FMUL`：**10.93 MFLOPS**
  - `FDIV + FSQRT + FADD`：**1.41 MFLOPS**
  - `FPTAN + FPATAN`：**404.04 Kops/s**
  - `FDIV (PC=24b)`：**2.00 Mops/s**
  - `FDIV (64b) + 20 INC` 并发：**1.00 M 组/s**
- **整数与内存**：
  - Dhrystone 2.1（`clang -march=i486 -O2 -fno-builtin`，业务函数严格 `noinline`）：纯字节库 ~12.3 DMIPS，标准 `REP MOVSD` + 32 位 `strcpy/strcmp` ~15.0 DMIPS（`~0.187 DMIPS/MHz`）
  - 2 KB 对齐串搬运：`REP MOVSW` 提速 2.74×、`REP STOSW` 提速 1.99×、`REP MOVSD` 提速 1.40×

## 目录结构

- `rtl/ao486`、`rtl/ao486_common`：整数核源码
- `rtl/i8087`：80 位硬件 x87 FPU 源码
- `rtl/soc`、`rtl/periph`、`rtl/video`：L2 AXI3、顶层 SoC 与精简外设
- `constraints/`：Mizar Z7 引脚与时序约束
- `vivado/`：Vivado 2026.1 批处理综合、实现与签核脚本
- `sw/`：裸机自检 BIOS ROM 与标准 C Dhrystone 2.1 源码
- `sim/lockstep/`：Verilator + Unicorn 38 组指令级锁步验证脚本

## 构建与烧录

使用 Vivado 2026.1 在仓库根目录执行：

    vivado -mode batch -source vivado/build_v26.tcl

Release 页面直接提供面向 Mizar Z7（XC7Z020）预编译好的精简主机文件（`.bit`、`BOOT.bin` 及布局布线报告），可通过 JTAG 直接下载或烧录至板载 QSPI Flash 上电自启。

## 许可

基于原版 `ao486`（BSD-2-Clause，原文件头版权声明完整保留）构建，本项目整体按 [AGPL-3.0-only](LICENSE) 发布。
