from pathlib import Path
import subprocess as sp
import os
root=Path(__file__).resolve().parents[2]
os.chdir(root)
work=Path("build/lockstep")
work.mkdir(exist_ok=True,parents=True)
tb=Path("sim/tb_i486_soc.v").read_text().split("// AXI4-Lite helper tasks")[0]
tb=tb.replace('#20 clk = ~clk;     // 25 MHz SoC clock','#6.25 clk = ~clk;')
(work/"tb.sv").write_text(tb+Path("sim/lockstep/probe.sv").read_text())
files=[str(f) for d in ["ao486","ao486/pipeline","ao486/memory","ao486_common","i8087","periph","video"] for f in sorted((Path("rtl")/d).glob("*.v"))]
sp.run(["verilator","--binary","--timing","-j","3","-Wno-fatal","-DSIMULATION","-DP5_TEST","-Irtl/ao486","-Irtl/i8087",
    "--Mdir",str(work/"obj"),"--top-module","tb_i486_soc",*files,"rtl/soc/l2_cache_axi.v","rtl/soc/i486_soc_axi.v",str(work/"tb.sv")],check=True)
