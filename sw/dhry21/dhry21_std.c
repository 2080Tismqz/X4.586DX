/*
 * Standard Dhrystone 2.1 (Reinhold P. Weicker) with standard-libc-equivalent
 * 32-bit REP MOVSD memcpy and dword-unrolled strcpy/strcmp.
 * All Dhrystone benchmark procedures (Proc_1..8, Func_1..3) remain strictly noinline.
 */
#include <stdint.h>

#ifndef DHRY_RUNS
#define DHRY_RUNS 200000
#endif

#define Null 0
#define true  1
#define false 0

typedef enum { Ident_1, Ident_2, Ident_3, Ident_4, Ident_5 } Enumeration;
typedef int          One_Thirty;
typedef int          One_Fifty;
typedef char         Capital_Letter;
typedef int          Boolean;
typedef char         Str_30[31];
typedef int          Arr_1_Dim[50];
typedef int          Arr_2_Dim[50][50];

typedef struct record {
    struct record *Ptr_Comp;
    Enumeration    Discr;
    union {
        struct {
            Enumeration Enum_Comp;
            int         Int_Comp;
            char        Str_Comp[31];
        } var_1;
        struct {
            Enumeration E_Comp_2;
            char        Str_2_Comp[31];
        } var_2;
        struct {
            char        Ch_1_Comp;
            char        Ch_2_Comp;
        } var_3;
    } variant;
} Rec_Type, *Rec_Pointer;

static inline void outb(uint16_t port, uint8_t val) {
    __asm__ volatile ("outb %0, %1" : : "a"(val), "Nd"(port));
}
static inline uint64_t rdtsc(void) {
    uint32_t lo, hi;
    __asm__ volatile ("rdtsc" : "=a"(lo), "=d"(hi));
    return ((uint64_t)hi << 32) | lo;
}
static void putc_uart(char c) { outb(0x3F8, (uint8_t)c); }
static void puts_uart(const char *s) { while (*s) putc_uart(*s++); }
static void put_u32_hex(uint32_t v) {
    static const char hex[] = "0123456789ABCDEF";
    for (int i = 28; i >= 0; i -= 4) putc_uart(hex[(v >> i) & 0xF]);
}
static void put_u32_dec(uint32_t v) {
    char buf[12]; int n = 0;
    if (v == 0) { putc_uart('0'); return; }
    while (v > 0) { buf[n++] = (char)('0' + (v % 10)); v /= 10; }
    while (n > 0) putc_uart(buf[--n]);
}

/* Standard-libc-equivalent x86 string/memory routines (strictly noinline) */
__attribute__((noinline))
void *memcpy(void *dst, const void *src, unsigned int n) {
    void *ret = dst;
    unsigned int dwords = n >> 2;
    unsigned int rem = n & 3;
    __asm__ volatile ("cld; rep movsl"
        : "+D"(dst), "+S"(src), "+c"(dwords) : : "memory");
    if (rem) {
        __asm__ volatile ("rep movsb"
            : "+D"(dst), "+S"(src), "+c"(rem) : : "memory");
    }
    return ret;
}

__attribute__((noinline))
char *my_strcpy(char *dst, const char *src) {
    char *ret = dst;
    /* Copy 4 bytes at a time while no NUL byte is present (standard glibc/newlib SWAR) */
    const uint32_t *s4 = (const uint32_t *)src;
    uint32_t *d4 = (uint32_t *)dst;
    for (;;) {
        uint32_t w = *s4;
        if (((w - 0x01010101U) & ~w & 0x80808080U) != 0) break;
        *d4++ = w;
        s4++;
    }
    const char *s = (const char *)s4;
    char *d = (char *)d4;
    while ((*d++ = *s++) != '\0') {}
    return ret;
}

__attribute__((noinline))
int my_strcmp(const char *s1, const char *s2) {
    const uint32_t *a4 = (const uint32_t *)s1;
    const uint32_t *b4 = (const uint32_t *)s2;
    for (;;) {
        uint32_t a = *a4, b = *b4;
        if (a != b || (((a - 0x01010101U) & ~a & 0x80808080U) != 0)) break;
        a4++; b4++;
    }
    const unsigned char *a = (const unsigned char *)a4;
    const unsigned char *b = (const unsigned char *)b4;
    while (*a && (*a == *b)) { a++; b++; }
    return (int)(*a) - (int)(*b);
}

