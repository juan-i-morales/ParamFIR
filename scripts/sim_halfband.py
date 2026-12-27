#!/usr/bin/env python3
"""Bit-exact test of halfband_x2 for the 4 stages (xsim or Icarus).

Run from the repository root: python scripts/sim_halfband.py [--sim iverilog]
"""
import argparse
import shutil
import subprocess
from pathlib import Path
import numpy as np

from check_sim import reference_output

STAGES = [(1, 19, 8), (2, 11, 4), (3, 7, 2), (4, 7, 1)]   # stage, taps, clocks per output
NDATA, SEED = 3000, 2
ROOT = Path(__file__).resolve().parent.parent


def write_hex(path, values):
    path.write_text("".join(f"{int(v) & 0xFFFF:04x}\n" for v in values))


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
failures = 0

for stage, ntaps, div in STAGES:
    rd = ROOT / "sim_runs" / f"halfband{stage}"
    shutil.rmtree(rd, ignore_errors=True)
    rd.mkdir(parents=True)
    h = np.round(np.loadtxt(ROOT / "data" / f"halfband{stage}_M{ntaps}.txt") * 2**15)
    h = h.astype(np.int64)
    # full-scale noise, so that saturation is also exercised
    x = np.random.default_rng(SEED).integers(-32768, 32768, NDATA)
    write_hex(rd / "coeff.dat", h)
    write_hex(rd / "input_signal.dat", x)
    (rd / "hb_cfg.vh").write_text(f"parameter NCoeff = {ntaps};\n"
                                  f"parameter Div    = {div};\n"
                                  f"parameter NData  = {NDATA};\n")
    for f in ("rtl/halfband_x2.v", "tb/halfband_x2_tb.v"):
        shutil.copy(ROOT / f, rd)
    src = ["halfband_x2.v", "halfband_x2_tb.v"]
    if sim == "xsim":
        run(["xvlog", *src], rd)
        run(["xelab", "halfband_x2_tb", "-s", "tb_sim"], rd)
        log = run(["xsim", "tb_sim", "-R"], rd)
    else:
        run(["iverilog", "-g2012", "-o", "sim.vvp", *src], rd)
        log = run(["vvp", "sim.vvp"], rd)
    if f"CFG: NCoeff={ntaps} Div={div} NData={NDATA}" not in log:
        raise SystemExit(log[-2000:])

    # model: same function that checks firx2_param, without its latency offset
    up = np.repeat(np.r_[x, np.zeros(2, int)], 2)
    ref = reference_output(up, h, 16, 16, True)[2:]
    lat = 2 * ((ntaps + 1) // 4) + 9     # ce_out periods, counting the capture edge
    exp = np.r_[np.zeros(lat - 1, int), ref][: 2 * NDATA]
    got = np.array((rd / "out.txt").read_text().split(), dtype=np.int64)
    bad = np.count_nonzero(got != exp) if got.size == exp.size else -1
    rails = np.count_nonzero((exp == 32767) | (exp == -32768))
    failures += bad != 0
    print(f"HB{stage}: {'PASS' if bad == 0 else 'FAIL'}  {got.size} samples, "
          f"{bad} mismatches, latency {lat}, {rails} saturated")

raise SystemExit(int(failures > 0))
