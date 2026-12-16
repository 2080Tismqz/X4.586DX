"""Assemble build/BOOT_v20.bin and build/fsbl_v20.elf using gen_boot_image_v23 + gen_qspi_flasher."""
from pathlib import Path
import shutil
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "sw"))
import gen_boot_image_v23 as loader
import gen_qspi_flasher as flash

build = ROOT / "build"
loader.PS7_TCL = build / "ps7_init_v20.tcl"
loader.BIT_FILE = build / "X4.586DX-mizar-z7-v2.0.bit"
loader.BUILD = build
if not loader.BIT_FILE.exists():
    raise SystemExit("Missing routed bitstream")

loader.main(version="v20")
image = (build / "BOOT_v20.bin").read_bytes()
if len(image) != 4111104 or bytes.fromhex("665599aa") not in image[65536:65600]:
    raise SystemExit(f"Unexpected bitstream header or image size: {len(image)}")
print(f"Verified BOOT_v20.bin ({len(image)} bytes, PCAP sync 665599aa @ 0x10000)")

flash.BUILD = build
flash.build_flasher()
folder = build / "qspi_chunks_v20"
if folder.exists():
    shutil.rmtree(folder)
folder.mkdir(parents=True)
for i in range(63):
    (folder / f"sec_{i:03d}.bin").write_bytes(image[i * 65536 : (i + 1) * 65536].ljust(65536, b"\xff"))
print(f"Split into 63 x 64 KB QSPI sectors in {folder}")