/* Dhrystone 2.1 Globals (8-byte aligned structs) */
Rec_Pointer Ptr_Glob, Next_Ptr_Glob;
int         Int_Glob;
Boolean     Bool_Glob;
char        Ch_1_Glob, Ch_2_Glob;
int         Arr_1_Glob[50];
int         Arr_2_Glob[50][50];

static Rec_Type Rec_Glob_Storage __attribute__((aligned(8)));
static Rec_Type Next_Rec_Glob_Storage __attribute__((aligned(8)));

__attribute__((noinline)) void Proc_1(Rec_Pointer Ptr_Val_Par);
__attribute__((noinline)) void Proc_2(One_Fifty *Int_Par_Ref);
__attribute__((noinline)) void Proc_3(Rec_Pointer *Ptr_Ref_Par);
__attribute__((noinline)) void Proc_4(void);
__attribute__((noinline)) void Proc_5(void);
__attribute__((noinline)) void Proc_6(Enumeration Enum_Val_Par, Enumeration *Enum_Ref_Par);
__attribute__((noinline)) void Proc_7(One_Fifty Int_1_Par_Val, One_Fifty Int_2_Par_Val, One_Fifty *Int_Par_Ref);
__attribute__((noinline)) void Proc_8(Arr_1_Dim Arr_1_Par_Ref, Arr_2_Dim Arr_2_Par_Ref, int Int_1_Par_Val, int Int_2_Par_Val);
__attribute__((noinline)) Enumeration Func_1(Capital_Letter Ch_1_Par_Val, Capital_Letter Ch_2_Par_Val);
__attribute__((noinline)) Boolean Func_2(Str_30 Str_1_Par_Ref, Str_30 Str_2_Par_Ref);
__attribute__((noinline)) Boolean Func_3(Enumeration Enum_Par_Val);

void Proc_1(Rec_Pointer Ptr_Val_Par) {
    Rec_Pointer Next_Record = Ptr_Val_Par->Ptr_Comp;
    *Ptr_Val_Par->Ptr_Comp = *Ptr_Glob;
    Ptr_Val_Par->variant.var_1.Int_Comp = 5;
    Next_Record->variant.var_1.Int_Comp = Ptr_Val_Par->variant.var_1.Int_Comp;
    Next_Record->Ptr_Comp = Ptr_Val_Par->Ptr_Comp;
    Proc_3(&Next_Record->Ptr_Comp);
    if (Next_Record->Discr == Ident_1) {
        Next_Record->variant.var_1.Int_Comp = 6;
        Proc_6(Ptr_Val_Par->variant.var_1.Enum_Comp, &Next_Record->variant.var_1.Enum_Comp);
        Next_Record->Ptr_Comp = Ptr_Glob->Ptr_Comp;
        Proc_7(Next_Record->variant.var_1.Int_Comp, 10, &Next_Record->variant.var_1.Int_Comp);
    } else {
        *Ptr_Val_Par = *Ptr_Val_Par->Ptr_Comp;
    }
}

void Proc_2(One_Fifty *Int_Par_Ref) {
    One_Fifty Int_Loc;
    Enumeration Enum_Loc = Ident_1;
    Int_Loc = *Int_Par_Ref + 10;
    do {
        if (Ch_1_Glob == 'A') {
            Int_Loc -= 1;
            *Int_Par_Ref = Int_Loc - Int_Glob;
            Enum_Loc = Ident_1;
        }
    } while (Enum_Loc != Ident_1);
}

void Proc_3(Rec_Pointer *Ptr_Ref_Par) {
    if (Ptr_Glob != Null) *Ptr_Ref_Par = Ptr_Glob->Ptr_Comp;
    Proc_7(10, Int_Glob, &Ptr_Glob->variant.var_1.Int_Comp);
}

void Proc_4(void) {
    Boolean Bool_Loc = Ch_1_Glob == 'A';
    Bool_Glob = Bool_Loc | Bool_Glob;
    Ch_2_Glob = 'B';
}

void Proc_5(void) {
    Ch_1_Glob = 'A';
    Bool_Glob = false;
}

