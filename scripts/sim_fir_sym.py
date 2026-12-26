#!/usr/bin/env python3
"""Prueba bit a bit de fir_sym con el filtro de canal (xsim o Icarus).

Ejecutar desde la raiz del repo: python scripts/sim_fir_sym.py [--sim iverilog]
"""
import argparse
import shutil
import subprocess
from pathlib import Path
import numpy as np

from check_sim import reference_output

NDATA, SEED = 3000, 2
ROOT = Path(__file__).resolve().parent.parent


def write_hex(path, values):
    path.write_text("".join(f"{int(v) & 0xFFFF:04x}\n" for v in values))


def run(cmd, cwd):
    exe = shutil.which(cmd[0])
    if exe is None:
        raise SystemExit(f"no se encuentra {cmd[0]} en el PATH")
    r = subprocess.run([exe, *cmd[1:]], cwd=cwd, capture_output=True, text=True)
    if r.returncode:
        raise SystemExit(r.stdout[-2000:] + r.stderr[-2000:])
    return r.stdout


p = argparse.ArgumentParser()
p.add_argument("--sim", choices=("xsim", "iverilog"), default="xsim")
sim = p.parse_args().sim
failures = 0

h = np.round(np.loadtxt(ROOT / "data" / "channel_M41.txt") * 2**15).astype(np.int64)
x = np.random.default_rng(SEED).integers(-32768, 32768, NDATA)

for div in (16, 1):                       # clocks por muestra
    rd = ROOT / "sim_runs" / f"fir_sym_div{div}"
    shutil.rmtree(rd, ignore_errors=True)
    rd.mkdir(parents=True)
    write_hex(rd / "coeff.dat", h)
    write_hex(rd / "input_signal.dat", x)
    (rd / "fs_cfg.vh").write_text(f"parameter NCoeff = {h.size};\n"
                                  f"parameter Div    = {div};\n"
                                  f"parameter NData  = {NDATA};\n")
    for f in ("rtl/fir_sym.v", "tb/fir_sym_tb.v"):
        shutil.copy(ROOT / f, rd)
    src = ["fir_sym.v", "fir_sym_tb.v"]
    if sim == "xsim":
        run(["xvlog", *src], rd)
        run(["xelab", "fir_sym_tb", "-s", "tb_sim"], rd)
        log = run(["xsim", "tb_sim", "-R"], rd)
    else:
        run(["iverilog", "-g2012", "-o", "sim.vvp", *src], rd)
        log = run(["vvp", "sim.vvp"], rd)
    if f"CFG: NCoeff={h.size} Div={div} NData={NDATA}" not in log:
        raise SystemExit(log[-2000:])

    ref = reference_output(np.r_[x, 0], h, 16, 16, False)[1:]   # sin latencia
    lat = (h.size - 1) // 2 + 4
    exp = np.r_[np.zeros(lat, int), ref][:NDATA]
    got = np.array((rd / "out.txt").read_text().split(), dtype=np.int64)
    bad = np.count_nonzero(got != exp) if got.size == exp.size else -1
    rails = np.count_nonzero((exp == 32767) | (exp == -32768))
    failures += bad != 0
    print(f"fir_sym div={div}: {'PASS' if bad == 0 else 'FAIL'}  {got.size} muestras, "
          f"{bad} distintas, latencia {lat}, {rails} saturadas")

raise SystemExit(failures > 0)
