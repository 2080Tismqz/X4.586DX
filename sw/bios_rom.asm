; ============================================================================
; bios_rom.asm - Mizar Z7020 i8086 + i8087 BIOS, Hardware POST & Serial Monitor
; Assembled at F000:0000 (Physical 0xF0000..0xFFFFF, Reset Vector F000:FFF0)
; ============================================================================

ORG 0000h

; RAM Scratchpad (DS = 0000h)
SCR_BASE    EQU 0500h
FPU_SW      EQU 0500h
FPU_CW      EQU 0502h
FPU_TMP16   EQU 0504h
FPU_TMP32   EQU 0508h
FPU_BCD     EQU 0510h   ; 10 bytes (0510..0519)
FPU_BCD_HI  EQU 0518h
FPU_ENV     EQU 0520h   ; 14 bytes
DUMP_SEG    EQU 0530h
DUMP_OFF    EQU 0532h
POST_ERR    EQU 0534h
LINE_BUF    EQU 0540h   ; 80-byte input line buffer
LINE_LEN    EQU 0590h
MAN_CX      EQU 05A0h   ; 4 bytes (fp32)
MAN_CY      EQU 05A4h   ; 4 bytes (fp32)
MAN_X0      EQU 05A8h   ; 4 bytes
MAN_Y0      EQU 05ACh   ; 4 bytes
MAN_TMP     EQU 05B0h   ; 4 bytes
VGA_CUR     EQU 05B8h   ; 2 bytes: HDMI 80x25 cursor byte offset (0..3998)

COM1        EQU 03F8h

; ----------------------------------------------------------------------------
; Entry Point (jumped to from F000:FFF0)
; ----------------------------------------------------------------------------
start:
    CLI
    CLD
    XOR AX, AX
    MOV SS, AX
    MOV SP, 7C00h
    MOV DS, AX
    MOV ES, AX

    ; Clear RAM scratchpad 0500h..0600h
    MOV DI, 0500h
    MOV CX, 0080h
    REP STOSW

    ; Initialize 8259A PIC (vectors 08h..0Fh, all masked)
    MOV AL, 13h
    OUT 20h, AL
    MOV AL, 08h
    OUT 21h, AL
    MOV AL, 01h
    OUT 21h, AL
    MOV AL, 0FFh
    OUT 21h, AL

    ; Initialize COM1 (115200 8N1, FIFO enabled)
    MOV DX, COM1 + 3
    MOV AL, 80h
    OUT DX, AL          ; DLAB=1
    MOV DX, COM1 + 0
    MOV AL, 01h
    OUT DX, AL          ; DLL=1
    MOV DX, COM1 + 1
    MOV AL, 00h
    OUT DX, AL          ; DLM=0
    MOV DX, COM1 + 3
    MOV AL, 03h
    OUT DX, AL          ; 8N1
    MOV DX, COM1 + 2
    MOV AL, 07h
    OUT DX, AL          ; Enable & clear FIFOs
    MOV DX, COM1 + 4
    MOV AL, 03h
    OUT DX, AL          ; DTR + RTS

    ; Setup IVT vectors
    MOV WORD PTR [0000h], isr_div0
    MOV WORD PTR [0002h], CS
    MOV WORD PTR [0040h], isr_int10h
    MOV WORD PTR [0042h], CS
    MOV WORD PTR [0058h], isr_int16h
    MOV WORD PTR [005Ah], CS
    MOV WORD PTR [0084h], isr_int21h
    MOV WORD PTR [0086h], CS

    ; Default dump address 0000:0500
    MOV WORD PTR [DUMP_SEG], 0000h
    MOV WORD PTR [DUMP_OFF], 0500h

    ; Clear HDMI 80x25 Text VRAM (B800:0000, 2000 cells = space + 07h attr)
    MOV AX, 0B800h
    MOV ES, AX
    XOR DI, DI
    MOV AX, 0720h
    MOV CX, 2000
    REP STOSW
    XOR AX, AX
    MOV ES, AX
    MOV WORD PTR [VGA_CUR], 0000h

    ; Print Boot Banner
    MOV SI, str_banner
    CALL print_rom_str

    ; Run i8086 + i8087 POST
    CALL run_post

    ; Enter interactive serial monitor
    JMP monitor_loop

; ----------------------------------------------------------------------------
; IVT Handlers (INT 00h, INT 10h, INT 16h, INT 21h)
; ----------------------------------------------------------------------------
isr_div0:
    MOV SI, str_div0
    CALL print_rom_str
    IRET

isr_int10h:
    CMP AH, 0Eh
    JNE .done10
    CALL uart_putc
.done10:
    IRET

isr_int16h:
    CMP AH, 00h
    JE .wait_key
    CMP AH, 01h
    JE .peek_key
    IRET
