#!/usr/bin/env python3
"""
gen_boot_image_v2.py - Build self-contained Zynq-7000 OCM FSBL (fsbl_v23.elf)
and QSPI boot image (BOOT_v23.bin) for Mizar Z7 v2.0 (ao486 + slimmed 80-bit FPU +
128 MB DDR3 + HDMI 640x480p60 + PS SD0 ROM load & DMA mailbox), with zero ARM GCC dependency.

Boot flow on Mizar Z7 (XC7Z020, W25Q256FVEI QSPI Flash):
  1. Zynq BootROM loads fsbl_v23.elf into OCM (0x00000000) and branches to _start.
  2. Executes ps7_init table extracted from build/ps7_init_v23.tcl
     (MIO, PLLs, clocks, 1 GB 32-bit DDR3 MT41J256M16 RE-125, SD0 MIO 40..45,
      QSPI MIO 1..6, UART1 MIO 48..49 @ 115200 8N1, FCLK0 = 25 MHz).
  3. Enables QSPI Linear Read Mode (0xFC000000, cmd 0x03) and streams the PL
     bitstream from QSPI offset 0x00010000 (0xFC010000) into DEVCFG PCAP DMA.
  4. Waits for PCFG_DONE + D_P_DONE, then executes ps7_post_config.
  5. Holds ao486 in soft reset (0x43C0000C = 1), initializes PS SD0 (0xE0100000):
     - If an SD card is present and LBA 2047 starts with "486ROM20", loads
       64 KB (128 sectors from LBA 2048..2175) into PL BIOS ROM BRAM at 0x43C10000.
     - Otherwise keeps the built-in default BIOS ROM.
     - Reports sd_present (bit 7) to 0x43C00040 and releases ao486 reset.
  6. Enters continuous main loop servicing:
     - PS UART1 (0xE0001000) <-> PL AXI COM1 (0x43C00000)
     - 486 SD Card DMA Mailbox (0x43C00040/44/48) <-> PS SD0 <-> 128 MB DDR3
"""

import pathlib
import re
import struct
import subprocess
import sys

ROOT = pathlib.Path(r"c:\ZYNQ7020-i8086")
BUILD = ROOT / "build"
PS7_TCL = BUILD / "ps7_init_v23.tcl"
BIT_FILE = BUILD / "i486_8087_soc_v23.bit"
BOOTGEN = r"C:\AMDDesignTools\2026.1\Vivado\bin\bootgen.bat"

BIT_FLASH_OFFSET = 0x00010000
QSPI_LINEAR_BASE = 0xFC000000

# OCM scratch variables & stack (high OCM 0x0002_0000..0x0002_FFFF)
OCM_STACK_TOP = 0x0002FF00
OCM_SD_SCRATCH = 0x00028000  # 512B scratch buffer for LBA 2047 header check
OCM_SD_STATE   = 0x00028400  # [0]=sd_ok, [4]=sd_hc (1=block addr, 0=byte addr)

# ----------------------------------------------------------------------------
# Minimal ARMv7-A (Little-Endian) Assembler Helpers
# ----------------------------------------------------------------------------
AL = 0xE
EQ = 0x0
NE = 0x1

def mov_imm(rd, imm8, rot=0, cond=AL):
    return (cond << 28) | (1 << 25) | (0xD << 21) | (rd << 12) | ((rot & 0xF) << 8) | (imm8 & 0xFF)

def mov_reg(rd, rm, cond=AL):
    return (cond << 28) | (0xD << 21) | (rd << 12) | (rm & 0xF)

def lsl_imm(rd, rm, shift, cond=AL):
    return (cond << 28) | (0xD << 21) | (rd << 12) | ((shift & 0x1F) << 7) | (0 << 5) | (rm & 0xF)

def lsr_imm(rd, rm, shift, cond=AL):
    return (cond << 28) | (0xD << 21) | (rd << 12) | ((shift & 0x1F) << 7) | (1 << 5) | (rm & 0xF)

def mvn_imm(rd, imm8, rot=0, cond=AL):
    return (cond << 28) | (1 << 25) | (0xF << 21) | (rd << 12) | ((rot & 0xF) << 8) | (imm8 & 0xFF)

def orr_reg(rd, rn, rm, cond=AL):
    return (cond << 28) | (0xC << 21) | (rn << 16) | (rd << 12) | (rm & 0xF)

def orr_imm(rd, rn, imm8, rot=0, cond=AL):
    return (cond << 28) | (1 << 25) | (0xC << 21) | (rn << 16) | (rd << 12) | ((rot & 0xF) << 8) | (imm8 & 0xFF)

def bic_reg(rd, rn, rm, cond=AL):
    return (cond << 28) | (0xE << 21) | (rn << 16) | (rd << 12) | (rm & 0xF)

def and_reg(rd, rn, rm, cond=AL):
    return (cond << 28) | (0x0 << 21) | (rn << 16) | (rd << 12) | (rm & 0xF)

def tst_imm(rn, imm8, rot=0, cond=AL):
    return (cond << 28) | (1 << 25) | (0x8 << 21) | (1 << 20) | (rn << 16) | ((rot & 0xF) << 8) | (imm8 & 0xFF)

def tst_reg(rn, rm, cond=AL):
    return (cond << 28) | (0x8 << 21) | (1 << 20) | (rn << 16) | (rm & 0xF)

def cmp_imm(rn, imm8, cond=AL):
    return (cond << 28) | (1 << 25) | (0xA << 21) | (1 << 20) | (rn << 16) | (imm8 & 0xFF)

