"""Compare x87 instruction results with the archived RTL, independently of latency."""
from pathlib import Path
from random import Random
from subprocess import run
from zipfile import ZipFile
import sys

root=Path(__file__).resolve().parents[1]
work=root/"build/v25/compare"
work.mkdir(parents=True,exist_ok=True)
old=work/"old"
old.mkdir(exist_ok=True)
with ZipFile(root/"releases/v2.4.1/src_v2.4.1.zip") as baseline:
    for n in baseline.namelist():
        if n.startswith("rtl/i8087/") and n.endswith((".v",".vh")):
            (old/Path(n).name).write_bytes(baseline.read(n))

rng=Random(241)
with (work/"trans.txt").open("w") as f:
    for op in (0xf2,0xf3,0xf0,0xf1,0xf9,0xfb,0xfe,0xff):
        for i in range(80):
            def operand(e,negative):
                return (negative<<79) | ((16383+e)<<64) | (1<<63) | rng.getrandbits(63)
            e=rng.randrange(-64,63) if op in (0xf2,0xf3,0xf1,0xfb,0xfe,0xff) else rng.randrange(-63,-2)
            a=operand(e, rng.randrange(2) if op != 0xf1 else 0)
            b=operand(rng.randrange(-50,51),rng.randrange(2))
            f.write(f"{op:x} {a:x} {b:x}\n")

prefix=(root/'sim/tb_i8087.v').read_text().split('    // 1. FINIT')[0]
prefix=prefix.replace("integer errs", "integer fd, vec; reg [79:0] x,y; reg [7:0] operation;\ninteger errs")
(work/'compare.v').write_text(prefix+"""
    fd=$fopen("trans.txt","r");
    while (!$feof(fd)) begin
        vec=$fscanf(fd,"%h %h %h\\n",operation,x,y);
        if (vec!=3) $fatal(1);
        exec_fpu(3,8'he3,0,0);
        for(k=0;k<10;k=k+1) begin
            mem[k]=y[8*k+:8];
            mem[k+16]=x[8*k+:8];
        end
        exec_fpu(3,8'h2e,0,1);
        exec_fpu(3,8'h2e,16,1);
        exec_fpu(1,operation,0,0);
        $display("R %h %h %h %h",operation,dbg_st0,dbg_sw,dbg_tw);
        if (operation == 8'hf2 || operation == 8'hfb) begin
            exec_fpu(5,8'hd8,0,0);
            $display("P %h %h %h %h",operation,dbg_st0,dbg_sw,dbg_tw);
        end
    end
    $finish;
end
initial begin #30000000; $fatal(1,"timeout"); end
endmodule
""")

def simulate(src, name):
    run(["iverilog","-g2012","-I",src,"-s","tb_i8087","-o",name,*sorted(src.glob("*.v")),"compare.v"],check=True,cwd=work)
    with (work/(name+".log")).open("w") as f:
        run(["vvp",name],stdout=f,check=True,timeout=120,cwd=work)
    values=[l for l in (work/(name+".log")).read_text().splitlines() if l.startswith(("R ","P "))]
    assert len(values)==800 and all('x' not in l and 'z' not in l for l in values)
    return values

orig=simulate(old,"baseline")
cur=simulate(Path(sys.argv[1]).resolve() if len(sys.argv)>1 else root/"rtl/i8087","candidate")
mismatches=[(i,x,y) for i,(x,y) in enumerate(zip(orig,cur)) if x!=y]
print(f"640 inputs, 800 x87 results, {len(mismatches)} differences")
for row in mismatches[:10]:
    print(*row)
sys.exit(bool(mismatches))