.wait_key:
    CALL uart_getc
    IRET
.peek_key:
    PUSH DX
    MOV DX, COM1 + 5
    IN AL, DX
    TEST AL, 01h
    POP DX
    IRET

isr_int21h:
    CMP AH, 01h
    JE .dos_getc
    CMP AH, 02h
    JE .dos_putc
    CMP AH, 09h
    JE .dos_puts
    CMP AH, 4Ch
    JE .dos_exit
    IRET
.dos_getc:
    CALL uart_getc
    CALL uart_putc
    IRET
.dos_putc:
    MOV AL, DL
    CALL uart_putc
    IRET
.dos_puts:
    PUSH SI
    MOV SI, DX
.d9_lp:
    LODSB
    CMP AL, '$'
    JE .d9_dn
    CALL uart_putc
    JMP .d9_lp
.d9_dn:
    POP SI
    IRET
.dos_exit:
    MOV SI, str_ret_mon
    CALL print_rom_str
    XOR AX, AX
    MOV SS, AX
    MOV SP, 7C00h
    MOV DS, AX
    MOV ES, AX
    JMP monitor_loop

; ----------------------------------------------------------------------------
; UART Helpers (COM1 0x3F8)
; ----------------------------------------------------------------------------
uart_putc:
    PUSH DX
    PUSH AX
    MOV DX, COM1 + 5
.wait_tx:
    IN AL, DX
    TEST AL, 20h
    JZ .wait_tx
    POP AX
    MOV DX, COM1
    OUT DX, AL
    CALL vga_putc
    POP DX
    RET

; Mirror character in AL to HDMI 80x25 Text VRAM (B800:0000)
vga_putc:
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH DI
    PUSH SI
    PUSH ES
    MOV BX, 0B800h
    MOV ES, BX
    MOV DI, WORD PTR [VGA_CUR]
    CMP AL, 13
    JE .vp_cr
    CMP AL, 10
    JE .vp_lf
    CMP AL, 8
    JE .vp_bs
    MOV AH, 0Fh                 ; Bright white on black
    MOV WORD PTR [ES:DI], AX
    ADD DI, 2
    JMP .vp_chk_scroll
.vp_cr:
    ; Snap DI to start of current row (DI = DI - (DI % 160))
    MOV AX, DI
    XOR DX, DX
    MOV BX, 160
    DIV BX
    SUB DI, DX
    JMP .vp_save
.vp_lf:
    ADD DI, 160
    JMP .vp_chk_scroll
.vp_bs:
    CMP DI, 2
    JB .vp_save
    SUB DI, 2
    MOV AX, 0720h
    MOV WORD PTR [ES:DI], AX
    JMP .vp_save
.vp_chk_scroll:
    CMP DI, 4000
    JB .vp_save
    ; Scroll rows 1..24 up to 0..23
    PUSH DS
    MOV AX, 0B800h
    MOV DS, AX
    MOV SI, 160
    XOR DI, DI
    MOV CX, 1920
    REP MOVSW
    POP DS
    MOV DI, 3840
    MOV AX, 0720h
    MOV CX, 80
    REP STOSW
    MOV DI, 3840
.vp_save:
    MOV WORD PTR [VGA_CUR], DI
    POP ES
    POP SI
    POP DI
    POP DX
    POP CX
    POP BX
    POP AX
    RET

uart_getc:
    PUSH DX
    MOV DX, COM1 + 5
.wait_rx:
    IN AL, DX
    TEST AL, 01h
    JZ .wait_rx
    MOV DX, COM1
    IN AL, DX
    POP DX
    RET

print_crlf:
    MOV AL, 13
    CALL uart_putc
    MOV AL, 10
    CALL uart_putc
    RET

print_space:
    MOV AL, ' '
    CALL uart_putc
    RET

; Print 0-terminated string at CS:SI
print_rom_str:
    PUSH AX
    PUSH SI
.lp:
    CS
    LODSB
    OR AL, AL
    JZ .dn
    CALL uart_putc
    JMP .lp
.dn:
    POP SI
    POP AX
    RET

; Print hex nibble/byte/word
print_hex4:
    PUSH AX
    AND AL, 0Fh
    CMP AL, 10
    JB .dig
    ADD AL, 'A' - 10
    JMP .out
.dig:
    ADD AL, '0'
.out:
    CALL uart_putc
    POP AX
    RET

print_hex8:
    PUSH AX
    PUSH CX
    MOV CL, 4
    SHR AL, CL
    CALL print_hex4
    POP CX
    POP AX
    CALL print_hex4
    RET

print_hex16:
    PUSH AX
    MOV AL, AH
    CALL print_hex8
    POP AX
    CALL print_hex8
    RET