def cmp_reg(rn, rm, cond=AL):
    return (cond << 28) | (0xA << 21) | (1 << 20) | (rn << 16) | (rm & 0xF)

def add_imm(rd, rn, imm8, rot=0, cond=AL):
    return (cond << 28) | (1 << 25) | (0x4 << 21) | (rn << 16) | (rd << 12) | ((rot & 0xF) << 8) | (imm8 & 0xFF)

def sub_imm(rd, rn, imm8, s=0, cond=AL):
    return (cond << 28) | (1 << 25) | (0x2 << 21) | ((s & 1) << 20) | (rn << 16) | (rd << 12) | (imm8 & 0xFF)

def ldr_imm(rt, rn, off=0, cond=AL):
    u = 1 if off >= 0 else 0
    return (cond << 28) | (0x5 << 24) | (u << 23) | (1 << 20) | (rn << 16) | (rt << 12) | (abs(off) & 0xFFF)

def str_imm(rt, rn, off=0, cond=AL):
    u = 1 if off >= 0 else 0
    return (cond << 28) | (0x5 << 24) | (u << 23) | (rn << 16) | (rt << 12) | (abs(off) & 0xFFF)

def ldr_post(rt, rn, off=4, cond=AL):
    u = 1 if off >= 0 else 0
    return (cond << 28) | (0x4 << 24) | (u << 23) | (1 << 20) | (rn << 16) | (rt << 12) | (abs(off) & 0xFFF)

def str_post(rt, rn, off=4, cond=AL):
    u = 1 if off >= 0 else 0
    return (cond << 28) | (0x4 << 24) | (u << 23) | (rn << 16) | (rt << 12) | (abs(off) & 0xFFF)

def ldmia_w(rn, regmask, cond=AL):
    return (cond << 28) | (0x8B << 20) | (rn << 16) | (regmask & 0xFFFF)

def push_regs(regmask, cond=AL):
    # STMDB SP!, {regs}
    return (cond << 28) | (0x92 << 20) | (13 << 16) | (regmask & 0xFFFF)

def pop_regs(regmask, cond=AL):
    # LDMIA SP!, {regs}
    return (cond << 28) | (0x8B << 20) | (13 << 16) | (regmask & 0xFFFF)

def b_rel(delta_bytes, cond=AL):
    imm24 = ((delta_bytes - 8) >> 2) & 0xFFFFFF
    return (cond << 28) | (0xA << 24) | imm24

def bl_rel(delta_bytes, cond=AL):
    imm24 = ((delta_bytes - 8) >> 2) & 0xFFFFFF
    return (cond << 28) | (0xB << 24) | imm24

def bx_reg(rm, cond=AL):
    return (cond << 28) | 0x012FFF10 | (rm & 0xF)

def dsb():
    return 0xF57FF04F

def isb():
    return 0xF57FF06F


class ArmBuilder:
    def __init__(self, base_addr=0x00000000):
        self.base = base_addr
        self.words = []
        self.labels = {}
        self.fixups = []
        self.lit_pool = []

    def pc(self):
        return self.base + len(self.words) * 4

    def label(self, name):
        self.labels[name] = self.pc()

    def emit(self, w):
        self.words.append(w & 0xFFFFFFFF)

    def b(self, target, cond=AL):
        idx = len(self.words)
        self.words.append(0)
        self.fixups.append(('b', idx, target, cond))

    def bl(self, target, cond=AL):
        idx = len(self.words)
        self.words.append(0)
        self.fixups.append(('bl', idx, target, cond))

    def ldr_lit(self, rt, val_or_label, cond=AL):
        idx = len(self.words)
        self.words.append(0)
        self.lit_pool.append((idx, rt, val_or_label, cond))

    def emit_literals(self):
        lit_addrs = {}
        for idx, rt, val, cond in self.lit_pool:
            if val not in lit_addrs:
                lit_addrs[val] = self.pc()
                if isinstance(val, str):
                    self.words.append(0)
                    self.fixups.append(('abs', len(self.words) - 1, val, 0))
                else:
                    self.words.append(val & 0xFFFFFFFF)
            inst_pc = self.base + idx * 4
            delta = lit_addrs[val] - (inst_pc + 8)
            assert -4095 <= delta <= 4095, f"Literal out of range: {delta}"
            self.words[idx] = ldr_imm(rt, 15, delta, cond)
        self.lit_pool = []

    def emit_data_words(self, data_words):
        for w in data_words:
            self.words.append(w & 0xFFFFFFFF)

    def finish(self):
        self.emit_literals()
        for kind, idx, target, cond in self.fixups:
            t_addr = self.labels[target]
            if kind == 'b':
                self.words[idx] = b_rel(t_addr - (self.base + idx * 4), cond)
            elif kind == 'bl':
                self.words[idx] = bl_rel(t_addr - (self.base + idx * 4), cond)
            elif kind == 'abs':
                self.words[idx] = t_addr & 0xFFFFFFFF
        return b''.join(struct.pack('<I', w) for w in self.words)