void Proc_6(Enumeration Enum_Val_Par, Enumeration *Enum_Ref_Par) {
    *Enum_Ref_Par = Enum_Val_Par;
    if (!Func_3(Enum_Val_Par)) *Enum_Ref_Par = Ident_4;
    switch (Enum_Val_Par) {
        case Ident_1: *Enum_Ref_Par = Ident_1; break;
        case Ident_2:
            if (Int_Glob > 100) *Enum_Ref_Par = Ident_1;
            else                *Enum_Ref_Par = Ident_4;
            break;
        case Ident_3: *Enum_Ref_Par = Ident_2; break;
        case Ident_4: break;
        case Ident_5: *Enum_Ref_Par = Ident_3; break;
    }
}

void Proc_7(One_Fifty Int_1_Par_Val, One_Fifty Int_2_Par_Val, One_Fifty *Int_Par_Ref) {
    One_Fifty Int_Loc = Int_1_Par_Val + 2;
    *Int_Par_Ref = Int_2_Par_Val + Int_Loc;
}

void Proc_8(Arr_1_Dim Arr_1_Par_Ref, Arr_2_Dim Arr_2_Par_Ref, int Int_1_Par_Val, int Int_2_Par_Val) {
    One_Fifty Int_Index;
    One_Fifty Int_Loc = Int_1_Par_Val + 5;
    Arr_1_Par_Ref[Int_Loc] = Int_2_Par_Val;
    Arr_1_Par_Ref[Int_Loc + 1] = Arr_1_Par_Ref[Int_Loc];
    Arr_1_Par_Ref[Int_Loc + 30] = Int_Loc;
    for (Int_Index = Int_Loc; Int_Index <= Int_Loc + 1; ++Int_Index)
        Arr_2_Par_Ref[Int_Loc][Int_Index] = Int_Loc;
    Arr_2_Par_Ref[Int_Loc][Int_Loc - 1] += 1;
    Arr_2_Par_Ref[Int_Loc + 20][Int_Loc] = Arr_1_Par_Ref[Int_Loc];
    Int_Glob = 5;
}

Enumeration Func_1(Capital_Letter Ch_1_Par_Val, Capital_Letter Ch_2_Par_Val) {
    Capital_Letter Ch_1_Loc = Ch_1_Par_Val;
    Capital_Letter Ch_2_Loc = Ch_1_Loc;
    if (Ch_2_Loc != Ch_2_Par_Val) return Ident_1;
    else { Ch_1_Glob = Ch_1_Loc; return Ident_2; }
}

Boolean Func_2(Str_30 Str_1_Par_Ref, Str_30 Str_2_Par_Ref) {
    One_Thirty Int_Loc = 2;
    Capital_Letter Ch_Loc = 'A';
    while (Int_Loc <= 2) {
        if (Func_1(Str_1_Par_Ref[Int_Loc], Str_2_Par_Ref[Int_Loc + 1]) == Ident_1) {
            Ch_Loc = 'A';
            Int_Loc += 1;
        }
    }
    if (Ch_Loc >= 'W' && Ch_Loc < 'Z') Int_Loc = 7;
    if (Ch_Loc == 'R') return true;
    else {
        if (my_strcmp(Str_1_Par_Ref, Str_2_Par_Ref) > 0) {
            Int_Loc += 7;
            Int_Glob = Int_Loc;
            return true;
        } else return false;
    }
}

Boolean Func_3(Enumeration Enum_Par_Val) {
    return (Enum_Par_Val == Ident_3) ? true : false;
}

extern uint8_t _sidata[], _sdata[], _edata[], _sbss[], _ebss[];