; ----------------------------------------------------------------------------
; Power-On Self Test (i8086 + i8087)
; ----------------------------------------------------------------------------
run_post:
    MOV WORD PTR [POST_ERR], 0000h
    MOV AL, 01h
    OUT 80h, AL

    ; --- 1. i8086 CPU Core Test ---
    MOV SI, str_post_cpu
    CALL print_rom_str

    ; ALU + Flags
    MOV AX, 1234h
    ADD AX, 5678h
    CMP AX, 68ACh
    JNE .cpu_fail

    MOV AX, 8000h
    ADD AX, 8000h
    JNO .cpu_fail
    JNC .cpu_fail
    JNZ .cpu_fail

    ; MUL / IMUL / DIV / IDIV
    MOV AX, 1234
    MOV BX, 56
    MUL BX              ; 69104 = 0x10DF0 -> DX=1, AX=0DF0h
    CMP DX, 0001h
    JNE .cpu_fail
    CMP AX, 0DF0h
    JNE .cpu_fail
    JMP .mul_check
.cpu_fail:
    JMP post_fail

.mul_check:
    MOV AX, 1000
    MOV BX, 70
    MUL BX              ; 70000 = 0x11170 -> DX=1, AX=1170h
    CMP DX, 0001h
    JNE .cpu_fail
    CMP AX, 1170h
    JNE .cpu_fail

    MOV BX, 35
    DIV BX              ; 70000 / 35 = 2000 (rem 0)
    CMP AX, 2000
    JNE .cpu_fail
    OR DX, DX
    JNZ .cpu_fail

    MOV AX, -1234
    CWD
    MOV BX, -7
    IDIV BX             ; -1234 / -7 = 176 rem -2
    CMP AX, 176
    JNE .cpu_fail
    CMP DX, -2
    JNE .cpu_fail

    ; REP STOSW + REP MOVSW
    MOV DI, 0600h
    MOV AX, 5AA5h
    MOV CX, 4
    REP STOSW
    MOV SI, 0600h
    MOV DI, 0620h
    MOV CX, 4
    REP MOVSW
    CMP WORD PTR [0626h], 5AA5h
    JNE .cpu_fail

    ; INT 10h teletype check
    MOV AH, 0Eh
    MOV AL, 'O'
    INT 10h
    MOV AL, 'K'
    INT 10h
    CALL print_crlf

    ; --- 2. i8087 Coprocessor Detection ---
    MOV SI, str_post_fpu
    CALL print_rom_str

    MOV WORD PTR [FPU_SW], 5A5Ah
    MOV WORD PTR [FPU_CW], 0000h
    FNINIT
    WAIT
    FNSTSW WORD PTR [FPU_SW]
    WAIT
    CMP BYTE PTR [FPU_SW], 00h
    JE .fpu_sw_ok
    JMP .fpu_fail
.fpu_sw_ok:
    FNSTCW WORD PTR [FPU_CW]
    WAIT
    MOV AX, WORD PTR [FPU_CW]
    AND AX, 103Fh
    CMP AX, 003Fh
    JE .fpu_cw_ok
    JMP .fpu_fail
