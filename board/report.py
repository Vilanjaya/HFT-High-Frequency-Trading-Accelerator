"""Prints the size and speed of the last build."""
import re
import sys
from pathlib import Path

folder = Path(__file__).resolve().parent.parent / "impl/pnr"
usage = (folder / "market_data.rpt.txt").read_text()
timing = (folder / "market_data.tr").read_text()
for name in ("Logic", "Register", "BSRAM", "DSP"):
    print(re.search(rf"^  {name} .*", usage, re.M)[0].strip())
fine = True
for clock, wanted, reached in re.findall(r"(clk_\w+)\s+([\d.]+)\(MHz\)\s+([\d.]+)\(MHz\)", timing):
    fine &= float(reached) >= float(wanted)
    print(f"{clock:10} needs {float(wanted):.1f} MHz, reaches {float(reached):.1f} MHz")
print("Fast enough" if fine else "TOO SLOW")
sys.exit(not fine)