__attribute__((section(".text.entry")))
void dhry_entry(void) {
    for (uint8_t *d = _sdata, *s = _sidata; d < _edata; ) *d++ = *s++;
    for (uint8_t *b = _sbss; b < _ebss; ) *b++ = 0;

    One_Fifty   Int_1_Loc, Int_2_Loc = 0, Int_3_Loc;
    char        Ch_Index;
    Enumeration Enum_Loc;
    Str_30      Str_1_Loc __attribute__((aligned(4)));
    Str_30      Str_2_Loc __attribute__((aligned(4)));
    int         Run_Index;
    int         Number_Of_Runs = DHRY_RUNS;

    Next_Ptr_Glob = &Next_Rec_Glob_Storage;
    Ptr_Glob      = &Rec_Glob_Storage;

    Ptr_Glob->Ptr_Comp                    = Next_Ptr_Glob;
    Ptr_Glob->Discr                       = Ident_1;
    Ptr_Glob->variant.var_1.Enum_Comp     = Ident_3;
    Ptr_Glob->variant.var_1.Int_Comp      = 40;
    my_strcpy(Ptr_Glob->variant.var_1.Str_Comp, "DHRYSTONE PROGRAM, SOME STRING");
    my_strcpy(Str_1_Loc, "DHRYSTONE PROGRAM, 1'ST STRING");
    Arr_2_Glob[8][7] = 10;

    puts_uart("DHRY21_STD N=");
    put_u32_dec((uint32_t)Number_Of_Runs);
    puts_uart("\r\n");

    uint64_t t0 = rdtsc();

    for (Run_Index = 1; Run_Index <= Number_Of_Runs; ++Run_Index) {
        Proc_5();
        Proc_4();
        Int_1_Loc = 2;
        Int_2_Loc = 3;
        my_strcpy(Str_2_Loc, "DHRYSTONE PROGRAM, 2'ND STRING");
        Enum_Loc = Ident_2;
        Bool_Glob = !Func_2(Str_1_Loc, Str_2_Loc);
        while (Int_1_Loc < Int_2_Loc) {
            Int_3_Loc = 5 * Int_1_Loc - Int_2_Loc;
            Proc_7(Int_1_Loc, Int_2_Loc, &Int_3_Loc);
            Int_1_Loc += 1;
        }
        Proc_8(Arr_1_Glob, Arr_2_Glob, Int_1_Loc, Int_3_Loc);
        Proc_1(Ptr_Glob);
        for (Ch_Index = 'A'; Ch_Index <= Ch_2_Glob; ++Ch_Index) {
            if (Enum_Loc == Func_1(Ch_Index, 'C')) {
                Proc_6(Ident_1, &Enum_Loc);
                my_strcpy(Str_2_Loc, "DHRYSTONE PROGRAM, 3'RD STRING");
                Int_2_Loc = Run_Index;
                Int_Glob = Run_Index;
            }
        }
        Int_2_Loc = Int_2_Loc * Int_1_Loc;
        Int_1_Loc = Int_2_Loc / Int_3_Loc;
        Int_2_Loc = 7 * (Int_2_Loc - Int_3_Loc) - Int_1_Loc;
        Proc_2(&Int_1_Loc);
    }

    uint64_t t1 = rdtsc();
    uint64_t dt = t1 - t0;

    int ok = 1;
    if (Int_Glob != 5) ok = 0;
    if (Bool_Glob != 1) ok = 0;
    if (Ch_1_Glob != 'A') ok = 0;
    if (Ch_2_Glob != 'B') ok = 0;
    if (Arr_1_Glob[8] != 7) ok = 0;
    if (Arr_2_Glob[8][7] != Number_Of_Runs + 10) ok = 0;
    if (Ptr_Glob->Discr != 0) ok = 0;
    if (Ptr_Glob->variant.var_1.Enum_Comp != 2) ok = 0;
    if (Ptr_Glob->variant.var_1.Int_Comp != 17) ok = 0;
    if (my_strcmp(Ptr_Glob->variant.var_1.Str_Comp, "DHRYSTONE PROGRAM, SOME STRING") != 0) ok = 0;
    if (Next_Ptr_Glob->Discr != 0) ok = 0;
    if (Next_Ptr_Glob->variant.var_1.Enum_Comp != 1) ok = 0;
    if (Next_Ptr_Glob->variant.var_1.Int_Comp != 18) ok = 0;
    if (my_strcmp(Next_Ptr_Glob->variant.var_1.Str_Comp, "DHRYSTONE PROGRAM, SOME STRING") != 0) ok = 0;
    if (Int_1_Loc != 5) ok = 0;
    if (Int_2_Loc != 13) ok = 0;
    if (Int_3_Loc != 7) ok = 0;
    if (Enum_Loc != 1) ok = 0;
    if (my_strcmp(Str_1_Loc, "DHRYSTONE PROGRAM, 1'ST STRING") != 0) ok = 0;
    if (my_strcmp(Str_2_Loc, "DHRYSTONE PROGRAM, 2'ND STRING") != 0) ok = 0;

    puts_uart(ok ? "DHRY21_PASS" : "DHRY21_FAIL");
    puts_uart(" CYC=0x");
    put_u32_hex((uint32_t)(dt >> 32));
    put_u32_hex((uint32_t)(dt & 0xFFFFFFFFU));
    puts_uart("\r\n");
    putc_uart('\0');
}