.fpu_cw_ok:

    MOV SI, str_ok
    CALL print_rom_str

    ; --- 3. i8087 Hardware Floating-Point & Transcendental Suite ---
    ; Test 1: FLDPI = 3.14159265358979
    MOV SI, str_t_pi
    CALL print_rom_str
    FINIT
    FLDPI
    CALL print_st0_fp12
    MOV BX, const_pi_lo
    CALL check_range_bx
    CALL print_pass_fail

    ; Test 2: FSQRT(2) = 1.41421356237310
    MOV SI, str_t_sqrt2
    CALL print_rom_str
    FINIT
    MOV WORD PTR [FPU_TMP16], 2
    FILD WORD PTR [FPU_TMP16]
    FSQRT
    CALL print_st0_fp12
    MOV BX, const_s2_lo
    CALL check_range_bx
    CALL print_pass_fail

    ; Test 3: 355 / 113 = 3.14159292035398
    MOV SI, str_t_div
    CALL print_rom_str
    FINIT
    MOV WORD PTR [FPU_TMP16], 355
    FILD WORD PTR [FPU_TMP16]
    MOV WORD PTR [FPU_TMP16], 113
    FIDIV WORD PTR [FPU_TMP16]
    CALL print_st0_fp12
    MOV BX, const_355_lo
    CALL check_range_bx
    CALL print_pass_fail

    ; Test 4: FPTAN(PI/4) -> ST(1)/ST(0) = 1.000000000000
    MOV SI, str_t_tan
    CALL print_rom_str
    FINIT
    FLDPI
    MOV WORD PTR [FPU_TMP16], 4
    FIDIV WORD PTR [FPU_TMP16]
    FPTAN
    FDIVP ST(1), ST(0)
    CALL print_st0_fp12
    MOV BX, const_one_lo
    CALL check_range_bx
    CALL print_pass_fail

    ; Test 5: 4 * FPATAN(1, 1) = PI
    MOV SI, str_t_atan
    CALL print_rom_str
    FINIT
    FLD1
    FLD1
    FPATAN
    MOV WORD PTR [FPU_TMP16], 4
    FIMUL WORD PTR [FPU_TMP16]
    CALL print_st0_fp12
    MOV BX, const_pi_lo
    CALL check_range_bx
    CALL print_pass_fail

    ; Test 6: F2XM1(0.5) + 1 = sqrt(2)
    MOV SI, str_t_2xm1
    CALL print_rom_str
    FINIT
    FLD1
    MOV WORD PTR [FPU_TMP16], 2
    FIDIV WORD PTR [FPU_TMP16]
    F2XM1
    FLD1
    FADDP ST(1), ST(0)
    CALL print_st0_fp12
    MOV BX, const_s2_lo
    CALL check_range_bx
    CALL print_pass_fail

    ; Test 7: FYL2X(1, 10) = log2(10) = 3.321928094887
    MOV SI, str_t_yl2x
    CALL print_rom_str
    FINIT
    FLD1
    MOV WORD PTR [FPU_TMP16], 10
    FILD WORD PTR [FPU_TMP16]
    FYL2X
    CALL print_st0_fp12
    MOV BX, const_l2t_lo
    CALL check_range_bx
    CALL print_pass_fail

    CMP WORD PTR [POST_ERR], 0000h
    JNE post_fail

    MOV AL, 0AAh
    OUT 80h, AL
    MOV SI, str_post_pass
    CALL print_rom_str
    RET

.fpu_fail:
    MOV SI, str_fail
    CALL print_rom_str
post_fail:
    MOV AL, 0EEh
    OUT 80h, AL
    MOV SI, str_post_fail
    CALL print_rom_str
    RET

print_pass_fail:
    JZ .ok
    INC WORD PTR [POST_ERR]
    MOV SI, str_fail
    CALL print_rom_str
    RET
.ok:
    MOV SI, str_ok
    CALL print_rom_str
    RET

; Check lo < ST(0) < hi where CS:BX = lo, CS:BX+8 = hi. Returns ZF=1 on pass.
check_range_bx:
    FLD QWORD PTR [CS:BX]
    FCOMP
    FSTSW WORD PTR [FPU_SW]
    WAIT
    MOV AX, WORD PTR [FPU_SW]
    AND AH, 45h
    CMP AH, 01h             ; lo < ST(0) => C3=0, C2=0, C0=1
    JNE .bad_r
    FLD QWORD PTR [CS:BX + 8]
    FCOMP
    FSTSW WORD PTR [FPU_SW]
    WAIT
    MOV AX, WORD PTR [FPU_SW]
    AND AH, 45h
    CMP AH, 00h             ; hi > ST(0) => C3=0, C2=0, C0=0
    RET
.bad_r:
    OR AL, 01h              ; Ensure ZF=0
    RET

; ----------------------------------------------------------------------------
; Print ST(0) using Hardware 8087 FBSTP (scales by 10^12 -> 12 fractional digits)
; Preserves ST(0) on stack!
; ----------------------------------------------------------------------------
print_st0_fp12:
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI

    FLD ST(0)                   ; Duplicate ST(0)
    FMUL QWORD PTR [CS:const_1e12]
    FBSTP TBYTE PTR [FPU_BCD]
    WAIT

    ; Sign byte is [FPU_BCD+9] bit 7
    TEST BYTE PTR [FPU_BCD+9], 80h
    JZ .pos
    MOV AL, '-'
    CALL uart_putc
.pos:
    ; Print integer part: digits 17..12 (bytes 8..6)
    ; Byte index k holds digits 2k+1 (hi) and 2k (lo)
    ; Start at byte 8 (digits 17,16) down to byte 6 (digits 13,12)
    XOR DX, DX                  ; DL=1 once non-zero printed
    MOV BX, 8
.int_lp:
    MOV AL, BYTE PTR [FPU_BCD + BX]
    MOV AH, AL
    MOV CL, 4
    SHR AL, CL
    CALL .emit_int_dig
    MOV AL, AH
    AND AL, 0Fh
    CMP BX, 6
    JNE .not_last_int
    MOV DL, 1                   ; Always print units digit (digit 12)
.not_last_int:
    CALL .emit_int_dig
    DEC BX
    CMP BX, 5
    JNE .int_lp

    MOV AL, '.'
    CALL uart_putc

    ; Print 12 fractional digits: bytes 5 down to 0
    MOV BX, 5