def parse_ps7_procs(tcl_text, proc_names):
    ops = []
    for name in proc_names:
        m = re.search(rf'proc {name} \{{[^}}]*\}} \{{([\s\S]*?)\n\}}', tcl_text)
        if not m:
            raise RuntimeError(f"Procedure {name} not found in {PS7_TCL}")
        for raw in m.group(1).splitlines():
            line = raw.strip()
            if not line or line.startswith('#'):
                continue
            m1 = re.match(r'^mwr\s+-force\s+(0[xX][0-9A-Fa-f]+)\s+(0[xX][0-9A-Fa-f]+)', line)
            if m1:
                ops.append((1, int(m1.group(1), 16), 0xFFFFFFFF, int(m1.group(2), 16)))
                continue
            m2 = re.match(r'^mask_write\s+(0[xX][0-9A-Fa-f]+)\s+(0[xX][0-9A-Fa-f]+)\s+(0[xX][0-9A-Fa-f]+)', line)
            if m2:
                ops.append((2, int(m2.group(1), 16), int(m2.group(2), 16), int(m2.group(3), 16)))
                continue
            m3 = re.match(r'^mask_poll\s+(0[xX][0-9A-Fa-f]+)\s+(0[xX][0-9A-Fa-f]+)', line)
            if m3:
                ops.append((3, int(m3.group(1), 16), int(m3.group(2), 16), 0))
                continue
            m4 = re.match(r'^mask_delay\s+(0[xX][0-9A-Fa-f]+)\s+(\d+)', line)
            if m4:
                ops.append((4, int(m4.group(1), 16), int(m4.group(2)), 0))
                continue
            raise RuntimeError(f"Unsupported ps7_init line in {name}: {line}")
    ops.append((0, 0, 0, 0))
    return ops


def get_bitstream_word_count(bit_path):
    data = bit_path.read_bytes()
    idx = data.find(b'\xFF\xFF\xFF\xFF\xFF\xFF\xFF\xFF')
    if idx < 0:
        raise RuntimeError("Could not find bitstream sync header in .bit")
    raw_len = len(data) - idx
    assert raw_len % 4 == 0, f"Bitstream payload not 4-byte aligned: {raw_len}"
    return raw_len // 4


def write_arm_elf(elf_path, code_bytes, load_addr=0x00000000, entry_addr=0x00000000):
    ehdr_size = 52
    phdr_size = 32
    p_offset = 0x1000
    memsz = len(code_bytes)
    ehdr = struct.pack(
        '<16sHHIIIIIHHHHHH',
        b'\x7fELF\x01\x01\x01\x00' + b'\x00' * 8,
        2, 40, 1, entry_addr, ehdr_size, 0, 0x05000000,
        ehdr_size, phdr_size, 1, 0, 0, 0
    )
    phdr = struct.pack(
        '<IIIIIIII',
        1, p_offset, load_addr, load_addr, len(code_bytes), memsz, 7, 0x1000
    )
    pad = b'\x00' * (p_offset - len(ehdr) - len(phdr))
    elf_path.write_bytes(ehdr + phdr + pad + code_bytes)


