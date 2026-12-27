#!/usr/bin/env python3
"""LTE-like 5 MHz channel filter: equiripple, 41 taps, 7,68 MS/s, Q1.15."""
from pathlib import Path
import numpy as np
from scipy.signal import remez, freqz

FS, FP, FST, NTAPS = 7.68e6, 2.25e6, 2.75e6, 41

h = remez(NTAPS, [0, FP, FST, FS / 2], [1, 0], weight=[1, 10], fs=FS)
h /= h.sum()                              # unity DC gain
codes = np.round(h * 2**15).astype(int)   # same quantization as fir_coeff.py
hq = codes / 2**15

def mag_db(f):
    return 20 * np.log10(np.abs(freqz(hq, worN=f, fs=FS)[1]))

ripple = np.abs(mag_db(np.linspace(0, FP, 20000))).max()
stop = mag_db(np.linspace(FST, FS / 2, 20000)).max()
print(f"peak ripple (0-{FP/1e6} MHz): {ripple:.3f} dB")
print(f"minimum rejection (>= {FST/1e6} MHz): {-stop:.2f} dB")
print(f"DC gain: {hq.sum():.6f}   sum |h|: {np.abs(hq).sum():.4f}")
print(f"symmetric coefficients: {np.array_equal(codes, codes[::-1])}")

out = Path("data")
out.mkdir(exist_ok=True)
np.savetxt(out / "channel_M41.txt", hq, fmt="%.15f")
