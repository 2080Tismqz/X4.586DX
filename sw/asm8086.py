#!/usr/bin/env python3
"""
asm8086.py - Two-pass 8086 + 8087 real-mode assembler.
Generates 64 KB ROM hex (32768 x 16-bit words for Verilog $readmemh) and listing.
"""

import re
import sys
import struct

REG8  = {'AL':0,'CL':1,'DL':2,'BL':3,'AH':4,'CH':5,'DH':6,'BH':7}
REG16 = {'AX':0,'CX':1,'DX':2,'BX':3,'SP':4,'BP':5,'SI':6,'DI':7}
SREG  = {'ES':0,'CS':1,'SS':2,'DS':3}
SEG_PFX = {'ES':0x26, 'CS':0x2E, 'SS':0x36, 'DS':0x3E}
PREFIX_MAP = {'LOCK':0xF0, 'REPNE':0xF2, 'REPNZ':0xF2, 'REP':0xF3, 'REPE':0xF3, 'REPZ':0xF3,
              'ES':0x26, 'CS':0x2E, 'SS':0x36, 'DS':0x3E}

JCC = {
    'JO':0x70,'JNO':0x71,'JB':0x72,'JC':0x72,'JNAE':0x72,'JNB':0x73,'JAE':0x73,'JNC':0x73,
    'JE':0x74,'JZ':0x74,'JNE':0x75,'JNZ':0x75,'JBE':0x76,'JNA':0x76,'JNBE':0x77,'JA':0x77,
    'JS':0x78,'JNS':0x79,'JP':0x7A,'JPE':0x7A,'JNP':0x7B,'JPO':0x7B,'JL':0x7C,'JNGE':0x7C,
    'JNL':0x7D,'JGE':0x7D,'JLE':0x7E,'JNG':0x7E,'JNLE':0x7F,'JG':0x7F,
    'LOOPNE':0xE0,'LOOPNZ':0xE0,'LOOPE':0xE1,'LOOPZ':0xE1,'LOOP':0xE2,'JCXZ':0xE3
}

SIMPLE_8086 = {
    'NOP':0x90,'CBW':0x98,'CWD':0x99,'WAIT':0x9B,'FWAIT':0x9B,'PUSHF':0x9C,'POPF':0x9D,
    'SAHF':0x9E,'LAHF':0x9F,'MOVSB':0xA4,'MOVSW':0xA5,'CMPSB':0xA6,'CMPSW':0xA7,
    'STOSB':0xAA,'STOSW':0xAB,'LODSB':0xAC,'LODSW':0xAD,'SCASB':0xAE,'SCASW':0xAF,
    'RET':0xC3,'RETF':0xCB,'INT3':0xCC,'INTO':0xCE,'IRET':0xCF,'XLAT':0xD7,'XLATB':0xD7,
    'LOCK':0xF0,'REPNE':0xF2,'REPNZ':0xF2,'REP':0xF3,'REPE':0xF3,'REPZ':0xF3,
    'HLT':0xF4,'CMC':0xF5,'CLC':0xF8,'STC':0xF9,'CLI':0xFA,'STI':0xFB,'CLD':0xFC,'STD':0xFD,
    'DAA':0x27,'DAS':0x2F,'AAA':0x37,'AAS':0x3F,'AAM':None,'AAD':None
}

ALU_OPS = {'ADD':0,'OR':1,'ADC':2,'SBB':3,'AND':4,'SUB':5,'XOR':6,'CMP':7}
SHIFT_OPS = {'ROL':0,'ROR':1,'RCL':2,'RCR':3,'SHL':4,'SAL':4,'SHR':5,'SAR':7}

F87_CONST = {
    'FLD1':(0xD9,0xE8), 'FLDL2T':(0xD9,0xE9), 'FLDL2E':(0xD9,0xEA),
    'FLDPI':(0xD9,0xEB), 'FLDLG2':(0xD9,0xEC), 'FLDLN2':(0xD9,0xED), 'FLDZ':(0xD9,0xEE),
    'FCHS':(0xD9,0xE0), 'FABS':(0xD9,0xE1), 'FTST':(0xD9,0xE4), 'FXAM':(0xD9,0xE5),
    'F2XM1':(0xD9,0xF0), 'FYL2X':(0xD9,0xF1), 'FPTAN':(0xD9,0xF2), 'FPATAN':(0xD9,0xF3),
    'FXTRACT':(0xD9,0xF4), 'FPREM1':(0xD9,0xF5), 'FDECSTP':(0xD9,0xF6), 'FINCSTP':(0xD9,0xF7),
    'FPREM':(0xD9,0xF8), 'FYL2XP1':(0xD9,0xF9), 'FSQRT':(0xD9,0xFA), 'FRNDINT':(0xD9,0xFC),
    'FSCALE':(0xD9,0xFD), 'FNOP':(0xD9,0xD0),
    'FUCOMPP':(0xDA,0xE9), 'FCOMPP':(0xDE,0xD9),
    'FNENI':(0xDB,0xE0), 'FNDISI':(0xDB,0xE1), 'FNCLEX':(0xDB,0xE2), 'FNINIT':(0xDB,0xE3),
}