def emit_sd_subroutines(a):
    """Emit SD0 (0xE0100000) helper routines: sd_cmd, sd_init, sd_rw_sector."""
    # ------------------------------------------------------------------------
    # sd_cmd(R0=cmd_xmode_word, R1=arg) -> R0=0 if OK else -1, R1=RESP0
    # Uses R4=SD0 base (preserved), clobbers R0-R3, R12
    # ------------------------------------------------------------------------
    a.label('sd_cmd')
    a.emit(push_regs((1<<4)|(1<<5)|(1<<14)))
    a.ldr_lit(4, 0xE0100000)
    # Wait CMD_INHIBIT & DAT_INHIBIT clear (with timeout)
    a.ldr_lit(5, 200000)
    a.label('sd_cmd_wait_inh')
    a.emit(ldr_imm(2, 4, 0x24))
    a.emit(tst_imm(2, 0x03))
    a.b('sd_cmd_issue', cond=EQ)
    a.emit(sub_imm(5, 5, 1, s=1))
    a.b('sd_cmd_wait_inh', cond=NE)
    a.emit(mvn_imm(0, 0))
    a.emit(pop_regs((1<<4)|(1<<5)|(1<<15)))

    a.label('sd_cmd_issue')
    a.emit(mvn_imm(2, 0))
    a.emit(str_imm(2, 4, 0x30))       # Clear INT_STATUS
    a.emit(str_imm(1, 4, 0x08))       # ARGUMENT
    a.emit(str_imm(0, 4, 0x0C))       # XFER_MODE | CMD
    a.emit(dsb())

    # Wait CMD_COMPLETE (bit 0) or ERR_INT (bit 15 = 0x8000)
    a.ldr_lit(5, 200000)
    a.label('sd_cmd_wait_cc')
    a.emit(ldr_imm(2, 4, 0x30))
    a.emit(tst_imm(2, 0x80, rot=12))  # 0x80 ROR 24 = 0x8000
    a.b('sd_cmd_err', cond=NE)
    a.emit(tst_imm(2, 0x01))
    a.b('sd_cmd_ok', cond=NE)
    a.emit(sub_imm(5, 5, 1, s=1))
    a.b('sd_cmd_wait_cc', cond=NE)

    a.label('sd_cmd_err')
    # Reset CMD/DAT lines on error
    a.emit(ldr_imm(2, 4, 0x2C))
    a.ldr_lit(3, 0x06000000)          # SW_RST_CMD | SW_RST_DAT
    a.emit(orr_reg(2, 2, 3))
    a.emit(str_imm(2, 4, 0x2C))
    a.emit(mvn_imm(2, 0))
    a.emit(str_imm(2, 4, 0x30))
    a.emit(mvn_imm(0, 0))             # return -1
    a.emit(pop_regs((1<<4)|(1<<5)|(1<<15)))

    a.label('sd_cmd_ok')
    a.emit(mov_imm(2, 1))
    a.emit(str_imm(2, 4, 0x30))       # Clear CMD_COMPLETE
    a.emit(ldr_imm(1, 4, 0x10))       # R1 = RESP0
    a.emit(mov_imm(0, 0))             # return 0
    a.emit(pop_regs((1<<4)|(1<<5)|(1<<15)))

    # ------------------------------------------------------------------------
    # sd_init() -> R0=1 if card ready else 0; stores [sd_ok, sd_hc] at OCM_SD_STATE
    # ------------------------------------------------------------------------
    a.label('sd_init')
    a.emit(push_regs((1<<4)|(1<<5)|(1<<6)|(1<<7)|(1<<14)))
    a.ldr_lit(4, 0xE0100000)
    a.ldr_lit(7, OCM_SD_STATE)
    a.emit(mov_imm(0, 0))
    a.emit(str_imm(0, 7, 0))          # sd_ok = 0
    a.emit(str_imm(0, 7, 4))          # sd_hc = 0

    # SW_RST_ALL (0x2C bit 24)
    a.ldr_lit(0, 0x01000000)
    a.emit(str_imm(0, 4, 0x2C))
    a.ldr_lit(5, 100000)
    a.label('sd_rst_wait')
    a.emit(ldr_imm(1, 4, 0x2C))
    a.emit(tst_reg(1, 0))
    a.b('sd_rst_done', cond=EQ)
    a.emit(sub_imm(5, 5, 1, s=1))
    a.b('sd_rst_wait', cond=NE)
    a.b('sd_init_fail')

    a.label('sd_rst_done')
    # Clock Control: timeout=0xE, div=0x80 (~390 kHz), IntClkEn=1
    a.ldr_lit(0, 0x000E8001)
    a.emit(str_imm(0, 4, 0x2C))
    a.ldr_lit(5, 100000)
    a.label('sd_clk_wait')
    a.emit(ldr_imm(1, 4, 0x2C))
    a.emit(tst_imm(1, 0x02))          # IntClkStable
    a.b('sd_clk_en', cond=NE)
    a.emit(sub_imm(5, 5, 1, s=1))
    a.b('sd_clk_wait', cond=NE)
    a.b('sd_init_fail')

    a.label('sd_clk_en')
    a.emit(orr_imm(1, 1, 0x04))       # SDClkEn
    a.emit(str_imm(1, 4, 0x2C))
    a.ldr_lit(0, 0x00000F00)          # 3.3V + Bus Power On
    a.emit(str_imm(0, 4, 0x28))
    a.ldr_lit(0, 0x01FF00FF)          # Enable status bits
    a.emit(str_imm(0, 4, 0x34))
    a.emit(mvn_imm(0, 0))
    a.emit(str_imm(0, 4, 0x30))       # Clear status

    # Brief settle delay
    a.ldr_lit(5, 20000)
    a.label('sd_settle')
    a.emit(sub_imm(5, 5, 1, s=1))
    a.b('sd_settle', cond=NE)

    # CMD0 (GO_IDLE_STATE): cmd=0x0000_0000, arg=0
    a.emit(mov_imm(0, 0))
    a.emit(mov_imm(1, 0))
    a.bl('sd_cmd')
    a.emit(cmp_imm(0, 0))
    a.b('sd_init_fail', cond=NE)

    # CMD8 (SEND_IF_COND): cmd=(8<<8)|0x1A -> 0x081A_0000, arg=0x000001AA
    a.ldr_lit(0, 0x081A0000)
    a.ldr_lit(1, 0x000001AA)
    a.bl('sd_cmd')
    # Ignore CMD8 failure for v1.x cards, proceed to ACMD41 loop with bounded retries
    a.ldr_lit(6, 300)
    a.label('sd_acmd41_loop')
    # CMD55 (APP_CMD): cmd=(55<<8)|0x1A -> 0x371A_0000, arg=0
    a.ldr_lit(0, 0x371A0000)
    a.emit(mov_imm(1, 0))
    a.bl('sd_cmd')
    a.emit(cmp_imm(0, 0))
    a.b('sd_init_fail', cond=NE)
    # ACMD41 (SD_SEND_OP_COND): cmd=(41<<8)|0x02 -> 0x2902_0000, arg=0x40300000
    a.ldr_lit(0, 0x29020000)
    a.ldr_lit(1, 0x40300000)
    a.bl('sd_cmd')
    a.emit(cmp_imm(0, 0))
    a.b('sd_init_fail', cond=NE)
    # Check OCR busy bit (bit 31)
    a.emit(tst_imm(1, 0x80, rot=4))   # 0x80 ROR 8 = 0x80000000
    a.b('sd_acmd41_done', cond=NE)
    # Short delay between retries
    a.ldr_lit(5, 10000)
    a.label('sd_acmd_dly')
    a.emit(sub_imm(5, 5, 1, s=1))
    a.b('sd_acmd_dly', cond=NE)
    a.emit(sub_imm(6, 6, 1, s=1))
    a.b('sd_acmd41_loop', cond=NE)
    a.b('sd_init_fail')

    a.label('sd_acmd41_done')
    # Save CCS (bit 30) into sd_hc
    a.emit(mov_imm(2, 0))
    a.emit(tst_imm(1, 0x40, rot=4))   # 0x40 ROR 8 = 0x40000000
    a.emit(mov_imm(2, 1, cond=NE))
    a.emit(str_imm(2, 7, 4))          # sd_hc

    # CMD2 (ALL_SEND_CID): cmd=(2<<8)|0x09 -> 0x0209_0000
    a.ldr_lit(0, 0x02090000)
    a.emit(mov_imm(1, 0))
    a.bl('sd_cmd')
    a.emit(cmp_imm(0, 0))
    a.b('sd_init_fail', cond=NE)

    # CMD3 (SEND_RELATIVE_ADDR): cmd=(3<<8)|0x1A -> 0x031A_0000 -> R1=RCA<<16
    a.ldr_lit(0, 0x031A0000)
    a.emit(mov_imm(1, 0))
    a.bl('sd_cmd')
    a.emit(cmp_imm(0, 0))
    a.b('sd_init_fail', cond=NE)
    a.ldr_lit(2, 0xFFFF0000)
    a.emit(and_reg(6, 1, 2))          # R6 = RCA << 16

    # CMD7 (SELECT_CARD): cmd=(7<<8)|0x1B -> 0x071B_0000, arg=RCA<<16
    a.ldr_lit(0, 0x071B0000)
    a.emit(mov_reg(1, 6))
    a.bl('sd_cmd')
    a.emit(cmp_imm(0, 0))
    a.b('sd_init_fail', cond=NE)

    # Speed up SDCLK to ~12.5 MHz (div=0x04)
    a.ldr_lit(0, 0x000E0401)
    a.emit(str_imm(0, 4, 0x2C))
    a.ldr_lit(5, 100000)
    a.label('sd_fast_wait')
    a.emit(ldr_imm(1, 4, 0x2C))
    a.emit(tst_imm(1, 0x02))
    a.b('sd_fast_en', cond=NE)
    a.emit(sub_imm(5, 5, 1, s=1))
    a.b('sd_fast_wait', cond=NE)
    a.b('sd_init_fail')

    a.label('sd_fast_en')
    a.emit(orr_imm(1, 1, 0x04))
    a.emit(str_imm(1, 4, 0x2C))

    # CMD16 (SET_BLOCKLEN = 512): cmd=(16<<8)|0x1A -> 0x101A_0000
    a.ldr_lit(0, 0x101A0000)
    a.ldr_lit(1, 512)
    a.bl('sd_cmd')
    a.emit(cmp_imm(0, 0))
    a.b('sd_init_fail', cond=NE)

    a.emit(mov_imm(0, 1))
    a.emit(str_imm(0, 7, 0))          # sd_ok = 1
    a.emit(pop_regs((1<<4)|(1<<5)|(1<<6)|(1<<7)|(1<<15)))

    a.label('sd_init_fail')
    a.emit(mov_imm(0, 0))
    a.emit(pop_regs((1<<4)|(1<<5)|(1<<6)|(1<<7)|(1<<15)))

    # ------------------------------------------------------------------------
    # sd_rw_sector(R0=lba, R1=buf_addr, R2=is_write) -> R0=0 if OK else -1
    # ------------------------------------------------------------------------
    a.label('sd_rw_sector')
    a.emit(push_regs((1<<4)|(1<<5)|(1<<6)|(1<<7)|(1<<8)|(1<<14)))
    a.ldr_lit(4, 0xE0100000)
    a.mov_buf = a.emit(mov_reg(6, 1)) # R6 = buf_addr
    a.emit(mov_reg(7, 2))             # R7 = is_write

    # If sd_hc == 0, convert LBA to byte address (LBA << 9)
    a.ldr_lit(5, OCM_SD_STATE)
    a.emit(ldr_imm(3, 5, 4))
    a.emit(cmp_imm(3, 0))
    a.emit(lsl_imm(0, 0, 9, cond=EQ))
    a.emit(mov_reg(8, 0))             # R8 = SD arg (LBA or byte addr)

    # Set Block Size = 512, Block Count = 1
    a.ldr_lit(0, 0x00010200)
    a.emit(str_imm(0, 4, 0x04))

    # Issue CMD17 (read) or CMD24 (write)
    a.emit(cmp_imm(7, 0))
    a.b('sd_do_write', cond=NE)
    # READ: CMD17 = (17<<8)|0x3A = 0x113A, XFER_MODE = 0x0010 (DATA_READ)
    a.ldr_lit(0, 0x113A0010)
    a.emit(mov_reg(1, 8))
    a.bl('sd_cmd')
    a.emit(cmp_imm(0, 0))
    a.b('sd_rw_err', cond=NE)

    # Wait BUF_READ_READY (bit 5 = 0x20)
    a.ldr_lit(5, 300000)
    a.label('sd_wait_brr')
    a.emit(ldr_imm(2, 4, 0x30))
    a.emit(tst_imm(2, 0x80, rot=12))
    a.b('sd_rw_err', cond=NE)
    a.emit(tst_imm(2, 0x20))
    a.b('sd_read_fifo', cond=NE)
    a.emit(sub_imm(5, 5, 1, s=1))
    a.b('sd_wait_brr', cond=NE)
    a.b('sd_rw_err')

    a.label('sd_read_fifo')
    a.emit(mov_imm(2, 0x20))
    a.emit(str_imm(2, 4, 0x30))
    a.emit(mov_imm(5, 128))           # 128 x 32-bit words = 512 bytes
    a.label('sd_read_loop')
    a.emit(ldr_imm(2, 4, 0x20))
    a.emit(str_post(2, 6, 4))
    a.emit(sub_imm(5, 5, 1, s=1))
    a.b('sd_read_loop', cond=NE)
    a.b('sd_wait_xc')

    a.label('sd_do_write')
    # WRITE: CMD24 = (24<<8)|0x3A = 0x183A, XFER_MODE = 0x0000 (DATA_WRITE)
    a.ldr_lit(0, 0x183A0000)
    a.emit(mov_reg(1, 8))
    a.bl('sd_cmd')
    a.emit(cmp_imm(0, 0))
    a.b('sd_rw_err', cond=NE)

    # Wait BUF_WRITE_READY (bit 4 = 0x10)
    a.ldr_lit(5, 300000)
    a.label('sd_wait_bwr')
    a.emit(ldr_imm(2, 4, 0x30))
    a.emit(tst_imm(2, 0x80, rot=12))
    a.b('sd_rw_err', cond=NE)
    a.emit(tst_imm(2, 0x10))
    a.b('sd_write_fifo', cond=NE)
    a.emit(sub_imm(5, 5, 1, s=1))
    a.b('sd_wait_bwr', cond=NE)
    a.b('sd_rw_err')

    a.label('sd_write_fifo')
    a.emit(mov_imm(2, 0x10))
    a.emit(str_imm(2, 4, 0x30))
    a.emit(mov_imm(5, 128))
    a.label('sd_write_loop')
    a.emit(ldr_post(2, 6, 4))
    a.emit(str_imm(2, 4, 0x20))
    a.emit(sub_imm(5, 5, 1, s=1))
    a.b('sd_write_loop', cond=NE)

    # Wait XFER_COMPLETE (bit 1 = 0x02)
    a.label('sd_wait_xc')
    a.ldr_lit(5, 500000)
    a.label('sd_wait_xc_loop')
    a.emit(ldr_imm(2, 4, 0x30))
    a.emit(tst_imm(2, 0x80, rot=12))
    a.b('sd_rw_err', cond=NE)
    a.emit(tst_imm(2, 0x02))
    a.b('sd_rw_ok', cond=NE)
    a.emit(sub_imm(5, 5, 1, s=1))
    a.b('sd_wait_xc_loop', cond=NE)

    a.label('sd_rw_err')
    a.emit(mvn_imm(2, 0))
    a.emit(str_imm(2, 4, 0x30))
    a.emit(mvn_imm(0, 0))
    a.emit(pop_regs((1<<4)|(1<<5)|(1<<6)|(1<<7)|(1<<8)|(1<<15)))

    a.label('sd_rw_ok')
    a.emit(mov_imm(2, 0x02))
    a.emit(str_imm(2, 4, 0x30))
    a.emit(mov_imm(0, 0))
    a.emit(pop_regs((1<<4)|(1<<5)|(1<<6)|(1<<7)|(1<<8)|(1<<15)))

    a.emit_literals()


