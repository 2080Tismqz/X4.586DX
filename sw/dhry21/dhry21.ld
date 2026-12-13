ENTRY(dhry_entry)
SECTIONS
{
    . = 0x000F0100;
    .text : {
        *(.text.entry)
        *(.text*)
        *(.rodata*)
    }
    _etext = .;

    .data 0x00010000 : AT(_etext) {
        _sdata = .;
        *(.data*)
        _edata = .;
    }
    _sidata = LOADADDR(.data);

    .bss : {
        _sbss = .;
        *(.bss*)
        *(COMMON)
        _ebss = .;
    }
}
