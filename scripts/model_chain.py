#!/usr/bin/env python3
"""Fixed-point model of the x16 chain: channel filter + 4 halfbands (16 bits).

Same arithmetic as the RTL (check_sim.reference_output).
Run from the repository root, after design_halfbands.py.
"""
from pathlib import Path
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from scipy.signal import csd, welch

from check_sim import reference_output

FS0, FP, FST = 7.68e6, 2.25e6, 2.75e6
L, BITS, SEED = 16, 16, 1
FULL = 2**(BITS - 1)


def codes(name):
    return np.round(np.loadtxt(Path("data") / name) * 2**15).astype(np.int64)


COEFFS = [codes("channel_M41.txt")] + [codes(f"halfband{k}_M{n}.txt")
                                       for k, n in enumerate((19, 11, 7, 7), start=1)]
NAMES = ["chan", "HB1", "HB2", "HB3", "HB4"]


def chain_fixed(x):
    """Fixed-point output of every stage."""
    out = [reference_output(x, COEFFS[0], BITS, BITS, False)]
    for c in COEFFS[1:]:
        out.append(reference_output(np.repeat(out[-1], 2), c, BITS, BITS, True))
    return out


def chain_float(x):
    """Same coefficients and latencies, without rounding or saturation."""
    def stage(u, c, latency, gain):
        y = np.zeros(u.size)
        y[latency:] = gain * np.convolve(u, c / 2**15)[: u.size - latency]
        return y
    y = stage(x.astype(float), COEFFS[0], 1, 1)
    for c in COEFFS[1:]:
        up = np.zeros(2 * y.size)
        up[::2] = y
        y = stage(up, c, 2, 2)
    return y


def rails(y):
    return int(np.count_nonzero((y >= FULL - 1) | (y <= -FULL)))


def dbfs_rms(e):
    return 20 * np.log10(np.sqrt(np.mean(e**2)) / FULL)


def ofdm(nsym, rng):
    """LTE-like 5 MHz: 512-point FFT, 300 carriers of 15 kHz, 64QAM, CP 36. Peak = 1."""
    k = np.r_[-150:0, 1:151] % 512
    levels = np.arange(-7, 8, 2)
    sym = []
    for _ in range(nsym):
        X = np.zeros(512, complex)
        X[k] = rng.choice(levels, 300) + 1j * rng.choice(levels, 300)
        s = np.fft.ifft(X)
        sym.append(np.r_[s[-36:], s])
    s = np.concatenate(sym)
    return s / max(np.abs(s.real).max(), np.abs(s.imag).max())


rng = np.random.default_rng(SEED)

# 1. Response with white noise (+/-0.48)
amax = int(0.48 * FULL)
x = rng.integers(-amax, amax + 1, 65536)
y = chain_fixed(x)
up = np.zeros(x.size * L)
up[::L] = x
kw = dict(fs=FS0 * L, window="blackmanharris", nperseg=65536, noverlap=49152, detrend=False)
f, sxx = welch(up, **kw)
_, sxy = csd(up, y[-1].astype(float), **kw)
H = 20 * np.log10(np.abs(sxy / sxx) / L)
rip, rej = np.abs(H[f <= FP]).max(), -H[f >= FST].max()
print("1. white noise, peak 0.48")
print(f"   ripple {rip:.3f} dB   rejection {rej:.2f} dB   saturated {sum(map(rails, y))}")

# 2. Rounding error and saturation with OFDM (I and Q)
s = ofdm(120, rng)
print("\n2. OFDM: saturated samples and rounding error")
print("   input peak     " + "".join(f"{n:>7s}" for n in NAMES) + "   rms error(dBFS)")
for peak in (0.48, 0.7, 0.85, 1.0):
    tot, err = np.zeros(5, int), []
    for comp in (s.real, s.imag):
        x = np.round(comp * peak * (FULL - 1)).astype(np.int64)
        y = chain_fixed(x)
        tot += [rails(v) for v in y]
        err.append(y[-1] - chain_float(x))
    print(f"   {peak:12.2f}   " + "".join(f"{v:7d}" for v in tot)
          + f"   {dbfs_rms(np.concatenate(err)):10.1f}")
    if peak == 0.48:
        ref_ok = tot.sum() == 0
        level = dbfs_rms(x.astype(float))
print(f"   input rms level with peak 0.48: {level:.1f} dBFS")

# 3. Worst case: sum of |h| from the input to every stage
print("\n3. worst case (any signal)")
h = COEFFS[0] / 2**15
safe = 1.0
for i, name in enumerate(NAMES):
    if i:
        up = np.zeros(2 * h.size - 1)
        up[::2] = h
        h = np.convolve(up, 2 * COEFFS[i] / 2**15)
    gain = max(np.abs(h[p::2**i]).sum() for p in range(2**i))
    safe = min(safe, 1 / gain)
    print(f"   {name:6s} maximum gain {gain:.3f}")
print(f"   input peak guaranteed not to saturate: {safe:.3f} "
      f"({20 * np.log10(safe):.1f} dBFS)")

# 4. whole chain figure (uses the response measured in step 1)
h = COEFFS[0] / 2**15
for c in COEFFS[1:]:
    up = np.zeros(2 * h.size - 1)
    up[::2] = h
    h = np.convolve(up, c / 2**15)          # unity DC gain along the chain
Hq = 20 * np.log10(np.abs(np.fft.rfft(h, 1 << 17)) + 1e-12)
fq = np.fft.rfftfreq(1 << 17, 1 / (FS0 * L))
fig, (a1, a2) = plt.subplots(2, 1, figsize=(10, 7))
for ax in (a1, a2):
    ax.plot(fq / 1e6, Hq, lw=0.9, label="Q1.15 coefficients")
    ax.plot(f / 1e6, H, "--", lw=0.8, label="fixed-point model, random noise")
    ax.set_ylabel("Magnitude (dB)")
    ax.grid(alpha=0.3)
a1.hlines(-60, FST / 1e6, FS0 * L / 2e6, colors="k", linestyles=":", label="-60 dB mask")
a1.set(xlim=(0, FS0 * L / 2e6), ylim=(-100, 5),
       title="x16 chain: 7.68 to 122.88 MS/s")
a1.legend(loc="upper right")
a2.set(xlim=(0, FP / 1e6), ylim=(-0.2, 0.2), title="Passband detail",
       xlabel="Frequency (MHz)")
fig.tight_layout()
fig.savefig(Path("docs") / "figures" / "chain_response.png", dpi=120)

print("\nPASS" if rip < 0.2 and rej >= 60 and ref_ok else "\nFAIL")