def build_fsbl_elf(elf_path, init_ops, post_ops, bit_words, flash_init_only=False):
    a = ArmBuilder(0x00000000)

    a.label('_start')
    a.b('main')
    for _ in range(7):
        a.b('_start')

    # run_table(R0=ptr)
    a.label('run_table')
    a.emit(ldmia_w(0, (1<<1)|(1<<2)|(1<<3)|(1<<4)))
    a.emit(cmp_imm(1, 0))
    a.emit(bx_reg(14, cond=EQ))
    a.emit(cmp_imm(1, 1))
    a.b('op_mwr', cond=EQ)
    a.emit(cmp_imm(1, 2))
    a.b('op_mask_wr', cond=EQ)
    a.emit(cmp_imm(1, 4))
    a.b('op_delay', cond=EQ)
    # op==3: mask_poll
    a.label('op_poll')
    a.emit(ldr_imm(5, 2, 0))
    a.emit(tst_reg(5, 3))
    a.b('op_poll', cond=EQ)
    a.b('run_table')

    a.label('op_delay')
    a.emit(sub_imm(3, 3, 1, s=1))
    a.b('op_delay', cond=NE)
    a.b('run_table')

    a.label('op_mwr')
    a.emit(str_imm(4, 2, 0))
    a.emit(dsb())
    a.b('run_table')

    a.label('op_mask_wr')
    a.emit(ldr_imm(5, 2, 0))
    a.emit(bic_reg(5, 5, 3))
    a.emit(and_reg(4, 4, 3))
    a.emit(orr_reg(5, 5, 4))
    a.emit(str_imm(5, 2, 0))
    a.emit(dsb())
    a.b('run_table')

    if not flash_init_only:
        emit_sd_subroutines(a)

    # ------------------------------------------------------------------------
    # Main FSBL flow
    # ------------------------------------------------------------------------
    a.label('main')
    a.ldr_lit(13, OCM_STACK_TOP)      # SP = 0x0002FF00

    # 1. Run ps7_init (MIO, PLL, Clock, DDR3, Peripherals)
    a.ldr_lit(0, 'tbl_ps7_init')
    a.bl('run_table')

    if flash_init_only:
        a.label('init_done_loop')
        a.b('init_done_loop')
    else:
        # 2. Configure QSPI Linear Read (0xFC000000, cmd 0x03)
        a.ldr_lit(6, 0xE000D000)
        a.emit(mov_imm(1, 0))
        a.emit(str_imm(1, 6, 0x14))
        a.ldr_lit(1, 0x800800D1)
        a.emit(str_imm(1, 6, 0x00))
        a.ldr_lit(1, 0x80000003)
        a.emit(str_imm(1, 6, 0xA0))
        a.emit(mov_imm(1, 1))
        a.emit(str_imm(1, 6, 0x14))
        a.emit(dsb())
        a.emit(isb())

        # 3. Program PL Bitstream via DEVCFG PCAP DMA (0xF8007000)
        a.ldr_lit(7, 0xF8007000)
        a.ldr_lit(1, 0x757BDF0D)
        a.emit(str_imm(1, 7, 0x34))
        a.emit(ldr_imm(1, 7, 0x00))
        a.ldr_lit(2, 0x0C000000)
        a.emit(orr_reg(1, 1, 2))
        a.ldr_lit(2, 0x40000000)
        a.emit(bic_reg(1, 1, 2))
        a.emit(str_imm(1, 7, 0x00))
        a.emit(dsb())
        a.label('wait_init_lo')
        a.emit(ldr_imm(3, 7, 0x14))
        a.emit(tst_imm(3, 0x10))
        a.b('wait_init_lo', cond=NE)
        a.emit(orr_reg(1, 1, 2))
        a.emit(str_imm(1, 7, 0x00))
        a.emit(dsb())
        a.label('wait_init_hi')
        a.emit(ldr_imm(3, 7, 0x14))
        a.emit(tst_imm(3, 0x10))
        a.b('wait_init_hi', cond=EQ)

        a.emit(mvn_imm(1, 0))
        a.emit(str_imm(1, 7, 0x0C))
        a.ldr_lit(1, QSPI_LINEAR_BASE + BIT_FLASH_OFFSET)
        a.emit(str_imm(1, 7, 0x18))
        a.emit(mvn_imm(1, 0))
        a.emit(str_imm(1, 7, 0x1C))
        a.ldr_lit(1, bit_words)
        a.emit(str_imm(1, 7, 0x20))
        a.emit(str_imm(1, 7, 0x24))
        a.emit(dsb())

        a.label('wait_dp_done')
        a.emit(ldr_imm(3, 7, 0x0C))
        a.emit(tst_imm(3, 0x20, rot=12))
        a.b('wait_dp_done', cond=EQ)

        a.label('wait_pcfg_done')
        a.emit(ldr_imm(3, 7, 0x0C))
        a.emit(tst_imm(3, 0x04))
        a.b('wait_pcfg_done', cond=EQ)

        # 4. Run ps7_post_config
        a.ldr_lit(0, 'tbl_ps7_post')
        a.bl('run_table')

        # 5. Hold ao486 in soft reset, probe SD0, optionally load 64 KB ROM from LBA 2048..2175
        a.ldr_lit(5, 0x43C00000)
        a.emit(mov_imm(0, 1))
        a.emit(str_imm(0, 5, 0x0C))       # ctrl_soft_reset = 1

        a.bl('sd_init')                   # R0 = 1 if SD card ready
        a.emit(cmp_imm(0, 0))
        a.b('sd_no_card', cond=EQ)

        # Report sd_present=1 (bit 7 = 0x80) to 0x43C00040
        a.emit(mov_imm(0, 0x80))
        a.emit(str_imm(0, 5, 0x40))

        # Read LBA 2047 header into OCM_SD_SCRATCH
        a.ldr_lit(0, 2047)
        a.ldr_lit(1, OCM_SD_SCRATCH)
        a.emit(mov_imm(2, 0))
        a.bl('sd_rw_sector')
        a.emit(cmp_imm(0, 0))
        a.b('release_486', cond=NE)

        # Check magic "486ROM20" = [0x52363834, 0x30324D4F]
        a.ldr_lit(6, OCM_SD_SCRATCH)
        a.emit(ldr_imm(0, 6, 0))
        a.ldr_lit(1, 0x52363834)          # "486R"
        a.emit(cmp_reg(0, 1))
        a.b('release_486', cond=NE)
        a.emit(ldr_imm(0, 6, 4))
        a.ldr_lit(1, 0x30324D4F)          # "OM20"
        a.emit(cmp_reg(0, 1))
        a.b('release_486', cond=NE)

        # Magic matched! Load 128 sectors (LBA 2048..2175) -> 0x43C10000..0x43C1FFFF
        a.ldr_lit(6, 2048)                # R6 = current LBA
        a.ldr_lit(7, 0x43C10000)          # R7 = ROM BRAM AXI dest
        a.emit(mov_imm(8, 128))           # R8 = sector count
        a.label('rom_load_loop')
        a.emit(mov_reg(0, 6))
        a.emit(mov_reg(1, 7))
        a.emit(mov_imm(2, 0))
        a.bl('sd_rw_sector')
        a.emit(cmp_imm(0, 0))
        a.b('release_486', cond=NE)
        a.emit(add_imm(6, 6, 1))
        a.emit(add_imm(7, 7, 2, rot=12))  # 2 ROR 24 = 512 (0x200)
        a.emit(sub_imm(8, 8, 1, s=1))
        a.b('rom_load_loop', cond=NE)
        a.b('release_486')

        a.label('sd_no_card')
        a.emit(mov_imm(0, 0))
        a.emit(str_imm(0, 5, 0x40))       # sd_present = 0

        a.label('release_486')
        a.emit(mov_imm(0, 4))             # pulse ctrl_fifo_clr, ctrl_soft_reset=0
        a.emit(str_imm(0, 5, 0x0C))
        a.emit(dsb())

        # 6. Continuous main loop: UART1 <-> PL COM1 + 486 SD DMA Mailbox
        a.ldr_lit(4, 0xE0001000)          # R4 = PS UART1 base
        a.ldr_lit(5, 0x43C00000)          # R5 = PL i486_soc_axi base
        a.label('bridge_loop')

        # --- PL COM1 TX -> PS UART1 ---
        a.emit(ldr_imm(0, 5, 0x00))
        a.emit(tst_imm(0, 0x01))
        a.b('chk_rx', cond=EQ)
        a.emit(ldr_imm(1, 4, 0x2C))
        a.emit(tst_imm(1, 0x10))
        a.b('chk_rx', cond=NE)
        a.emit(ldr_imm(2, 5, 0x04))
        a.emit(str_imm(2, 4, 0x30))

        # --- PS UART1 -> PL COM1 RX ---
        a.label('chk_rx')
        a.emit(ldr_imm(1, 4, 0x2C))
        a.emit(tst_imm(1, 0x02))
        a.b('chk_sd', cond=NE)
        a.emit(ldr_imm(0, 5, 0x00))
        a.emit(tst_imm(0, 0x02))
        a.b('chk_sd', cond=EQ)
        a.emit(ldr_imm(2, 4, 0x30))
        a.emit(str_imm(2, 5, 0x08))

        # --- 486 SD Card DMA Mailbox (0x43C00040/44/48) ---
        a.label('chk_sd')
        a.emit(ldr_imm(0, 5, 0x40))
        a.emit(tst_imm(0, 0x01))          # sd_req_pending?
        a.b('bridge_loop', cond=EQ)

        # Check sd_present (bit 7)
        a.emit(tst_imm(0, 0x80))
        a.b('sd_mb_err_nocard', cond=EQ)

        # Save is_write (bit 1 -> 0 or 1) in R2, LBA in R0, DDR3 addr in R1
        a.emit(lsr_imm(2, 0, 1))
        a.emit(mov_imm(3, 1))
        a.emit(and_reg(2, 2, 3))
        a.emit(ldr_imm(0, 5, 0x44))       # sd_lba
        a.emit(ldr_imm(1, 5, 0x48))       # DDR3 physical addr (0x0800_0000..0x0FFF_FFFF)
        a.bl('sd_rw_sector')
        a.emit(cmp_imm(0, 0))
        a.b('sd_mb_ok', cond=EQ)

        # Error with card present: bit7=1, bit1=1 (err), bit0=1 (done pulse) -> 0x83
        a.emit(mov_imm(0, 0x83))
        a.emit(str_imm(0, 5, 0x40))
        a.b('bridge_loop')

        a.label('sd_mb_ok')
        # Success with card present: bit7=1, bit1=0, bit0=1 (done pulse) -> 0x81
        a.emit(mov_imm(0, 0x81))
        a.emit(str_imm(0, 5, 0x40))
        a.b('bridge_loop')

        a.label('sd_mb_err_nocard')
        # Error without card: bit7=0, bit1=1, bit0=1 -> 0x03
        a.emit(mov_imm(0, 0x03))
        a.emit(str_imm(0, 5, 0x40))
        a.b('bridge_loop')

    a.emit_literals()

    a.label('tbl_ps7_init')
    for op, addr, mask, val in init_ops:
        a.emit_data_words([op, addr, mask, val])

    a.label('tbl_ps7_post')
    for op, addr, mask, val in post_ops:
        a.emit_data_words([op, addr, mask, val])

    code = a.finish()
    write_arm_elf(elf_path, code, load_addr=0x00000000, entry_addr=0x00000000)
    print(f"Generated {elf_path}: {len(code)} bytes (bit_words={bit_words})")


