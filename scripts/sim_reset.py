#!/usr/bin/env python3
"""Reset test with data in flight (xsim or Icarus).

Run from the repository root: python scripts/sim_reset.py [--sim iverilog]
"""
import argparse
import shutil
import subprocess
from pathlib import Path
import numpy as np

ROOT = Path(__file__).resolve().parent.parent
FILES = [("channel_M41", "ch"), ("halfband1_M19", "hb1"), ("halfband2_M11", "hb2"),
         ("halfband3_M7", "hb3"), ("halfband4_M7", "hb4")]
RTL = ["chain_x16.v", "fir_sym.v", "halfband_x2.v"]


def run(cmd, cwd):
    exe = shutil.which(cmd[0])
    if exe is None:
        raise SystemExit(f"{cmd[0]} not found in PATH")
    r = subprocess.run([exe, *cmd[1:]], cwd=cwd, capture_output=True, text=True)
    if r.returncode:
        raise SystemExit(r.stdout[-2000:] + r.stderr[-2000:])
    return r.stdout


p = argparse.ArgumentParser()
p.add_argument("--sim", choices=("xsim", "iverilog"), default="xsim")
sim = p.parse_args().sim

rd = ROOT / "sim_runs" / "reset"
shutil.rmtree(rd, ignore_errors=True)
rd.mkdir(parents=True)

for name, tag in FILES:
    h = np.round(np.loadtxt(ROOT / "data" / f"{name}.txt") * 2**15).astype(np.int64)
    (rd / f"coeff_{tag}.dat").write_text("".join(f"{int(v) & 0xFFFF:04x}\n" for v in h))
for f in RTL:
    shutil.copy(ROOT / "rtl" / f, rd)
shutil.copy(ROOT / "tb" / "reset_tb.v", rd)

src = [*RTL, "reset_tb.v"]
if sim == "xsim":
    run(["xvlog", *src], rd)
    run(["xelab", "reset_tb", "-s", "tb_sim"], rd)
    log = run(["xsim", "tb_sim", "-R"], rd)
else:
    run(["iverilog", "-g2012", "-o", "sim.vvp", *src], rd)
    log = run(["vvp", "sim.vvp"], rd)

start = log.find("trials=")
print(log[start:] if start >= 0 else log[-2000:])
raise SystemExit("RESET: PASS" not in log)