def strip_comment(line):
    in_q = None
    for idx, ch in enumerate(line):
        if in_q:
            if ch == in_q:
                in_q = None
        else:
            if ch in ("'", '"'):
                in_q = ch
            elif ch == ';':
                return line[:idx]
    return line

def split_args(s):
    args = []
    cur = []
    in_q = None
    depth = 0
    for ch in s:
        if in_q:
            cur.append(ch)
            if ch == in_q:
                in_q = None
        else:
            if ch in ("'", '"'):
                in_q = ch
                cur.append(ch)
            elif ch == '[':
                depth += 1
                cur.append(ch)
            elif ch == ']':
                depth -= 1
                cur.append(ch)
            elif ch == ',' and depth == 0:
                args.append(''.join(cur).strip())
                cur = []
            else:
                cur.append(ch)
    tail = ''.join(cur).strip()
    if tail:
        args.append(tail)
    return args

def eval_expr(expr, syms, pc, pass_num, last_global=""):
    s = expr.strip()
    if not s:
        raise ValueError("Empty expression")
    # Handle single-char literal 'A'
    if len(s) == 3 and s[0] == "'" and s[2] == "'":
        return ord(s[1])
    # Replace $ with current PC, hex suffixes 0x.. or ..h
    tokens = re.findall(r"'(?:\\.|[^'])'|0x[0-9A-Fa-f]+|[0-9][0-9A-Fa-f]*[hH]|[0-9]+|[A-Za-z_.$][A-Za-z0-9_.$]*|[+\-*/&|^~()<>]+", s)
    out = []
    for tok in tokens:
        if len(tok) >= 3 and tok[0] == "'" and tok[-1] == "'":
            out.append(str(ord(tok[1])))
        elif tok == '$':
            out.append(str(pc))
        elif tok.lower().startswith('0x'):
            out.append(str(int(tok, 16)))
        elif len(tok) >= 2 and tok[-1] in 'hH' and all(c in '0123456789abcdefABCDEF' for c in tok[:-1]) and tok[0].isdigit():
            out.append(str(int(tok[:-1], 16)))
        elif tok.isdigit():
            out.append(tok)
        elif re.match(r'^[A-Za-z_.$][A-Za-z0-9_.$]*$', tok):
            u = (last_global + tok.upper()) if tok.startswith(".") else tok.upper()
            if u in syms:
                out.append(str(syms[u]))
            elif tok in syms:
                out.append(str(syms[tok]))
            elif pass_num == 1:
                out.append('0')
            else:
                raise ValueError(f"Undefined symbol: {tok}")
        else:
            out.append(tok)
    expr_py = ' '.join(out).replace('/', '//')
    return int(eval(expr_py, {"__builtins__": None}, {}))

def parse_operand(op, syms, pc, pass_num, last_global=""):
    s = op.strip()
    u = s.upper()
    # Size prefix
    size = None
    for kw, sz in [('BYTE PTR ',1),('WORD PTR ',2),('DWORD PTR ',4),('QWORD PTR ',8),('TBYTE PTR ',10),
                   ('BYTE ',1),('WORD ',2),('DWORD ',4),('QWORD ',8),('TBYTE ',10)]:
        if u.startswith(kw):
            size = sz
            s = s[len(kw):].strip()
            u = s.upper()
            break
    if u in REG8:
        return ('reg8', REG8[u], 1)
    if u in REG16:
        return ('reg16', REG16[u], 2)
    if u in SREG:
        return ('sreg', SREG[u], 2)
    if u == 'ST' or u == 'ST(0)':
        return ('st', 0, 10)
    m_st = re.match(r'^ST\(([0-7])\)$', u)
    if m_st:
        return ('st', int(m_st.group(1)), 10)
    # Memory operand [...]
    m_mem = re.match(r'^(?:(ES|CS|SS|DS)\s*:\s*)?\[(.*)\]$', s, re.I)
    if m_mem:
        seg_pfx = SEG_PFX[m_mem.group(1).upper()] if m_mem.group(1) else None
        inner = m_mem.group(2).strip()
        if not inner:
            raise ValueError(f"Empty memory operand: {op}")
        # Check optional seg: inside brackets
        m_inseg = re.match(r'^(ES|CS|SS|DS)\s*:\s*(.*)$', inner, re.I)
        if m_inseg:
            seg_pfx = SEG_PFX[m_inseg.group(1).upper()]
            inner = m_inseg.group(2).strip()
        # Extract base/index registers
        parts = re.split(r'([+-])', inner.replace(' ', ''))
        regs = []
        disp_parts = []
        sign = '+'
        for p in parts:
            if not p:
                continue
            if p in ('+', '-'):
                sign = p
            else:
                pu = p.upper()
                if sign == '+' and pu in ('BX','BP','SI','DI'):
                    regs.append(pu)
                else:
                    disp_parts.append(sign + p)
                sign = '+'
        disp_str = ''.join(disp_parts)
        disp_val = eval_expr(disp_str, syms, pc, pass_num, last_global) if disp_parts else 0
        has_disp = len(disp_parts) > 0
        has_sym_disp = bool(re.search(r'[A-Za-z_.$]', disp_str)) if disp_parts else False
        rset = tuple(sorted(regs))
        rm_map = {
            ('BX','SI'): 0, ('BX','DI'): 1, ('BP','SI'): 2, ('BP','DI'): 3,
            ('SI',): 4, ('DI',): 5, ('BP',): 6, ('BX',): 7
        }
        if not regs:
            return ('mem', (seg_pfx, 0, 6, disp_val & 0xFFFF, 2), size)
        if rset not in rm_map:
            raise ValueError(f"Invalid addressing mode: {op}")
        rm = rm_map[rset]
        if not has_disp and rm != 6:
            return ('mem', (seg_pfx, 0, rm, 0, 0), size)
        if -128 <= disp_val <= 127 and not has_sym_disp:
            return ('mem', (seg_pfx, 1, rm, disp_val & 0xFF, 1), size)
        return ('mem', (seg_pfx, 2, rm, disp_val & 0xFFFF, 2), size)
    # Immediate
    val = eval_expr(s, syms, pc, pass_num, last_global)
    return ('imm', val, size)

