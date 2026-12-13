"""Mutation checks: ensure a passing trace actually constrains each channel."""
from check import compare
from pathlib import Path
import os
os.chdir(Path(__file__).resolve().parents[2]/"build/lockstep")
rom=Path("p5.bin").read_bytes()
trace=Path("p5.trace").read_text().splitlines()
for kind,field,label,nth in [
    ("R",2,"start",1),("R",4,"next EIP",1),("R",8,"eax",1),("R",16,"EFLAGS",1),
    ("M",2,"writes",1),("M",3,"writes",1),("M",4,"invalid write enable",1),
    ("X",2,"faults",1),("X",3,"faults",1),
    ("F",2,"SW",2),("F",3,"CW",2),("F",4,"TW",2),("F",5,"ST0",2)]:
    lines=trace.copy()
    i=[i for i,s in enumerate(lines) if s.startswith(kind+" ")][nth-1]
    t=lines[i].split()
    t[field]=f"{int(t[field],16)^1:x}"
    lines[i]=" ".join(t)
    try:
        compare(rom,"\n".join(lines))
    except (RuntimeError,ValueError) as ex:
        if label not in str(ex): raise
        print("DETECTED",kind,field,label)
    else:
        raise RuntimeError(f"missed {kind} field {field}")
# AF after XOR is undefined. A difference here must not trigger a mismatch.
lines=trace.copy()
i=next(i for i,s in enumerate(lines) if s.startswith("R ") and s.split()[5]=="c031")
t=lines[i].split()
t[16]=f"{int(t[16],16)^0x10:x}"
lines[i]=" ".join(t)
compare(rom,"\n".join(lines))
print("IGNORED undefined AF after XOR")
