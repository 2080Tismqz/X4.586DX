#include <stdint.h>

static inline void outb(uint16_t port, uint8_t val) {
    __asm__ volatile ("outb %0, %1" : : "a"(val), "Nd"(port));
}
static inline uint64_t rdtsc(void) {
    uint32_t lo, hi;
    __asm__ volatile ("rdtsc" : "=a"(lo), "=d"(hi));
    return ((uint64_t)hi << 32) | lo;
}
static void putc_u(char c) { outb(0x3F8, (uint8_t)c); }
static void puts_u(const char *s) { while (*s) putc_u(*s++); }
static void put_u32(uint32_t v) {
    char b[12]; int n = 0;
    if (!v) { putc_u('0'); return; }
    while (v) { b[n++] = (char)('0' + (v % 10)); v /= 10; }
    while (n) putc_u(b[--n]);
}

static uint8_t src_buf[2048 + 32] __attribute__((aligned(16)));
static uint8_t dst_buf[2048 + 32] __attribute__((aligned(16)));

extern uint8_t _sbss[], _ebss[];

__attribute__((section(".text.entry")))
void dhry_entry(void) {
    for (uint8_t *b = _sbss; b < _ebss; ) *b++ = 0;
    int ok = 1;

    /* 1. Benchmark REP STOSW (1024 words = 2048 bytes) */
    uint32_t edi_out = (uint32_t)dst_buf, ecx_out = 1024;
    uint64_t t0 = rdtsc();
    __asm__ volatile ("cld; rep stosw"
        : "+D"(edi_out), "+c"(ecx_out)
        : "a"(0x5A3CU)
        : "memory");
    uint64_t t_stosw = rdtsc() - t0;
    if (ecx_out != 0 || edi_out != (uint32_t)(dst_buf + 2048)) ok = 0;
    for (int i = 0; i < 1024; i++)
        if (((uint16_t *)dst_buf)[i] != 0x5A3CU) { ok = 0; break; }

    /* Fill src_buf with unique pattern */
    for (int i = 0; i < 2048; i++) src_buf[i] = (uint8_t)((i * 37 + 13) & 0xFF);

    /* 2. Benchmark REP MOVSW (1024 words = 2048 bytes) */
    uint32_t esi_out = (uint32_t)src_buf;
    edi_out = (uint32_t)dst_buf;
    ecx_out = 1024;
    t0 = rdtsc();
    __asm__ volatile ("cld; rep movsw"
        : "+S"(esi_out), "+D"(edi_out), "+c"(ecx_out)
        :
        : "memory");
    uint64_t t_movsw = rdtsc() - t0;
    if (ecx_out != 0 || esi_out != (uint32_t)(src_buf + 2048) || edi_out != (uint32_t)(dst_buf + 2048)) ok = 0;
    for (int i = 0; i < 2048; i++)
        if (dst_buf[i] != src_buf[i]) { ok = 0; break; }

    /* 3. Benchmark REP STOSD (512 dwords = 2048 bytes) */
    edi_out = (uint32_t)dst_buf;
    ecx_out = 512;
    t0 = rdtsc();
    __asm__ volatile ("cld; rep stosl"
        : "+D"(edi_out), "+c"(ecx_out)
        : "a"(0xDEADBEEFU)
        : "memory");
    uint64_t t_stosd = rdtsc() - t0;
    if (ecx_out != 0 || edi_out != (uint32_t)(dst_buf + 2048)) ok = 0;
    for (int i = 0; i < 512; i++)
        if (((uint32_t *)dst_buf)[i] != 0xDEADBEEFU) { ok = 0; break; }

    /* 4. Benchmark REP MOVSD (512 dwords = 2048 bytes) */
    esi_out = (uint32_t)src_buf;
    edi_out = (uint32_t)dst_buf;
    ecx_out = 512;
    t0 = rdtsc();
    __asm__ volatile ("cld; rep movsl"
        : "+S"(esi_out), "+D"(edi_out), "+c"(ecx_out)
        :
        : "memory");
    uint64_t t_movsd = rdtsc() - t0;
    if (ecx_out != 0 || esi_out != (uint32_t)(src_buf + 2048) || edi_out != (uint32_t)(dst_buf + 2048)) ok = 0;
    for (int i = 0; i < 2048; i++)
        if (dst_buf[i] != src_buf[i]) { ok = 0; break; }

    /* 5. Edge cases: odd counts (1,2,3,5,7,13), unaligned (+2,+4), overlap, DF=1 */
    static const int counts[] = {1, 2, 3, 5, 7, 13};
    for (int ci = 0; ci < 6; ci++) {
        int c = counts[ci];
        for (int off = 0; off <= 6; off += 2) {
            for (int i = 0; i < 64; i++) dst_buf[i] = 0xAA;
            esi_out = (uint32_t)(src_buf + off);
            edi_out = (uint32_t)(dst_buf + off);
            ecx_out = (uint32_t)c;
            __asm__ volatile ("cld; rep movsw" : "+S"(esi_out), "+D"(edi_out), "+c"(ecx_out) : : "memory");
            if (ecx_out != 0 || esi_out != (uint32_t)(src_buf + off + 2*c) || edi_out != (uint32_t)(dst_buf + off + 2*c)) ok = 0;
            for (int i = 0; i < 2*c; i++)
                if (dst_buf[off + i] != src_buf[off + i]) ok = 0;
            if (dst_buf[off + 2*c] != 0xAA) ok = 0;
        }
    }

    /* Backward (STD, DF=1) REP MOVSD */
    for (int i = 0; i < 64; i++) dst_buf[i] = 0x55;
    esi_out = (uint32_t)(src_buf + 32);
    edi_out = (uint32_t)(dst_buf + 32);
    ecx_out = 5;
    __asm__ volatile ("std; rep movsl; cld" : "+S"(esi_out), "+D"(edi_out), "+c"(ecx_out) : : "memory");
    if (ecx_out != 0) ok = 0;
    for (int i = 16; i < 36; i++)
        if (dst_buf[i] != src_buf[i]) ok = 0;

    puts_u(ok ? "STR8_PASS" : "STR8_FAIL");
    puts_u(" STOSW="); put_u32((uint32_t)t_stosw);
    puts_u(" MOVSW="); put_u32((uint32_t)t_movsw);
    puts_u(" STOSD="); put_u32((uint32_t)t_stosd);
    puts_u(" MOVSD="); put_u32((uint32_t)t_movsd);
    puts_u("\r\n");
    putc_u('\0');
}
