#!/usr/bin/env python3
"""Paso 2: entrada aleatoria y referencia en punto fijo del filtro de canal (41 taps)."""
from pathlib import Path
import shutil
import numpy as np
from scipy.signal import csd, welch
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import argparse

from fir_coeff import read_hex_file, write_hex_file
from check_sim import reference_output

FS, FP, FST = 7.68e6, 2.25e6, 2.75e6
N, AMP, SEED = 65536, 0.48, 1
p = argparse.ArgumentParser()
p.add_argument("--run-dir", type=Path, default=Path("sim_runs/channel_random"))
p.add_argument("--coeff-file", type=Path, default=Path("out/M41_coefficients.dat"))
p.add_argument("--data-bits", type=int, default=16)
p.add_argument("--coeff-bits", type=int, default=16)
a = p.parse_args()
run, coeff = a.run_dir, a.coeff_file

# entrada: ruido blanco uniforme en +/-AMP del fondo de escala
amax = int(AMP * 2**(a.data_bits - 1))
x = np.random.default_rng(SEED).integers(-amax, amax + 1, N)
run.mkdir(parents=True, exist_ok=True)
write_hex_file(run / "input_signal.dat", x, a.data_bits)

# referencia: misma aritmetica que el RTL
c = read_hex_file(coeff, 16)
y = reference_output(x, c, 16, 16, False)
rails = np.count_nonzero((y >= 32767) | (y <= -32768))

# estimacion H1 = Sxy / Sxx (Welch)
kw = dict(fs=FS, window="blackmanharris", nperseg=4096, noverlap=3072, detrend=False)
f, sxx = welch(x.astype(float), **kw)
_, sxy = csd(x.astype(float), y.astype(float), **kw)
H = 20 * np.log10(np.abs(sxy / sxx))

ripple = np.abs(H[f <= FP]).max()
stop = H[f >= FST].max()
print(f"muestras: {N}   semilla: {SEED}   |x| max: {np.abs(x).max()}")
print(f"|y| max: {np.abs(y).max()}   muestras saturadas: {rails}")
print(f"rizado estimado (0-2.25 MHz): {ripple:.3f} dB")
print(f"rechazo estimado (>= 2.75 MHz): {-stop:.2f} dB")

# figura: estimacion frente a la respuesta de los coeficientes
ideal = 20 * np.log10(np.abs(np.fft.rfft(c / 2**15, 4096)))
plt.figure(figsize=(10, 5))
plt.plot(f / 1e6, ideal, label="coeficientes")
plt.plot(f / 1e6, H, "--", label="ruido aleatorio (H1)")
plt.axhline(-60, color="k", lw=0.8)
plt.xlabel("Frecuencia (MHz)"); plt.ylabel("Magnitud (dB)")
plt.ylim(-90, 5); plt.grid(True); plt.legend(); plt.tight_layout()
plt.savefig(run / "respuesta_ruido.png", dpi=120)
