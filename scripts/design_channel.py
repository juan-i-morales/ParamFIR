#!/usr/bin/env python3
"""Filtro de canal LTE 5 MHz: equiripple, 41 taps, 7,68 MS/s, Q1.15."""
from pathlib import Path
import numpy as np
from scipy.signal import remez, freqz

FS, FP, FST, NTAPS = 7.68e6, 2.25e6, 2.75e6, 41

h = remez(NTAPS, [0, FP, FST, FS / 2], [1, 0], weight=[1, 10], fs=FS)
h /= h.sum()                              # ganancia DC unitaria
codes = np.round(h * 2**15).astype(int)   # misma cuantizacion que fir_coeff.py
hq = codes / 2**15

def mag_db(f):
    return 20 * np.log10(np.abs(freqz(hq, worN=f, fs=FS)[1]))

ripple = np.abs(mag_db(np.linspace(0, FP, 20000))).max()
stop = mag_db(np.linspace(FST, FS / 2, 20000)).max()
print(f"rizado de pico (0-{FP/1e6} MHz): {ripple:.3f} dB")
print(f"rechazo minimo (>= {FST/1e6} MHz): {-stop:.2f} dB")
print(f"ganancia DC: {hq.sum():.6f}   suma |h|: {np.abs(hq).sum():.4f}")
print(f"coeficientes simetricos: {np.array_equal(codes, codes[::-1])}")

out = Path("data")
out.mkdir(exist_ok=True)
np.savetxt(out / "channel_M41.txt", hq, fmt="%.15f")