.frac_lp:
    MOV AL, BYTE PTR [FPU_BCD + BX]
    MOV AH, AL
    MOV CL, 4
    SHR AL, CL
    ADD AL, '0'
    CALL uart_putc
    MOV AL, AH
    AND AL, 0Fh
    ADD AL, '0'
    CALL uart_putc
    DEC BX
    JNS .frac_lp

    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET

.emit_int_dig:
    OR AL, AL
    JNZ .nz_dig
    OR DL, DL
    JZ .skip_dig
.nz_dig:
    MOV DL, 1
    ADD AL, '0'
    CALL uart_putc
.skip_dig:
    RET

; ----------------------------------------------------------------------------
; Interactive Serial Monitor
; ----------------------------------------------------------------------------
monitor_loop:
    MOV SI, str_prompt
    CALL print_rom_str
    CALL read_line
    MOV SI, LINE_BUF
    CALL skip_spaces
    LODSB
    OR AL, AL
    JZ monitor_loop
    AND AL, 0DFh                ; Uppercase

    CMP AL, 'H'
    JNE .chk_r
    MOV SI, str_help
    CALL print_rom_str
    JMP monitor_loop
.chk_r:
    CMP AL, 'R'
    JNE .chk_d
    CALL dump_regs
    JMP monitor_loop
.chk_d:
    CMP AL, 'D'
    JNE .chk_e
    JMP .cmd_dump
.chk_e:
    CMP AL, 'E'
    JNE .chk_g
    JMP .cmd_edit
.chk_g:
    CMP AL, 'G'
    JNE .chk_l
    JMP .cmd_go
.chk_l:
    CMP AL, 'L'
    JNE .chk_t
    CALL intel_hex_load
    JMP monitor_loop
.chk_t:
    CMP AL, 'T'
    JNE .chk_m
    CALL run_post
    JMP monitor_loop
.chk_m:
    CMP AL, 'M'
    JNE .chk_unk
    CALL run_mandelbrot
    JMP monitor_loop
.chk_unk:
    MOV SI, str_unk
    CALL print_rom_str
    JMP monitor_loop

.cmd_dump:
    CALL skip_spaces
    CMP BYTE PTR [SI], 0
    JE .do_dump
    CALL parse_seg_off
    JC .bad_arg
    MOV WORD PTR [DUMP_SEG], BX
    MOV WORD PTR [DUMP_OFF], DX
.do_dump:
    CALL mem_dump
    JMP monitor_loop

.cmd_edit:
    CALL skip_spaces
    CALL parse_seg_off
    JC .bad_arg
    PUSH BX
    PUSH DX
    CALL skip_spaces
    CALL parse_hex
    JC .bad_arg2
    MOV AL, DL
    POP DI
    POP ES
    MOV BYTE PTR [ES:DI], AL
    XOR AX, AX
    MOV ES, AX
    JMP monitor_loop
.bad_arg2:
    POP DX
    POP BX
.bad_arg:
    MOV SI, str_bad_arg
    CALL print_rom_str
    JMP monitor_loop

.cmd_go:
    CALL skip_spaces
    CALL parse_seg_off
    JC .bad_arg
    PUSH BX
    PUSH DX
    MOV BP, SP
    CALL DWORD PTR [SS:BP]
    ADD SP, 4
    XOR AX, AX
    MOV DS, AX
    MOV ES, AX
    JMP monitor_loop

; ----------------------------------------------------------------------------
; Monitor Helpers
; ----------------------------------------------------------------------------
read_line:
    MOV DI, LINE_BUF
    XOR CX, CX
.rl_lp:
    CALL uart_getc
    CMP AL, 13
    JE .rl_done
    CMP AL, 10
    JE .rl_done
    CMP AL, 8
    JE .rl_bs
    CMP AL, 127
    JE .rl_bs
    CMP CX, 78
    JAE .rl_lp
    CMP AL, ' '
    JB .rl_lp
    STOSB
    INC CX
    CALL uart_putc
    JMP .rl_lp
.rl_bs:
    OR CX, CX
    JZ .rl_lp
    DEC DI
    DEC CX
    MOV AL, 8
    CALL uart_putc
    MOV AL, ' '
    CALL uart_putc
    MOV AL, 8
    CALL uart_putc
    JMP .rl_lp
.rl_done:
    XOR AL, AL
    STOSB
    CALL print_crlf
    RET

skip_spaces:
.ss_lp:
    CMP BYTE PTR [SI], ' '
    JNE .ss_dn
    INC SI
    JMP .ss_lp
.ss_dn:
    RET

