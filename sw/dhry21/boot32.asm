; boot32.asm - Minimal 16-bit real mode to 32-bit flat protected mode stub
; Placed at physical 0xF0000 (ROM offset 0x0000), reset vector at 0xFFF0 jumps here.
[BITS 16]
[ORG 0x0000]

start16:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00

    ; Load GDT from CS (0xF000:gdt_desc)
    o32 lgdt [cs:gdt_desc]

    ; Enable PE in CR0
    mov eax, cr0
    or eax, 1
    mov cr0, eax

    ; Far jump to 32-bit flat code segment 0x08 at linear 0x000F0060
    db 0x66, 0xEA
    dd 0x000F0060
    dw 0x0008

align 8
gdt_start:
    dq 0x0000000000000000       ; 0x00: null
    dq 0x00CF9B000000FFFF       ; 0x08: 32-bit flat code (base 0, limit 4GB, Accessed)
    dq 0x00CF93000000FFFF       ; 0x10: 32-bit flat data (base 0, limit 4GB, Accessed)
gdt_end:

gdt_desc:
    dw gdt_end - gdt_start - 1
    dd 0x000F0000 + gdt_start

times (0x60 - ($ - $$)) db 0x90

[BITS 32]
start32:
    mov eax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov esp, 0x00080000
    ; Jump to C entry point at 0x000F0100
    mov eax, 0x000F0100
    call eax
.halt:
    hlt
    jmp .halt

times (0x100 - ($ - $$)) db 0x90
