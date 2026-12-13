# v2.5 提交级回归

每次改动 RTL 后，从仓库根目录运行 `sh sim/lockstep/regress.sh`。实测环境为 Debian 12 x86-64、Python 3.11、Verilator 5.006、Unicorn 2.0.1、Capstone 4.0.2、g++ 和 make。Debian 包名为 verilator、python3-unicorn、python3-capstone、build-essential。运行会覆盖 build/lockstep 下的仿真产物。单独重放一个种子用 `python3 sim/lockstep/run.py 241`。

Verilator 使用完整 SoC，复用 tb_i486_soc 的 DDR 模型。build.py 只在生成的仿真文件中追加 probe.sv。CPU 时钟周期 12.5 ns，同源分频 FPU。仿真固定 0xAA 为成功标记，超时和 0xEE 均失败。run.py 保存 ROM 和轨迹，再按顺序让参考机每次只前进一步，首个差异即退出。没有修改综合 RTL，也没有增加硬件探针。

## 轨迹

- R 依次记录周期、发射 IP、前端 IP、退休目标 IP、译码字、内部命令、长度、EAX ECX EDX EBX ESP EBP ESI EDI、EFLAGS、忙状态、SW CW TW 和逻辑 ST0 到 ST7。以 wr_finished 且未复位为边界，寄存器在下降沿采样。前端 IP 可以超前，比较发射和退休目标 IP。零长度异常入口单独计入事件。
- M 记录完成的 CPU 架构写入，按线性起始地址、数据和相对字节使能展开，逐字节检查顺序。分两次写出的 CMPXCHG8B 会合并归属于一次退休。该接口不记录 L2 实际 AXI 写回，页表 A/D 由读回指令检查。
- X 记录异常向量、保存的 IP 和前端 IP。软件 INT 走显式指令入口，另验栈帧、目标和 IRET。
- F 记录一条已接受的浮点命令完成后的状态。参考结果按序排队，在完成点核对非空栈项全部 80 位和 SW/CW/TW。FWAIT 和 FNSTSW 要求所有较早的命令已完成。后继 ESC 可以在其写回时发射。
- END 记录 POST。对失败用对应 .bin 和 .trace 定位首次不同。普通 EFLAGS 对照屏蔽保留位，逻辑指令后屏蔽未定义 AF，下一次定义后恢复。

## 范围

Unicorn 逐条执行常规整数、分支、访存和已覆盖的浮点运算。Capstone 解码。check.py 对定向 ROM 的 CPUID、控制寄存器、MSR、TSC、CMPXCHG8B、页表、保护模式转移及异常栈帧使用独立规则，固定当前测试的 16 位代码段、平坦数据段及门类型。TSC 写回至读取按 EX 采样点和周期差计算。该模型没有实现任意 x86 操作系统、任意段描述符、设备和全部 x87 内存操作。增加新场景时要同时扩展规则。当前结果只覆盖所列 ROM。

negative.py 故意篡改通过的轨迹，要求 13 种改变被发现，并确认 XOR 后未定义 AF 不触发误报。负例在内存中构造，不改原始数据。
