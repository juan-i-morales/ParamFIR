#!/usr/bin/env python3
"""Prueba bit a bit de halfband_x2 para las 4 etapas (xsim o Icarus).

Ejecutar desde la raiz del repo: python scripts/sim_halfband.py [--sim iverilog]
"""
import argparse
import shutil
import subprocess
from pathlib import Path
import numpy as np

from check_sim import reference_output

STAGES = [(1, 19, 8), (2, 11, 4), (3, 7, 2), (4, 7, 1)]   # etapa, taps, clk/salida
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

for stage, ntaps, div in STAGES:
    rd = ROOT / "sim_runs" / f"halfband{stage}"
    shutil.rmtree(rd, ignore_errors=True)
    rd.mkdir(parents=True)
    h = np.round(np.loadtxt(ROOT / "data" / f"halfband{stage}_M{ntaps}.txt") * 2**15)
    h = h.astype(np.int64)
    # ruido a fondo de escala, para ejercitar tambien la saturacion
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

    # modelo: misma funcion que verifica firx2_param, sin sus 2 ciclos de latencia
    up = np.repeat(np.r_[x, np.zeros(2, int)], 2)
    ref = reference_output(up, h, 16, 16, True)[2:]
    lat = 2 * ((ntaps + 1) // 4) + 8
    exp = np.r_[np.zeros(lat, int), ref][: 2 * NDATA]
    got = np.array((rd / "out.txt").read_text().split(), dtype=np.int64)
    bad = np.count_nonzero(got != exp) if got.size == exp.size else -1
    rails = np.count_nonzero((exp == 32767) | (exp == -32768))
    failures += bad != 0
    print(f"HB{stage}: {'PASS' if bad == 0 else 'FAIL'}  {got.size} muestras, "
          f"{bad} distintas, latencia {lat}, {rails} saturadas")

raise SystemExit(failures > 0)
