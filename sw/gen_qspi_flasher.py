#!/usr/bin/env python3
"""
gen_qspi_flasher.py - Generates a tiny ARMv7 OCM QSPI Flash programmer (build/qspi_prog.bin)
for Zynq-7000 + Winbond W25Q256FVEI (0..16 MB range, 3-byte addressing).
Also splits build/BOOT.bin into 64 KB sector files in build/qspi_chunks/ for fast xsdb dow -data.

OCM Layout:
  0x00000000 : ARMv7 programmer code
  0x00001000 : Mailbox [0]=cmd (1=erase+prog+verify 64KB, 0=done), [1]=flash_addr, [2]=status (0=OK)
  0x00010000 : 64 KB sector data buffer
"""

import pathlib
import struct

from gen_boot_image import (
    ArmBuilder, AL, EQ, NE,
    mov_imm, mov_reg, orr_reg, bic_reg, and_reg,
    tst_imm, cmp_imm, add_imm, ldr_imm, str_imm, b_rel, bl_rel, bx_reg, dsb, isb
)

ROOT = pathlib.Path(r"c:\ZYNQ7020-i8086")
BUILD = ROOT / "build"

def sub_imm(rd, rn, imm8, cond=AL):
    return (cond << 28) | (1 << 25) | (0x2 << 21) | (1 << 20) | (rn << 16) | (rd << 12) | (imm8 & 0xFF)  # SUBS

def cmp_reg(rn, rm, cond=AL):
    return (cond << 28) | (0xA << 21) | (1 << 20) | (rn << 16) | (rm & 0xF)

def add_reg(rd, rn, rm, cond=AL):
    return (cond << 28) | (0x4 << 21) | (rn << 16) | (rd << 12) | (rm & 0xF)

def lsr_imm(rd, rm, sh, cond=AL):
    return (cond << 28) | (0xD << 21) | (rd << 12) | ((sh & 31) << 7) | (1 << 5) | (rm & 0xF)

def lsl_imm(rd, rm, sh, cond=AL):
    return (cond << 28) | (0xD << 21) | (rd << 12) | ((sh & 31) << 7) | (rm & 0xF)

def and_imm(rd, rn, imm8, cond=AL):
    return (cond << 28) | (1 << 25) | (0x0 << 21) | (rn << 16) | (rd << 12) | (imm8 & 0xFF)

def orr_imm(rd, rn, imm8, cond=AL):
    return (cond << 28) | (1 << 25) | (0xC << 21) | (rn << 16) | (rd << 12) | (imm8 & 0xFF)

def ldr_post(rt, rn, off=4, cond=AL):
    # LDR rt, [rn], #off
    return (cond << 28) | (0x4 << 24) | (1 << 23) | (1 << 20) | (rn << 16) | (rt << 12) | (off & 0xFFF)

def push_lr():
    # STMDB SP!, {LR} -> E92D4000
    return 0xE92D4000

def pop_pc():
    # LDMIA SP!, {PC} -> E8BD8000
    return 0xE8BD8000