def main(version="v23"):
    tcl_text = PS7_TCL.read_text(errors='ignore')
    init_ops = parse_ps7_procs(tcl_text, [
        'ps7_mio_init_data_3_0',
        'ps7_pll_init_data_3_0',
        'ps7_clock_init_data_3_0',
        'ps7_ddr_init_data_3_0',
        'ps7_peripherals_init_data_3_0',
    ])
    post_ops = parse_ps7_procs(tcl_text, ['ps7_post_config_3_0'])
    bit_words = get_bitstream_word_count(BIT_FILE)

    fsbl_elf = BUILD / f"fsbl_{version}.elf"
    build_fsbl_elf(fsbl_elf, init_ops, post_ops, bit_words, flash_init_only=False)
    fsbl_init = BUILD / f"fsbl_{version}_init_only.elf"
    build_fsbl_elf(fsbl_init, init_ops, post_ops, bit_words, flash_init_only=True)

    bif_path = BUILD / f"boot_{version}.bif"
    bif_path.write_text(
        "the_ROM_image:\n{\n"
        f"    [bootloader] {fsbl_elf.as_posix()}\n"
        f"    [offset = 0x{BIT_FLASH_OFFSET:X}] {BIT_FILE.as_posix()}\n"
        "}\n",
        encoding='ascii'
    )

    boot_bin = BUILD / f"BOOT_{version}.bin"
    cmd = [BOOTGEN, "-arch", "zynq", "-image", str(bif_path), "-o", str(boot_bin), "-w", "on"]
    print("Running:", " ".join(cmd))
    res = subprocess.run(cmd, capture_output=True, text=True)
    print(res.stdout)
    if res.returncode != 0:
        print(res.stderr)
        sys.exit(res.returncode)

    bdata = boot_bin.read_bytes()
    print(f"BOOT_{version}.bin size = {len(bdata)} bytes ({len(bdata)/1024/1024:.2f} MB)")
    hdr = bdata[BIT_FLASH_OFFSET:BIT_FLASH_OFFSET + 64]
    print(f"BOOT_{version}.bin @ 0x{BIT_FLASH_OFFSET:X}: {hdr[:32].hex()}")
    if b'\x66\x55\x99\xaa' in hdr or b'\xaa\x99\x55\x66' in hdr:
        print(f"Verified: Bitstream sync word present at 0x10000 in BOOT_{version}.bin!")
    else:
        print("WARNING: Sync word not in first 64 bytes at 0x10000!")

if __name__ == '__main__':
    main()