; Parse hex number at DS:SI -> DX, CF=1 if no digits
parse_hex:
    XOR DX, DX
    XOR CX, CX
.ph_lp:
    MOV AL, BYTE PTR [SI]
    CMP AL, '0'
    JB .ph_end
    CMP AL, '9'
    JBE .ph_dig
    AND AL, 0DFh
    CMP AL, 'A'
    JB .ph_end
    CMP AL, 'F'
    JA .ph_end
    SUB AL, 'A' - 10
    JMP .ph_acc
.ph_dig:
    SUB AL, '0'
.ph_acc:
    PUSH CX
    MOV CL, 4
    SHL DX, CL
    POP CX
    OR DL, AL
    INC SI
    INC CX
    JMP .ph_lp
.ph_end:
    OR CX, CX
    JZ .ph_err
    CLC
    RET
.ph_err:
    STC
    RET

; Parse seg:off -> BX=seg, DX=off (default seg=[DUMP_SEG])
parse_seg_off:
    CALL parse_hex
    JC .pso_err
    CMP BYTE PTR [SI], ':'
    JE .pso_has_seg
    MOV BX, WORD PTR [DUMP_SEG]
    CLC
    RET
.pso_has_seg:
    INC SI
    MOV BX, DX
    CALL parse_hex
    RET
.pso_err:
    STC
    RET

dump_regs:
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSHF
    MOV SI, str_reg_ax
    CALL print_rom_str
    CALL print_hex16
    MOV SI, str_reg_bx
    CALL print_rom_str
    MOV AX, BX
    CALL print_hex16
    MOV SI, str_reg_cx
    CALL print_rom_str
    MOV AX, CX
    CALL print_hex16
    MOV SI, str_reg_dx
    CALL print_rom_str
    MOV AX, DX
    CALL print_hex16
    CALL print_crlf

    MOV SI, str_reg_cs
    CALL print_rom_str
    MOV AX, CS
    CALL print_hex16
    MOV SI, str_reg_ds
    CALL print_rom_str
    MOV AX, DS
    CALL print_hex16
    MOV SI, str_reg_ss
    CALL print_rom_str
    MOV AX, SS
    CALL print_hex16
    MOV SI, str_reg_fl
    CALL print_rom_str
    POP AX              ; FLAGS
    CALL print_hex16
    CALL print_crlf

    FNSTENV [FPU_ENV]
    WAIT
    MOV SI, str_fpu_cw
    CALL print_rom_str
    MOV AX, WORD PTR [FPU_ENV]
    CALL print_hex16
    MOV SI, str_fpu_sw
    CALL print_rom_str
    MOV AX, WORD PTR [FPU_ENV + 2]
    CALL print_hex16
    MOV SI, str_fpu_tw
    CALL print_rom_str
    MOV AX, WORD PTR [FPU_ENV + 4]
    CALL print_hex16
    MOV SI, str_fpu_st0
    CALL print_rom_str
    CALL print_st0_fp12
    CALL print_crlf

    POP DX
    POP CX
    POP BX
    POP AX
    RET

mem_dump:
    MOV ES, WORD PTR [DUMP_SEG]
    MOV DI, WORD PTR [DUMP_OFF]
    MOV CX, 8               ; 8 lines x 16 bytes = 128 bytes
.md_line:
    PUSH CX
    MOV AX, ES
    CALL print_hex16
    MOV AL, ':'
    CALL uart_putc
    MOV AX, DI
    CALL print_hex16
    CALL print_space
    CALL print_space

    PUSH DI
    MOV CX, 16
.md_hex:
    MOV AL, BYTE PTR [ES:DI]
    CALL print_hex8
    CALL print_space
    INC DI
    LOOP .md_hex
    POP DI

    CALL print_space
    MOV CX, 16
.md_asc:
    MOV AL, BYTE PTR [ES:DI]
    CMP AL, ' '
    JB .dot
    CMP AL, 7Eh
    JA .dot
    JMP .pasc
.dot:
    MOV AL, '.'
.pasc:
    CALL uart_putc
    INC DI
    LOOP .md_asc
    CALL print_crlf
    POP CX
    LOOP .md_line

    MOV WORD PTR [DUMP_OFF], DI
    XOR AX, AX
    MOV ES, AX
    RET

; Intel HEX Loader (writes to segment 0000h or extended addr)
intel_hex_load:
    MOV SI, str_ihex
    CALL print_rom_str
    XOR AX, AX
    MOV ES, AX
.ih_next:
    CALL uart_getc
    CMP AL, ':'
    JNE .ih_next
    CALL uart_putc
    CALL read_hex_byte
    MOV CL, AL              ; byte count
    CALL read_hex_byte
    MOV DH, AL              ; addr hi
    CALL read_hex_byte
    MOV DL, AL              ; addr lo
    MOV DI, DX
    CALL read_hex_byte      ; record type
    MOV BL, AL
    CMP BL, 01h
    JE .ih_eof
    CMP BL, 02h
    JE .ih_seg
    OR CL, CL
    JZ .ih_csum