def build_flasher():
    a = ArmBuilder(0x00000000)

    a.label('_start')
    a.ldr_lit(13, 0x00002000)         # SP = 0x00002000 (safe OCM stack)
    a.ldr_lit(10, 0x00001000)         # R10 = Mailbox base
    a.ldr_lit(11, 0xE000D000)         # R11 = QSPI controller base
    a.emit(mov_imm(0, 0))
    a.emit(str_imm(0, 10, 0))         # cmd = 0 (ready)
    a.emit(str_imm(0, 10, 8))         # status = 0

    # Main mailbox poll loop
    a.label('poll_cmd')
    a.emit(ldr_imm(0, 10, 0))
    a.emit(cmp_imm(0, 1))
    a.b('poll_cmd', cond=NE)

    # R8 = flash_addr
    a.emit(ldr_imm(8, 10, 4))

    # 1. Switch QSPI to Manual I/O mode (/8 baud = 25 MHz, 32b FIFO, CS deasserted)
    a.emit(mov_imm(0, 0))
    a.emit(str_imm(0, 11, 0x14))      # ENABLE = 0
    a.emit(str_imm(0, 11, 0xA0))      # LQSPI_CFG = 0
    a.ldr_lit(0, 0x8008C4D1)          # IFMODE=1, HOLD_B_DR=1, ManStart=1, ManCS=1, PCS=1, FIFO=11, /8, MASTER=1
    a.emit(str_imm(0, 11, 0x00))      # CONFIG
    a.emit(mov_imm(0, 1))
    a.emit(str_imm(0, 11, 0x14))      # ENABLE = 1
    a.bl('drain_rx')

    # 2. WREN + 64KB Block Erase (0xD8 + 3-byte BE flash_addr)
    a.bl('do_wren')
    a.emit(mov_reg(0, 8))             # R0 = flash_addr
    a.emit(mov_imm(1, 0xD8))          # cmd = 0xD8
    a.bl('pack_cmd_addr')             # R0 = (a0<<24)|(a1<<16)|(a2<<8)|cmd
    a.bl('cs_lo')
    a.emit(str_imm(0, 11, 0x1C))      # TXD0 (4 bytes)
    a.emit(mov_imm(3, 1))
    a.bl('xfer_wait_n')
    a.bl('cs_hi')
    a.bl('wait_wip')

    # 3. Program 256 pages (256 bytes each = 64 KB) from OCM 0x00010000
    a.ldr_lit(9, 0x00010000)          # R9 = src buffer ptr
    a.emit(mov_reg(7, 8))             # R7 = cur_flash_addr
    a.ldr_lit(6, 256)                 # R6 = page count = 256

    a.label('page_loop')
    a.bl('do_wren')
    a.emit(mov_reg(0, 7))
    a.emit(mov_imm(1, 0x02))          # Page Program (0x02)
    a.bl('pack_cmd_addr')
    a.bl('cs_lo')
    a.emit(str_imm(0, 11, 0x1C))      # TXD0: 4-byte cmd+addr

    # Send 64 words (256 bytes) in 2 bursts: 1+32=33 words, then 32 words
    a.emit(mov_imm(5, 32))
    a.label('burst1')
    a.emit(ldr_post(0, 9, 4))
    a.emit(str_imm(0, 11, 0x1C))
    a.emit(sub_imm(5, 5, 1))
    a.b('burst1', cond=NE)
    a.emit(mov_imm(3, 33))
    a.bl('xfer_wait_n')

    a.emit(mov_imm(5, 32))
    a.label('burst2')
    a.emit(ldr_post(0, 9, 4))
    a.emit(str_imm(0, 11, 0x1C))
    a.emit(sub_imm(5, 5, 1))
    a.b('burst2', cond=NE)
    a.emit(mov_imm(3, 32))
    a.bl('xfer_wait_n')

    a.bl('cs_hi')
    a.bl('wait_wip')

    a.ldr_lit(0, 256)
    a.emit(add_reg(7, 7, 0))          # cur_flash_addr += 256
    a.emit(sub_imm(6, 6, 1))
    a.b('page_loop', cond=NE)

    # 4. Switch to QSPI Linear Read Mode (0xFC000000) and verify all 16384 words
    a.emit(mov_imm(0, 0))
    a.emit(str_imm(0, 11, 0x14))      # ENABLE = 0
    a.ldr_lit(0, 0x800800D1)          # Linear mode CONFIG
    a.emit(str_imm(0, 11, 0x00))
    a.ldr_lit(0, 0x80000003)          # LQSPI_CFG: Linear Enable + 0x03 Read
    a.emit(str_imm(0, 11, 0xA0))
    a.emit(mov_imm(0, 1))
    a.emit(str_imm(0, 11, 0x14))      # ENABLE = 1
    a.emit(dsb())
    a.emit(isb())

    a.ldr_lit(7, 0xFC000000)
    a.emit(add_reg(7, 7, 8))          # R7 = 0xFC000000 + flash_addr
    a.ldr_lit(9, 0x00010000)          # R9 = expected buffer
    a.ldr_lit(6, 16384)               # R6 = word count (64 KB / 4)
    a.emit(mov_imm(4, 0))             # R4 = status (0 = OK)

    a.label('ver_loop')
    a.emit(ldr_post(0, 7, 4))         # R0 = flash word
    a.emit(ldr_post(1, 9, 4))         # R1 = expected word
    a.emit(cmp_reg(0, 1))
    a.b('ver_ok', cond=EQ)
    a.emit(mov_reg(4, 7))             # record mismatch addr (non-zero)
    a.b('ver_done')
    a.label('ver_ok')
    a.emit(sub_imm(6, 6, 1))
    a.b('ver_loop', cond=NE)

    a.label('ver_done')
    a.emit(str_imm(4, 10, 8))         # mailbox[2] = status
    a.emit(mov_imm(0, 0))
    a.emit(str_imm(0, 10, 0))         # mailbox[0] = 0 (done!)
    a.b('poll_cmd')

    # ------------------------------------------------------------------------
    # Helper subroutines (clobber R0-R3 only)
    # ------------------------------------------------------------------------
    a.label('cs_lo')
    a.ldr_lit(12, 0x8008C0D9)
    a.emit(str_imm(12, 11, 0x00))
    a.emit(bx_reg(14))

    a.label('cs_hi')
    a.ldr_lit(12, 0x8008C4D9)
    a.emit(str_imm(12, 11, 0x00))
    a.emit(bx_reg(14))

    a.label('drain_rx')
    a.emit(ldr_imm(12, 11, 0x04))     # INTR_STS
    a.emit(tst_imm(12, 0x10))         # RX_FIFO_NOT_EMPTY
    a.emit(bx_reg(14, cond=EQ))
    a.emit(ldr_imm(12, 11, 0x20))     # RXD
    a.b('drain_rx')

    # Start manual transfer and wait until exactly R3 words have been received in RXD
    a.label('xfer_wait_n')
    a.emit(push_lr())
    a.ldr_lit(12, 0x8009C0D9)         # Man_start_com (bit 16)
    a.emit(str_imm(12, 11, 0x00))
    a.label('rx_cnt_lp')
    a.emit(ldr_imm(12, 11, 0x04))
    a.emit(tst_imm(12, 0x10))         # RX_FIFO_NOT_EMPTY
    a.b('rx_cnt_lp', cond=EQ)
    a.emit(ldr_imm(12, 11, 0x20))     # pop RXD word
    a.emit(sub_imm(3, 3, 1))
    a.b('rx_cnt_lp', cond=NE)
    a.emit(pop_pc())

    a.label('do_wren')
    a.emit(push_lr())
    a.bl('cs_lo')
    a.emit(mov_imm(0, 0x06))
    a.emit(str_imm(0, 11, 0x80))      # TXD1 (1-byte write!)
    a.emit(mov_imm(3, 1))
    a.bl('xfer_wait_n')
    a.bl('cs_hi')
    a.emit(pop_pc())

    a.label('wait_wip')
    a.emit(push_lr())
    a.label('wip_lp')
    a.bl('cs_lo')
    a.emit(mov_imm(0, 0x05))          # RDSR via TXD0 (4 bytes: cmd 0x05 + 3 dummy)
    a.emit(str_imm(0, 11, 0x1C))      # TXD0 -> RXD[15:8] = SR1 unambiguously
    a.ldr_lit(12, 0x8009C0D9)
    a.emit(str_imm(12, 11, 0x00))
    a.label('wip_rx')
    a.emit(ldr_imm(0, 11, 0x04))
    a.emit(tst_imm(0, 0x10))          # RX_FIFO_NOT_EMPTY
    a.b('wip_rx', cond=EQ)
    a.emit(ldr_imm(2, 11, 0x20))      # RXD: byte1 [15:8] = SR1
    a.bl('cs_hi')
    a.emit(lsr_imm(2, 2, 8))
    a.emit(tst_imm(2, 0x01))          # WIP bit 0
    a.b('wip_lp', cond=NE)
    a.emit(pop_pc())

    # Pack (R0=addr24, R1=cmd8) -> R0 = (addr[7:0]<<24) | (addr[15:8]<<16) | (addr[23:16]<<8) | cmd8
    a.label('pack_cmd_addr')
    a.emit(lsr_imm(2, 0, 16))
    a.emit(and_imm(2, 2, 0xFF))
    a.emit(lsl_imm(2, 2, 8))
    a.emit(orr_reg(1, 1, 2))          # R1 |= addr[23:16] << 8
    a.emit(lsr_imm(2, 0, 8))
    a.emit(and_imm(2, 2, 0xFF))
    a.emit(lsl_imm(2, 2, 16))
    a.emit(orr_reg(1, 1, 2))          # R1 |= addr[15:8] << 16
    a.emit(and_imm(2, 0, 0xFF))
    a.emit(lsl_imm(2, 2, 24))
    a.emit(orr_reg(0, 1, 2))          # R0 = result
    a.emit(bx_reg(14))

    code = a.finish()
    out_bin = BUILD / "qspi_prog.bin"
    out_bin.write_bytes(code)
    print(f"Generated {out_bin}: {len(code)} bytes")

def split_boot_bin():
    boot_data = (BUILD / "BOOT.bin").read_bytes()
    chunk_dir = BUILD / "qspi_chunks"
    chunk_dir.mkdir(exist_ok=True)
    for old in chunk_dir.glob("sec_*.bin"):
        old.unlink()
    n_sec = (len(boot_data) + 65535) // 65536
    for s in range(n_sec):
        chunk = boot_data[s * 65536 : (s + 1) * 65536]
        if len(chunk) < 65536:
            chunk = chunk + b'\xFF' * (65536 - len(chunk))
        (chunk_dir / f"sec_{s:03d}.bin").write_bytes(chunk)
    print(f"Split BOOT.bin ({len(boot_data)} bytes) into {n_sec} x 64KB chunks in {chunk_dir}")
    return n_sec

if __name__ == '__main__':
    build_flasher()
    split_boot_bin()
