"""Finite FP80 reference cases. All rounding is performed on integer ratios."""
from pathlib import Path
from random import Random
from fractions import Fraction
from subprocess import run
import sys

root = Path(__file__).resolve().parents[1]
work = root/"build/v25"
work.mkdir(parents=True,exist_ok=True)
rng = Random(250)
vectors = []

def scale(n):
    return Fraction(1 << n) if n >= 0 else Fraction(1,1 << -n)

def rounded(x, rc, neg):
    q, r = divmod(x.numerator, x.denominator)
    if rc == 0:
        return q + (2*r > x.denominator or (2*r == x.denominator and q & 1))
    return q + (r != 0 and rc == (1 if neg else 2))

def fp(x, rc=0, pc=3, sign_zero=False):
    neg = x < 0 or (not x and sign_zero)
    x = abs(Fraction(x))
    if not x:
        return int(neg)<<79
    e = x.numerator.bit_length() - x.denominator.bit_length()
    if x < scale(e):
        e -= 1
    e = max(e,-16382)
    bits = {0:24,2:53,3:64}[pc]
    sig = rounded(x * scale(bits-1-e),rc,neg) << (64-bits)
    if sig == 1<<64:
        e += 1
        sig >>= 1
    assert e <= 16383
    return (int(neg)<<79) | ((e+16383 if sig >= 1<<63 else 0)<<64) | sig

def add(op,rc,pc,a,b,c,negzero=False):
    vectors.append((op,rc,pc,fp(a),fp(b),fp(c,rc,pc,negzero)))

for rc in range(4):
    for sign in (1,-1):
        for e in range(-2,65):
            for m in (1<<63, 3<<62, (1<<64)-1, rng.randrange(1<<63,1<<64)):
                a = sign*m*scale(e-63)
                add(6,rc,3,a,0,sign*rounded(abs(a),rc,sign<0),sign<0)
    for pc in (0,2,3):
        for _ in range(60):
            a,b = [rng.choice((-1,1))*rng.randrange(1<<63,1<<64)*scale(rng.randrange(-110,-9)) for j in range(2)]
            for op,x in enumerate((a+b,a-b,a*b,a/b)):
                add(op,rc,pc,a,b,x)
        for m in (1,2,3,257,2**63-1,2**63,2**64-1):
            for den in (2,3,113):
                a = m*scale(-16445)
                add(3,rc,pc,a,den,a/den)
        for e in (-70,-1,0,1,15,40,512):
            add(7,rc,pc,3,e,3*scale(e))
(work/"fp80.txt").write_text("".join(" ".join(f"{n:x}" for n in row)+"\n" for row in vectors))
if "--generate" not in sys.argv:
    run(["iverilog","-g2012","-I",root/"rtl/i8087","-s","tb_fp80_v25","-o","fp80",
         root/"rtl/i8087/i8087_arith.v",root/"sim/tb_fp80_v25.v"],cwd=work,check=True)
    run(["vvp","fp80"],cwd=work,check=True,timeout=120)