.ih_data:
    CALL read_hex_byte
    STOSB
    DEC CL
    JNZ .ih_data
.ih_csum:
    CALL read_hex_byte      ; checksum
    JMP .ih_next
.ih_seg:
    CALL read_hex_byte
    MOV AH, AL
    CALL read_hex_byte
    MOV ES, AX
    JMP .ih_csum
.ih_eof:
    CALL read_hex_byte
    XOR AX, AX
    MOV ES, AX
    MOV SI, str_ihex_done
    CALL print_rom_str
    RET

read_hex_byte:
    CALL .rh_nib
    MOV AH, AL
    PUSH CX
    MOV CL, 4
    SHL AH, CL
    POP CX
    CALL .rh_nib
    OR AL, AH
    RET
.rh_nib:
    CALL uart_getc
    CALL uart_putc
    CMP AL, '9'
    JBE .rn_d
    AND AL, 0DFh
    SUB AL, 'A' - 10
    RET
.rn_d:
    SUB AL, '0'
    RET

; ----------------------------------------------------------------------------
; Hardware i8087-Accelerated ASCII Mandelbrot (64 x 24)
; Uses FPU stack for zr, zi, zr^2, zi^2!
; ----------------------------------------------------------------------------
run_mandelbrot:
    MOV SI, str_mandel_hdr
    CALL print_rom_str
    FINIT

    MOV WORD PTR [FPU_TMP16], -12
.row_lp:
    MOV WORD PTR [FPU_TMP16 + 2], -38
    ; cy = row * 0.1
    FILD WORD PTR [FPU_TMP16]
    FMUL DWORD PTR [CS:man_dy]
    FSTP DWORD PTR [MAN_CY]

.col_lp:
    ; cx = col * 0.045
    FILD WORD PTR [FPU_TMP16 + 2]
    FMUL DWORD PTR [CS:man_dx]
    FSTP DWORD PTR [MAN_CX]

    FLDZ                    ; zi = 0
    FLDZ                    ; zr = 0
    MOV CX, 16
.iter_lp:
    ; Stack: ST(0)=zr, ST(1)=zi
    FLD ST(0)               ; zr, zr, zi
    FMUL ST(0), ST(0)       ; zr^2, zr, zi
    FLD ST(2)               ; zi, zr^2, zr, zi
    FMUL ST(0), ST(0)       ; zi^2, zr^2, zr, zi
    FLD ST(1)               ; zr^2, zi^2, zr^2, zr, zi
    FADD ST(0), ST(1)       ; zr^2+zi^2, zi^2, zr^2, zr, zi
    FCOMP DWORD PTR [CS:man_four]
    FNSTSW WORD PTR [FPU_SW]
    WAIT
    MOV AX, WORD PTR [FPU_SW]
    TEST AH, 01h            ; C0=1 => mag2 < 4.0
    JZ .escaped

    ; new_zr = zr^2 - zi^2 + cx (keep zr^2, zi^2)
    FSUBP ST(1), ST(0)      ; ST(0) = zi^2 - zr^2? Wait: FSUBP ST(1),ST(0) -> ST(1)=ST(1)-ST(0) = zr^2 - zi^2!
    FADD DWORD PTR [MAN_CX] ; new_zr, zr, zi
    ; new_zi = 2 * zr * zi + cy
    FXCH ST(1)              ; zr, new_zr, zi
    FMUL ST(0), ST(2)       ; zr*zi, new_zr, zi
    FADD ST(0), ST(0)       ; 2*zr*zi, new_zr, zi
    FADD DWORD PTR [MAN_CY] ; new_zi, new_zr, old_zi
    FSTP ST(2)              ; new_zr, new_zi (old_zi overwritten)
    LOOP .iter_lp

    FSTP ST(0)
    FSTP ST(0)
    MOV AL, '#'
    JMP .plot_ch

.escaped:
    FSTP ST(0)              ; pop zi^2
    FSTP ST(0)              ; pop zr^2
    FSTP ST(0)              ; pop zr
    FSTP ST(0)              ; pop zi
    MOV BX, 16
    SUB BX, CX
    MOV AL, BYTE PTR [CS:man_chars + BX]

.plot_ch:
    CALL uart_putc
    INC WORD PTR [FPU_TMP16 + 2]
    CMP WORD PTR [FPU_TMP16 + 2], 26
    JGE .col_dn
    JMP .col_lp
