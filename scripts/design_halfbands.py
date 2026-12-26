#!/usr/bin/env python3
"""Interpolador x16: diseno de las 4 halfbands y respuesta de la cadena completa.

Lee data/channel_M41.txt (design_channel.py). Ejecutar desde la raiz del repo.
"""
from pathlib import Path
import numpy as np
from scipy.signal import remez, freqz

FS0, FP, FST = 7.68e6, 2.25e6, 2.75e6      # entrada, banda de paso y de rechazo
ATT, RIPPLE = 60.0, 0.2                   # rechazo (dB), rizado (dB)
TAPS = [19, 11, 7, 7]                     # N = 4k+3
# borde de paso de diseno: HB1 mas ancho para cubrir la transicion del canal
EDGE = [2.45e6, FP, FP, FP]
NSTAGES = len(TAPS)


def halfband(ntaps, fs_out, edge):
    """Halfband equiripple (ganancia DC 1) a partir de un filtro de (N+1)/2 taps."""
    g = remez((ntaps + 1) // 2, [0, 2 * edge / fs_out], [1], fs=1)
    h = np.zeros(ntaps)
    h[::2] = g / 2
    h[ntaps // 2] = 0.5
    return h


def quantize(h):
    """Q1.15 con centro = 0.5 y suma de la otra rama = 0.5 (DC igual en ambas fases)."""
    side = np.round(h[::2] * 2**15).astype(int)
    half = side[: side.size // 2]
    half[np.argmax(np.abs(half))] += 2**13 - half.sum()
    codes = np.zeros(h.size, dtype=int)
    codes[::2] = np.concatenate([half, half[::-1]])
    codes[h.size // 2] = 2**14
    return codes / 2**15


def mag(h, f, fs):
    return np.abs(freqz(h, worN=f, fs=fs)[1])


def db(x):
    return 20 * np.log10(np.maximum(x, 1e-12))


def cascade(stages, f):
    """Respuesta (ganancia DC 1) del filtro de canal y las halfbands."""
    m = mag(stages[0], f, FS0)
    for k, h in enumerate(stages[1:], start=1):
        m = m * mag(h, f, FS0 * 2**k)
    return db(m)


ch = np.loadtxt("data/channel_M41.txt")
fs_end = FS0 * 2**NSTAGES
fpass = np.linspace(0, FP, 4001)
fstop = np.linspace(FST, fs_end / 2, 200001)

ideal, quant = [ch], [ch]
print("etapa  fs_out(MS/s)  taps  mult  borde(MHz)")
for k, (ntaps, edge) in enumerate(zip(TAPS, EDGE), start=1):
    fs_out = FS0 * 2**k
    h = halfband(ntaps, fs_out, edge)
    ideal.append(h)
    quant.append(quantize(h))
    print(f"HB{k}  {fs_out/1e6:12.2f}  {ntaps:4d}  {(ntaps+1)//4:4d}  {edge/1e6:10.2f}")

print("\ncadena completa     rizado(dB)  rechazo(dB)  f peor(MHz)")
ok = True
for name, st in (("coma flotante", ideal), ("Q1.15", quant)):
    rip = np.abs(cascade(st, fpass)).max()
    stop = cascade(st, fstop)
    i = stop.argmax()
    print(f"{name:18s}  {rip:10.3f}  {-stop[i]:11.2f}  {fstop[i]/1e6:11.3f}")
    ok = ok and rip < RIPPLE and -stop[i] >= ATT
print("PASS" if ok else "FAIL")

out = Path("data")
for k, h in enumerate(quant[1:], start=1):
    np.savetxt(out / f"halfband{k}_M{h.size}.txt", h, fmt="%.15f")
    print(f"HB{k} Q1.15:", " ".join(str(c) for c in np.round(h * 2**15).astype(int)))