def enc_modrm(mod, reg, rm, disp, dlen):
    b = [(mod << 6) | ((reg & 7) << 3) | (rm & 7)]
    if dlen == 1:
        b.append(disp & 0xFF)
    elif dlen == 2:
        b.extend([disp & 0xFF, (disp >> 8) & 0xFF])
    return b

def emit_op_mem(lead_pfx, op_bytes, reg_field, mem_info, tail_bytes=()):
    seg_pfx, mod, rm, disp, dlen = mem_info
    out = list(lead_pfx)
    if seg_pfx is not None:
        out.append(seg_pfx)
    out.extend(op_bytes)
    out.extend(enc_modrm(mod, reg_field, rm, disp, dlen))
    out.extend(tail_bytes)
    return out

def assemble(src_text):
    lines = src_text.splitlines()
    syms = {}
    org = 0

    for pass_num in (1, 2):
        pc = org
        out_bytes = bytearray()
        base_org = org
        listing = []
        last_global = ""

        for lineno, raw_line in enumerate(lines, 1):
            line = strip_comment(raw_line).strip()
            if not line:
                if pass_num == 2:
                    listing.append(f"        {raw_line}")
                continue

            # Handle EQU
            m_equ = re.match(r'^([A-Za-z_.][A-Za-z0-9_.]*)\s+EQU\s+(.*)$', line, re.I)
            if m_equ:
                name = m_equ.group(1).upper()
                if name.startswith('.'):
                    name = last_global + name
                syms[name] = eval_expr(m_equ.group(2), syms, pc, pass_num, last_global)
                if pass_num == 2:
                    listing.append(f"        {raw_line}")
                continue

            # Handle labels (may be followed by instruction on same line)
            while True:
                m_lbl = re.match(r'^([A-Za-z_.][A-Za-z0-9_.]*):(.*)$', line)
                if not m_lbl:
                    break
                lbl = m_lbl.group(1).upper()
                if lbl.startswith('.'):
                    lbl = last_global + lbl
                else:
                    last_global = lbl
                if pass_num == 1:
                    syms[lbl] = pc
                line = m_lbl.group(2).strip()
            if not line:
                if pass_num == 2:
                    listing.append(f"{pc:04X}:   {raw_line}")
                continue

            # Directives
            m_tok = re.match(r'^([A-Za-z0-9_.]+)(?:\s+(.*))?$', line)
            if not m_tok:
                raise ValueError(f"Line {lineno}: syntax error: {raw_line}")
            mnem = m_tok.group(1).upper()
            rest = (m_tok.group(2) or '').strip()

            if mnem == 'ORG':
                new_pc = eval_expr(rest, syms, pc, pass_num, last_global)
                if pass_num == 1:
                    if pc == 0 and len(out_bytes) == 0:
                        org = new_pc
                        base_org = new_pc
                    pc = new_pc
                else:
                    if new_pc > base_org + len(out_bytes):
                        out_bytes.extend(b'\xFF' * (new_pc - (base_org + len(out_bytes))))
                    pc = new_pc
                    listing.append(f"{pc:04X}:   {raw_line}")
                continue

            if mnem in ('BITS', 'CPU', 'SECTION', 'SEGMENT'):
                continue

            # Handle TIMES n <item>
            repeat_cnt = 1
            if mnem == 'TIMES':
                m_t = re.match(r'^([^\s]+)\s+(.*)$', rest)
                if not m_t:
                    raise ValueError(f"Line {lineno}: bad TIMES")
                repeat_cnt = eval_expr(m_t.group(1), syms, pc, pass_num, last_global)
                m_tok = re.match(r'^([A-Za-z0-9_.]+)(?:\s+(.*))?$', m_t.group(2).strip())
                mnem = m_tok.group(1).upper()
                rest = (m_tok.group(2) or '').strip()

            # Peel leading prefixes when followed by an instruction (e.g. REP STOSW, REP MOVSW)
            lead_pfx = []
            while mnem in PREFIX_MAP and rest:
                lead_pfx.append(PREFIX_MAP[mnem])
                m_tok = re.match(r'^([A-Za-z0-9_.]+)(?:\s+(.*))?$', rest)
                if not m_tok:
                    raise ValueError(f"Line {lineno}: invalid instruction after prefix {mnem}: {raw_line}")
                mnem = m_tok.group(1).upper()
                rest = (m_tok.group(2) or '').strip()

            def emit_insn():
                nonlocal pc
                args = split_args(rest) if rest else []

                if mnem == 'DB':
                    b = []
                    for a in args:
                        if (a.startswith('"') and a.endswith('"')) or (a.startswith("'") and a.endswith("'") and len(a) != 3):
                            b.extend(a[1:-1].encode('latin1'))
                        else:
                            b.append(eval_expr(a, syms, pc, pass_num, last_global) & 0xFF)
                    return b
                if mnem == 'DW':
                    b = []
                    for a in args:
                        v = eval_expr(a, syms, pc, pass_num, last_global) & 0xFFFF
                        b.extend([v & 0xFF, (v >> 8) & 0xFF])
                    return b
                if mnem == 'DD':
                    b = []
                    for a in args:
                        try:
                            v = eval_expr(a, syms, pc, pass_num, last_global) & 0xFFFFFFFF
                            b.extend(list(struct.pack('<I', v)))
                        except Exception:
                            b.extend(list(struct.pack('<f', float(a))))
                    return b
                if mnem == 'DQ':
                    b = []
                    for a in args:
                        try:
                            v = eval_expr(a, syms, pc, pass_num, last_global) & 0xFFFFFFFFFFFFFFFF
                            b.extend(list(struct.pack('<Q', v)))
                        except Exception:
                            b.extend(list(struct.pack('<d', float(a))))
                    return b

                # Segment prefix standalone
                if mnem in SEG_PFX and not args:
                    return [SEG_PFX[mnem]]

                if mnem in SIMPLE_8086:
                    if mnem == 'AAM':
                        imm = eval_expr(args[0], syms, pc, pass_num, last_global) if args else 10
                        return [0xD4, imm & 0xFF]
                    if mnem == 'AAD':
                        imm = eval_expr(args[0], syms, pc, pass_num, last_global) if args else 10
                        return [0xD5, imm & 0xFF]
                    return [SIMPLE_8086[mnem]]

                if mnem in ('RET', 'RETF') and len(args) == 1:
                    imm = eval_expr(args[0], syms, pc, pass_num, last_global) & 0xFFFF
                    return [0xC2 if mnem == 'RET' else 0xCA, imm & 0xFF, (imm >> 8) & 0xFF]

                if mnem == 'INT':
                    v = eval_expr(args[0], syms, pc, pass_num, last_global) & 0xFF
                    return [0xCC] if v == 3 else [0xCD, v]

                if mnem in JCC:
                    target = eval_expr(args[0], syms, pc, pass_num, last_global)
                    rel = target - (pc + 2)
                    if pass_num == 2 and not (-128 <= rel <= 127):
                        raise ValueError(f"Line {lineno}: branch out of range ({rel}) for {mnem} {args[0]}")
                    return [JCC[mnem], rel & 0xFF]

                if mnem == 'JMP':
                    a0 = args[0]
                    if ':' in a0 and '[' not in a0:
                        seg_s, off_s = a0.split(':', 1)
                        seg = eval_expr(seg_s, syms, pc, pass_num, last_global) & 0xFFFF
                        off = eval_expr(off_s, syms, pc, pass_num, last_global) & 0xFFFF
                        return [0xEA, off & 0xFF, (off >> 8) & 0xFF, seg & 0xFF, (seg >> 8) & 0xFF]
                    u0 = a0.upper()
                    is_short = False
                    if u0.startswith('SHORT '):
                        is_short = True
                        a0 = a0[6:].strip()
                    op0 = parse_operand(a0, syms, pc, pass_num, last_global)
                    if op0[0] == 'imm':
                        if is_short:
                            rel = op0[1] - (pc + 2)
                            if pass_num == 2 and not (-128 <= rel <= 127):
                                raise ValueError(f"Line {lineno}: JMP SHORT out of range ({rel})")
                            return [0xEB, rel & 0xFF]
                        rel = op0[1] - (pc + 3)
                        return [0xE9, rel & 0xFF, (rel >> 8) & 0xFF]
                    if op0[0] == 'reg16':
                        return [0xFF, 0xE0 | op0[1]]
                    if op0[0] == 'mem':
                        reg_f = 5 if op0[2] == 4 else 4
                        return emit_op_mem((), [0xFF], reg_f, op0[1])

                if mnem == 'CALL':
                    a0 = args[0]
                    if ':' in a0 and '[' not in a0:
                        seg_s, off_s = a0.split(':', 1)
                        seg = eval_expr(seg_s, syms, pc, pass_num, last_global) & 0xFFFF
                        off = eval_expr(off_s, syms, pc, pass_num, last_global) & 0xFFFF
                        return [0x9A, off & 0xFF, (off >> 8) & 0xFF, seg & 0xFF, (seg >> 8) & 0xFF]
                    op0 = parse_operand(a0, syms, pc, pass_num, last_global)
                    if op0[0] == 'imm':
                        rel = op0[1] - (pc + 3)
                        return [0xE8, rel & 0xFF, (rel >> 8) & 0xFF]
                    if op0[0] == 'reg16':
                        return [0xFF, 0xD0 | op0[1]]
                    if op0[0] == 'mem':
                        reg_f = 3 if op0[2] == 4 else 2
                        return emit_op_mem((), [0xFF], reg_f, op0[1])

                if mnem in ('PUSH', 'POP'):
                    op0 = parse_operand(args[0], syms, pc, pass_num, last_global)
                    is_pop = (mnem == 'POP')
                    if op0[0] == 'reg16':
                        return [(0x58 if is_pop else 0x50) | op0[1]]
                    if op0[0] == 'sreg':
                        return [(0x07 if is_pop else 0x06) | (op0[1] << 3)]
                    if op0[0] == 'mem':
                        return emit_op_mem((), [0x8F], 0, op0[1]) if is_pop else emit_op_mem((), [0xFF], 6, op0[1])

                if mnem in ('INC', 'DEC'):
                    op0 = parse_operand(args[0], syms, pc, pass_num, last_global)
                    is_dec = (mnem == 'DEC')
                    if op0[0] == 'reg16':
                        return [(0x48 if is_dec else 0x40) | op0[1]]
                    if op0[0] == 'reg8':
                        return [0xFE, (0xC8 if is_dec else 0xC0) | op0[1]]
                    if op0[0] == 'mem':
                        w = 0 if op0[2] == 1 else 1
                        return emit_op_mem((), [0xFE | w], 1 if is_dec else 0, op0[1])

                if mnem in ('NOT','NEG','MUL','IMUL','DIV','IDIV'):
                    grp3 = {'NOT':2,'NEG':3,'MUL':4,'IMUL':5,'DIV':6,'IDIV':7}[mnem]
                    op0 = parse_operand(args[0], syms, pc, pass_num, last_global)
                    if op0[0] == 'reg8':
                        return [0xF6, 0xC0 | (grp3 << 3) | op0[1]]
                    if op0[0] == 'reg16':
                        return [0xF7, 0xC0 | (grp3 << 3) | op0[1]]
                    if op0[0] == 'mem':
                        w = 0 if op0[2] == 1 else 1
                        return emit_op_mem((), [0xF6 | w], grp3, op0[1])

                if mnem in ('IN', 'OUT'):
                    is_out = (mnem == 'OUT')
                    dst = parse_operand(args[0], syms, pc, pass_num, last_global)
                    src = parse_operand(args[1], syms, pc, pass_num, last_global)
                    acc = src if is_out else dst
                    prt = dst if is_out else src
                    w = 1 if acc[0] == 'reg16' else 0
                    if prt[0] == 'reg16' and prt[1] == 2: # DX
                        return [(0xEE if is_out else 0xEC) | w]
                    return [(0xE6 if is_out else 0xE4) | w, prt[1] & 0xFF]

                if mnem in ('LEA', 'LDS', 'LES'):
                    op0 = parse_operand(args[0], syms, pc, pass_num, last_global)
                    op1 = parse_operand(args[1], syms, pc, pass_num, last_global)
                    opc = {'LEA':0x8D,'LES':0xC4,'LDS':0xC5}[mnem]
                    return emit_op_mem((), [opc], op0[1], op1[1])

                if mnem == 'XCHG':
                    op0 = parse_operand(args[0], syms, pc, pass_num, last_global)
                    op1 = parse_operand(args[1], syms, pc, pass_num, last_global)
                    if op0[0] == 'reg16' and op0[1] == 0 and op1[0] == 'reg16':
                        return [0x90 | op1[1]]
                    if op1[0] == 'reg16' and op1[1] == 0 and op0[0] == 'reg16':
                        return [0x90 | op0[1]]
                    if op0[0] == 'reg8' and op1[0] == 'reg8':
                        return [0x86, 0xC0 | (op0[1] << 3) | op1[1]]
                    if op0[0] == 'reg16' and op1[0] == 'reg16':
                        return [0x87, 0xC0 | (op0[1] << 3) | op1[1]]
                    if op0[0] == 'mem':
                        w = 0 if op1[0] == 'reg8' else 1
                        return emit_op_mem((), [0x86 | w], op1[1], op0[1])
                    if op1[0] == 'mem':
                        w = 0 if op0[0] == 'reg8' else 1
                        return emit_op_mem((), [0x86 | w], op0[1], op1[1])

                if mnem in SHIFT_OPS:
                    sop = SHIFT_OPS[mnem]
                    op0 = parse_operand(args[0], syms, pc, pass_num, last_global)
                    op1 = parse_operand(args[1], syms, pc, pass_num, last_global)
                    v = 1 if (op1[0] == 'reg8' and op1[1] == 1) else 0
                    if v == 0 and op1[0] == 'imm' and op1[1] != 1:
                        raise ValueError(f"Line {lineno}: 8086 shift count must be 1 or CL")
                    if op0[0] == 'reg8':
                        return [0xD0 | (v << 1), 0xC0 | (sop << 3) | op0[1]]
                    if op0[0] == 'reg16':
                        return [0xD1 | (v << 1), 0xC0 | (sop << 3) | op0[1]]
                    if op0[0] == 'mem':
                        w = 0 if op0[2] == 1 else 1
                        return emit_op_mem((), [0xD0 | (v << 1) | w], sop, op0[1])

                if mnem == 'TEST':
                    op0 = parse_operand(args[0], syms, pc, pass_num, last_global)
                    op1 = parse_operand(args[1], syms, pc, pass_num, last_global)
                    if op0[0] == 'reg8' and op1[0] == 'reg8':
                        return [0x84, 0xC0 | (op1[1] << 3) | op0[1]]
                    if op0[0] == 'reg16' and op1[0] == 'reg16':
                        return [0x85, 0xC0 | (op1[1] << 3) | op0[1]]
                    if op0[0] == 'mem' and op1[0] in ('reg8','reg16'):
                        w = 0 if op1[0] == 'reg8' else 1
                        return emit_op_mem((), [0x84 | w], op1[1], op0[1])
                    if op0[0] in ('reg8','reg16') and op1[0] == 'mem':
                        w = 0 if op0[0] == 'reg8' else 1
                        return emit_op_mem((), [0x84 | w], op0[1], op1[1])
                    if op1[0] == 'imm':
                        if op0[0] == 'reg8' and op0[1] == 0:
                            return [0xA8, op1[1] & 0xFF]
                        if op0[0] == 'reg16' and op0[1] == 0:
                            return [0xA9, op1[1] & 0xFF, (op1[1] >> 8) & 0xFF]
                        if op0[0] == 'reg8':
                            return [0xF6, 0xC0 | op0[1], op1[1] & 0xFF]
                        if op0[0] == 'reg16':
                            return [0xF7, 0xC0 | op0[1], op1[1] & 0xFF, (op1[1] >> 8) & 0xFF]
                        if op0[0] == 'mem':
                            w = 0 if op0[2] == 1 else 1
                            tail = [op1[1] & 0xFF, (op1[1] >> 8) & 0xFF] if w else [op1[1] & 0xFF]
                            return emit_op_mem((), [0xF6 | w], 0, op0[1], tail)

                if mnem in ALU_OPS:
                    aop = ALU_OPS[mnem]
                    op0 = parse_operand(args[0], syms, pc, pass_num, last_global)
                    op1 = parse_operand(args[1], syms, pc, pass_num, last_global)
                    if op0[0] == 'reg8' and op1[0] == 'reg8':
                        return [(aop << 3) | 0x00, 0xC0 | (op1[1] << 3) | op0[1]]
                    if op0[0] == 'reg16' and op1[0] == 'reg16':
                        return [(aop << 3) | 0x01, 0xC0 | (op1[1] << 3) | op0[1]]
                    if op0[0] == 'mem' and op1[0] in ('reg8','reg16'):
                        w = 0 if op1[0] == 'reg8' else 1
                        return emit_op_mem((), [(aop << 3) | w], op1[1], op0[1])
                    if op0[0] in ('reg8','reg16') and op1[0] == 'mem':
                        w = 0 if op0[0] == 'reg8' else 1
                        return emit_op_mem((), [(aop << 3) | 0x02 | w], op0[1], op1[1])
                    if op1[0] == 'imm':
                        imm = op1[1]
                        if op0[0] == 'reg8' and op0[1] == 0:
                            return [(aop << 3) | 0x04, imm & 0xFF]
                        if op0[0] == 'reg16' and op0[1] == 0 and not (-128 <= imm <= 127):
                            return [(aop << 3) | 0x05, imm & 0xFF, (imm >> 8) & 0xFF]
                        if op0[0] == 'reg8':
                            return [0x80, 0xC0 | (aop << 3) | op0[1], imm & 0xFF]
                        if op0[0] == 'reg16':
                            if -128 <= imm <= 127:
                                return [0x83, 0xC0 | (aop << 3) | op0[1], imm & 0xFF]
                            return [0x81, 0xC0 | (aop << 3) | op0[1], imm & 0xFF, (imm >> 8) & 0xFF]
                        if op0[0] == 'mem':
                            w = 0 if op0[2] == 1 else 1
                            if w and -128 <= imm <= 127:
                                return emit_op_mem((), [0x83], aop, op0[1], [imm & 0xFF])
                            tail = [imm & 0xFF, (imm >> 8) & 0xFF] if w else [imm & 0xFF]
                            return emit_op_mem((), [0x80 | w], aop, op0[1], tail)

                if mnem == 'MOV':
                    op0 = parse_operand(args[0], syms, pc, pass_num, last_global)
                    op1 = parse_operand(args[1], syms, pc, pass_num, last_global)
                    if op0[0] == 'reg8' and op1[0] == 'reg8':
                        return [0x88, 0xC0 | (op1[1] << 3) | op0[1]]
                    if op0[0] == 'reg16' and op1[0] == 'reg16':
                        return [0x89, 0xC0 | (op1[1] << 3) | op0[1]]
                    if op0[0] == 'mem' and op1[0] in ('reg8','reg16'):
                        w = 0 if op1[0] == 'reg8' else 1
                        return emit_op_mem((), [0x88 | w], op1[1], op0[1])
                    if op0[0] in ('reg8','reg16') and op1[0] == 'mem':
                        w = 0 if op0[0] == 'reg8' else 1
                        return emit_op_mem((), [0x8A | w], op0[1], op1[1])
                    if op0[0] == 'reg8' and op1[0] == 'imm':
                        return [0xB0 | op0[1], op1[1] & 0xFF]
                    if op0[0] == 'reg16' and op1[0] == 'imm':
                        return [0xB8 | op0[1], op1[1] & 0xFF, (op1[1] >> 8) & 0xFF]
                    if op0[0] == 'mem' and op1[0] == 'imm':
                        w = 0 if op0[2] == 1 else 1
                        tail = [op1[1] & 0xFF, (op1[1] >> 8) & 0xFF] if w else [op1[1] & 0xFF]
                        return emit_op_mem((), [0xC6 | w], 0, op0[1], tail)
                    if op0[0] == 'sreg' and op1[0] == 'reg16':
                        return [0x8E, 0xC0 | (op0[1] << 3) | op1[1]]
                    if op0[0] == 'sreg' and op1[0] == 'mem':
                        return emit_op_mem((), [0x8E], op0[1], op1[1])
                    if op0[0] == 'reg16' and op1[0] == 'sreg':
                        return [0x8C, 0xC0 | (op1[1] << 3) | op0[1]]
                    if op0[0] == 'mem' and op1[0] == 'sreg':
                        return emit_op_mem((), [0x8C], op1[1], op0[1])

                # =========================================================
                # 8087 FPU Instructions
                # =========================================================
                if mnem in F87_CONST:
                    a, b = F87_CONST[mnem]
                    return [a, b]
                if mnem == 'FINIT':  return [0x9B, 0xDB, 0xE3]
                if mnem == 'FCLEX':  return [0x9B, 0xDB, 0xE2]
                if mnem == 'FDISI':  return [0x9B, 0xDB, 0xE1]
                if mnem == 'FENI':   return [0x9B, 0xDB, 0xE0]

                def f87_mem(pfx9b, esc, regf, mem_op):
                    return emit_op_mem([0x9B] if pfx9b else (), [esc], regf, mem_op)

                if mnem in ('FNSTCW','FSTCW','FLDCW','FNSTSW','FSTSW','FSTENV','FNSTENV','FLDENV','FNSAVE','FSAVE','FRSTOR'):
                    op0 = parse_operand(args[0], syms, pc, pass_num, last_global)
                    tbl = {
                        'FLDENV':(0,0xD9,4), 'FLDCW':(0,0xD9,5), 'FNSTENV':(0,0xD9,6), 'FSTENV':(1,0xD9,6),
                        'FNSTCW':(0,0xD9,7), 'FSTCW':(1,0xD9,7),
                        'FRSTOR':(0,0xDD,4), 'FNSAVE':(0,0xDD,6), 'FSAVE':(1,0xDD,6),
                        'FNSTSW':(0,0xDD,7), 'FSTSW':(1,0xDD,7),
                    }
                    p9b, esc, rf = tbl[mnem]
                    return f87_mem(p9b, esc, rf, op0[1])

                if mnem in ('FLD','FST','FSTP'):
                    op0 = parse_operand(args[0], syms, pc, pass_num, last_global)
                    if op0[0] == 'st':
                        if mnem == 'FLD':  return [0xD9, 0xC0 | op0[1]]
                        if mnem == 'FST':  return [0xDD, 0xD0 | op0[1]]
                        if mnem == 'FSTP': return [0xDD, 0xD8 | op0[1]]
                    sz = op0[2] or 4
                    if sz == 4:
                        rf = {'FLD':0,'FST':2,'FSTP':3}[mnem]
                        return f87_mem(0, 0xD9, rf, op0[1])
                    if sz == 8:
                        rf = {'FLD':0,'FST':2,'FSTP':3}[mnem]
                        return f87_mem(0, 0xDD, rf, op0[1])
                    if sz == 10:
                        rf = {'FLD':5,'FSTP':7}[mnem]
                        return f87_mem(0, 0xDB, rf, op0[1])

                if mnem in ('FILD','FIST','FISTP'):
                    op0 = parse_operand(args[0], syms, pc, pass_num, last_global)
                    sz = op0[2] or 2
                    if sz == 2:
                        return f87_mem(0, 0xDF, {'FILD':0,'FIST':2,'FISTP':3}[mnem], op0[1])
                    if sz == 4:
                        return f87_mem(0, 0xDB, {'FILD':0,'FIST':2,'FISTP':3}[mnem], op0[1])
                    if sz == 8:
                        return f87_mem(0, 0xDF, {'FILD':5,'FISTP':7}[mnem], op0[1])

                if mnem in ('FBLD','FBSTP'):
                    op0 = parse_operand(args[0], syms, pc, pass_num, last_global)
                    return f87_mem(0, 0xDF, 4 if mnem == 'FBLD' else 6, op0[1])

                if mnem == 'FXCH':
                    i = parse_operand(args[0], syms, pc, pass_num, last_global)[1] if args else 1
                    return [0xD9, 0xC8 | i]

                if mnem == 'FFREE':
                    i = parse_operand(args[0], syms, pc, pass_num, last_global)[1]
                    return [0xDD, 0xC0 | i]

                if mnem in ('FCOM','FCOMP','FUCOM','FUCOMP'):
                    if not args:
                        return [0xD8, 0xD1 if mnem == 'FCOM' else 0xD9]
                    op0 = parse_operand(args[0], syms, pc, pass_num, last_global)
                    if op0[0] == 'st':
                        if mnem == 'FCOM':   return [0xD8, 0xD0 | op0[1]]
                        if mnem == 'FCOMP':  return [0xD8, 0xD8 | op0[1]]
                        if mnem == 'FUCOM':  return [0xDD, 0xE0 | op0[1]]
                        if mnem == 'FUCOMP': return [0xDD, 0xE8 | op0[1]]
                    sz = op0[2] or 4
                    esc = 0xD8 if sz == 4 else 0xDC
                    return f87_mem(0, esc, 2 if mnem == 'FCOM' else 3, op0[1])

                if mnem in ('FICOM','FICOMP'):
                    op0 = parse_operand(args[0], syms, pc, pass_num, last_global)
                    sz = op0[2] or 2
                    return f87_mem(0, 0xDE if sz == 2 else 0xDA, 2 if mnem == 'FICOM' else 3, op0[1])

                if mnem in ('FADD','FADDP','FSUB','FSUBP','FSUBR','FSUBRP','FMUL','FMULP','FDIV','FDIVP','FDIVR','FDIVRP'):
                    if not args:
                        # Classic implicit pop form: FADDP / FSUBP / ... -> ST(1), ST(0)
                        base = mnem[:-1] if mnem.endswith('P') else mnem
                        rf = {'FADD':0,'FMUL':1,'FSUBR':4,'FSUB':5,'FDIVR':6,'FDIV':7}[base]
                        return [0xDE, 0xC0 | (rf << 3) | 1]
                    if len(args) == 1:
                        op0 = parse_operand(args[0], syms, pc, pass_num, last_global)
                        if op0[0] == 'mem':
                            sz = op0[2] or 4
                            esc = 0xD8 if sz == 4 else 0xDC
                            rf = {'FADD':0,'FMUL':1,'FSUB':4,'FSUBR':5,'FDIV':6,'FDIVR':7}[mnem]
                            return f87_mem(0, esc, rf, op0[1])
                        if op0[0] == 'st':
                            # Single ST(i) with P -> DE C0+..
                            rf = {'FADD':0,'FMUL':1,'FSUBR':4,'FSUB':5,'FDIVR':6,'FDIV':7}[mnem[:-1]]
                            return [0xDE, 0xC0 | (rf << 3) | op0[1]]
                    if len(args) == 2:
                        op0 = parse_operand(args[0], syms, pc, pass_num, last_global)
                        op1 = parse_operand(args[1], syms, pc, pass_num, last_global)
                        is_p = mnem.endswith('P')
                        base = mnem[:-1] if is_p else mnem
                        if op0[1] == 0 and not is_p: # ST(0), ST(i)
                            rf = {'FADD':0,'FMUL':1,'FSUB':4,'FSUBR':5,'FDIV':6,'FDIVR':7}[base]
                            return [0xD8, 0xC0 | (rf << 3) | op1[1]]
                        else: # ST(i), ST(0)
                            rf = {'FADD':0,'FMUL':1,'FSUBR':4,'FSUB':5,'FDIVR':6,'FDIV':7}[base]
                            return [0xDE if is_p else 0xDC, 0xC0 | (rf << 3) | op0[1]]

                if mnem in ('FIADD','FIMUL','FISUB','FISUBR','FIDIV','FIDIVR'):
                    op0 = parse_operand(args[0], syms, pc, pass_num, last_global)
                    sz = op0[2] or 2
                    esc = 0xDE if sz == 2 else 0xDA
                    rf = {'FIADD':0,'FIMUL':1,'FISUB':4,'FISUBR':5,'FIDIV':6,'FIDIVR':7}[mnem]
                    return f87_mem(0, esc, rf, op0[1])

                raise ValueError(f"Line {lineno}: unsupported instruction '{raw_line}'")

            chunk = []
            start_pc = pc
            for _ in range(repeat_cnt):
                pc += len(lead_pfx)
                b = emit_insn()
                chunk.extend(lead_pfx)
                chunk.extend(b)
                pc += len(b)
            if pass_num == 2:
                out_bytes.extend(chunk)
                hex_str = ''.join(f'{x:02X}' for x in chunk[:8])
                listing.append(f"{start_pc:04X}: {hex_str:<16s}  {raw_line}")

    return base_org, bytes(out_bytes), listing

def write_rom_hex(base_org, data, hex_path, total_bytes=65536):
    buf = bytearray(b'\xFF' * total_bytes)
    for i, b in enumerate(data):
        addr = base_org + i
        if 0 <= addr < total_bytes:
            buf[addr] = b
    with open(hex_path, 'w') as f:
        for i in range(0, total_bytes, 2):
            word = buf[i] | (buf[i+1] << 8)
            f.write(f"{word:04X}\n")

if __name__ == '__main__':
    if len(sys.argv) < 3:
        print("Usage: asm8086.py <input.asm> <output.hex> [output.lst]")
        sys.exit(1)
    src = open(sys.argv[1], 'r', encoding='utf-8').read()
    base_org, data, lst = assemble(src)
    write_rom_hex(base_org, data, sys.argv[2])
    if len(sys.argv) >= 4:
        open(sys.argv[3], 'w', encoding='utf-8').write('\n'.join(lst))
    print(f"Assembled {len(data)} bytes from 0x{base_org:04X} -> {sys.argv[2]}")