.col_dn:
    CALL print_crlf
    INC WORD PTR [FPU_TMP16]
    CMP WORD PTR [FPU_TMP16], 13
    JGE .man_dn
    JMP .row_lp
.man_dn:
    RET

; ----------------------------------------------------------------------------
; Constants & Strings
; ----------------------------------------------------------------------------
const_1e12:   DQ 1000000000000.0
const_pi_lo:  DQ 3.141592653579
const_pi_hi:  DQ 3.141592653599
const_s2_lo:  DQ 1.414213562363
const_s2_hi:  DQ 1.414213562383
const_355_lo: DQ 3.141592920344
const_355_hi: DQ 3.141592920364
const_one_lo: DQ 0.999999999990
const_one_hi: DQ 1.000000000010
const_l2t_lo: DQ 3.321928094877
const_l2t_hi: DQ 3.321928094897

man_dx:       DD 0.045
man_dy:       DD 0.1
man_four:     DD 4.0
man_chars:    DB " .:-=+*#%@&$MW8B#"

str_banner:
    DB 13, 10
    DB "============================================================", 13, 10
    DB "  Mizar Z7 (XC7Z020) v2.0 : 80486 + 80-bit FPU + 128MB RAM", 13, 10
    DB "  Console: CP2102 UART (115200) + HDMI 640x480p60 + SD0", 13, 10
    DB "============================================================", 13, 10, 0

str_post_cpu: DB "[POST] i8086 CPU (ALU/MUL/DIV/STR/INT) : ", 0
str_post_fpu: DB "[POST] i8087 FPU Probe (FNINIT/CW/SW)    : ", 0
str_t_pi:     DB "[8087] FLDPI           = ", 0
str_t_sqrt2:  DB "[8087] FSQRT(2)        = ", 0
str_t_div:    DB "[8087] 355 / 113       = ", 0
str_t_tan:    DB "[8087] FPTAN(PI/4)     = ", 0
str_t_atan:   DB "[8087] 4*FPATAN(1,1)   = ", 0
str_t_2xm1:   DB "[8087] F2XM1(0.5)+1    = ", 0
str_t_yl2x:   DB "[8087] FYL2X(1,10)     = ", 0
str_ok:       DB " [PASS]", 13, 10, 0
str_fail:     DB " [FAIL]", 13, 10, 0
str_post_pass:DB "[POST] ALL CHECKS PASSED (PORT 80h = AAh). Type 'h' for help.", 13, 10, 0
str_post_fail:DB "[POST] SELF-TEST FAILED (PORT 80h = EEh).", 13, 10, 0
str_div0:     DB 13, 10, "!INT0 Divide Error", 13, 10, 0
str_ret_mon:  DB 13, 10, "[EXIT -> Monitor]", 13, 10, 0
str_prompt:   DB "8086> ", 0
str_unk:      DB "? Unknown command (try 'h')", 13, 10, 0
str_bad_arg:  DB "? Bad hex argument", 13, 10, 0
str_help:
    DB "Commands:", 13, 10
    DB "  h               Help", 13, 10
    DB "  r               Dump 8086 + 8087 registers", 13, 10
    DB "  d [seg:off]     Hex dump 128 bytes", 13, 10
    DB "  e seg:off val   Edit byte in RAM", 13, 10
    DB "  g seg:off       Call code at seg:off", 13, 10
    DB "  l               Load Intel HEX to RAM", 13, 10
    DB "  t               Re-run i8086+i8087 POST", 13, 10
    DB "  m               Run 8087 ASCII Mandelbrot", 13, 10, 0

str_reg_ax:   DB "AX=", 0
str_reg_bx:   DB " BX=", 0
str_reg_cx:   DB " CX=", 0
str_reg_dx:   DB " DX=", 0
str_reg_cs:   DB "CS=", 0
str_reg_ds:   DB " DS=", 0
str_reg_ss:   DB " SS=", 0
str_reg_fl:   DB " FLAGS=", 0
str_fpu_cw:   DB "8087 CW=", 0
str_fpu_sw:   DB " SW=", 0
str_fpu_tw:   DB " TW=", 0
str_fpu_st0:  DB " ST(0)=", 0
str_ihex:     DB "Send Intel HEX (:00000001FF to end)...", 13, 10, 0
str_ihex_done:DB 13, 10, "HEX load complete.", 13, 10, 0
str_mandel_hdr:DB "Running 64x24 Mandelbrot on hardware i8087...", 13, 10, 0

; ----------------------------------------------------------------------------
; Reset Vector at F000:FFF0 (Physical 0xFFFF0)
; ----------------------------------------------------------------------------
ORG 0FFF0h
    JMP 0F000h:start
    DB 00h, 00h, 00h, 00h, 00h, 00h, 00h, 00h, 00h, 00h, 00h
