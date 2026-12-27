#!/usr/bin/env python3
"""Bit-exact test of chain_x16 (xsim or Icarus).

Run from the repository root: python scripts/sim_chain.py [--sim iverilog]
"""
import argparse
import shutil
import subprocess
from pathlib import Path
import numpy as np

from check_sim import reference_output

NDATA, SEED = 3000, 3
ROOT = Path(__file__).resolve().parent.parent
FILES = [("channel_M41", "ch"), ("halfband1_M19", "hb1"), ("halfband2_M11", "hb2"),
         ("halfband3_M7", "hb3"), ("halfband4_M7", "hb4")]
RTL = ["chain_x16.v", "fir_sym.v", "halfband_x2.v"]
LATENCY = 651                          # clocks, counting the capture edge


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

rd = ROOT / "sim_runs" / "chain_x16"
shutil.rmtree(rd, ignore_errors=True)
rd.mkdir(parents=True)

coeffs = []
for name, tag in FILES:
    h = np.round(np.loadtxt(ROOT / "data" / f"{name}.txt") * 2**15).astype(np.int64)
    coeffs.append(h)
    write_hex(rd / f"coeff_{tag}.dat", h)

# full-scale noise, so that saturation is also exercised
x = np.random.default_rng(SEED).integers(-32768, 32768, NDATA)
write_hex(rd / "input_signal.dat", x)
(rd / "ch_cfg.vh").write_text(f"parameter NData = {NDATA};\n")
for f in RTL:
    shutil.copy(ROOT / "rtl" / f, rd)
shutil.copy(ROOT / "tb" / "chain_x16_tb.v", rd)

src = [*RTL, "chain_x16_tb.v"]
if sim == "xsim":
    run(["xvlog", *src], rd)
    run(["xelab", "chain_x16_tb", "-s", "tb_sim"], rd)
    log = run(["xsim", "tb_sim", "-R"], rd)
else:
    run(["iverilog", "-g2012", "-o", "sim.vvp", *src], rd)
    log = run(["vvp", "sim.vvp"], rd)
if f"CFG: NData={NDATA}" not in log:
    raise SystemExit(log[-2000:])

# model: same arithmetic as model_chain.py, without the reference_output latencies
y = reference_output(np.r_[x, 0], coeffs[0], 16, 16, False)[1:]
rails = [np.count_nonzero((y == 32767) | (y == -32768))]
for h in coeffs[1:]:
    y = reference_output(np.repeat(np.r_[y, 0], 2), h, 16, 16, True)[2:]
    rails.append(np.count_nonzero((y == 32767) | (y == -32768)))

exp = np.r_[np.zeros(LATENCY - 1, int), y][: 16 * NDATA]
got = np.array((rd / "out.txt").read_text().split(), dtype=np.int64)
bad = np.count_nonzero(got != exp) if got.size == exp.size else -1
print(f"chain_x16: {'PASS' if bad == 0 else 'FAIL'}  {got.size} samples, "
      f"{bad} mismatches, latency {LATENCY}")
print("saturated per stage (channel, HB1..HB4):", *rails)
raise SystemExit(int(bad != 0))
