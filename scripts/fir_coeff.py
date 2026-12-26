#!/usr/bin/env python3
"""
Parameterized FIR low-pass filter: coefficient generator and test-vector tool.

Author: Juan Ignacio Morales
Year:   2026

Generates (or loads) the coefficients of a linear-phase FIR low-pass filter,
quantizes them to signed fixed point (two's complement) and writes the files
read by the Verilog design and its testbench. By default both files go to
./out/ (relative to the current directory):

    out/M<taps>_coefficients.dat    one hex word per line
    out/input_signal.dat            two-tone test signal

With --project-root <dir> the files are written to the layout used by
run_fir.tcl instead:

    <dir>/ParamFIR.srcs/data_1/M<taps>_coefficients.dat
    <dir>/ParamFIR.srcs/sim_1/data/input_signal.dat

Two coefficient sources are supported:

* Window method (default): windowed-sinc design with a Hamming window,
  normalized to unity DC gain.
* External file (--coeff-file): floating-point coefficients, one per line,
  for example exported from MATLAB.

Examples
--------
    # 14-tap filter with a cutoff of f_clk/25 (defaults)
    python fir_coeff.py

    # 31-tap, 12-bit filter with a 1 MHz cutoff, no plots
    python fir_coeff.py --taps 31 --nbits 12 --f-cut 1e6 --plots none

    # Quantize coefficients exported from MATLAB
    python fir_coeff.py --coeff-file data/Matlab_coeff.txt --f2 10e6

    # Save the figures as PNG files (out/figures) instead of opening windows
    python fir_coeff.py --plots save
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

import numpy as np

# Default output directory (relative to the current working directory).
DEFAULT_OUT_DIR = Path("out")

# Layout used when --project-root is given (consumed by run_fir.tcl).
COEFF_DIR = Path("ParamFIR.srcs") / "data_1"
SIGNAL_DIR = Path("ParamFIR.srcs") / "sim_1" / "data"

# Number of samples used for the spectral analysis of the test signal.
N_ANALYSIS = 2**14


# --------------------------------------------------------------------------
# Filter design and quantization
# --------------------------------------------------------------------------
def design_lowpass(n_taps: int, f_cut: float, f_clk: float) -> np.ndarray:
    """Windowed-sinc low-pass design (Hamming window), unity DC gain."""
    n = np.arange(n_taps)
    h = np.sinc(2.0 * f_cut / f_clk * (n - (n_taps - 1) / 2.0))
    h *= np.hamming(n_taps)
    return h / h.sum()


def load_coefficients(path: Path) -> np.ndarray:
    """Read floating-point coefficients, one per line."""
    h = np.loadtxt(path, dtype=float, ndmin=1)
    if h.size < 3:
        raise ValueError(f"{path}: at least 3 coefficients are required")
    return h


def quantize(h: np.ndarray, n_bits: int) -> tuple[np.ndarray, int, int]:
    """Quantize to signed n_bits integers (Q1.n_bits-1).

    Returns the integer codes, the scale factor and the number of coefficients
    that had to be clipped to fit the representable range.
    """
    scale = 2 ** (n_bits - 1)
    codes = np.round(h * scale).astype(np.int64)
    lo, hi = -scale, scale - 1
    n_clipped = int(np.count_nonzero((codes < lo) | (codes > hi)))
    return np.clip(codes, lo, hi), scale, n_clipped


# --------------------------------------------------------------------------
# Two's complement and hex file helpers
# --------------------------------------------------------------------------
def hex_width(n_bits: int) -> int:
    """Number of hex digits needed to represent n_bits."""
    return (n_bits + 3) // 4


def to_twos_complement(codes: np.ndarray, n_bits: int) -> np.ndarray:
    """Map signed integers to their unsigned n_bits two's-complement words."""
    return np.asarray(codes, dtype=np.int64) & ((1 << n_bits) - 1)


def from_twos_complement(words: np.ndarray, n_bits: int) -> np.ndarray:
    """Inverse of to_twos_complement."""
    words = np.asarray(words, dtype=np.int64)
    return np.where(words >= 1 << (n_bits - 1), words - (1 << n_bits), words)


def verilog_literals(codes: np.ndarray, n_bits: int) -> list[str]:
    """Verilog hex literals, e.g. 16'hFFEE."""
    width = hex_width(n_bits)
    return [f"{n_bits}'h{int(w):0{width}X}" for w in to_twos_complement(codes, n_bits)]


def write_hex_file(path: Path, codes: np.ndarray, n_bits: int) -> None:
    """Write one two's-complement hex word per line (readable by $readmemh)."""
    path.parent.mkdir(parents=True, exist_ok=True)
    width = hex_width(n_bits)
    with path.open("w", encoding="utf-8", newline="\n") as fh:
        for word in to_twos_complement(codes, n_bits):
            fh.write(f"{int(word):0{width}X}\n")


def read_hex_file(path: Path, n_bits: int) -> np.ndarray:
    """Read a file written by write_hex_file back into signed integers."""
    words = [int(token, 16) for token in path.read_text(encoding="utf-8").split()]
    return from_twos_complement(words, n_bits)


# --------------------------------------------------------------------------
# Analysis helpers
# --------------------------------------------------------------------------
def frequency_response(h: np.ndarray, f_clk: float, n_fft: int = 4096):
    """One-sided complex frequency response and its frequency axis."""
    H = np.fft.rfft(h, n_fft)
    f = np.fft.rfftfreq(n_fft, d=1.0 / f_clk)
    return f, H


def magnitude_db(H: np.ndarray) -> np.ndarray:
    return 20.0 * np.log10(np.maximum(np.abs(H), 1e-12))


def make_test_signal(f_clk: float, f1: float, f2: float, n_samples: int):
    """Two-tone signal: 0.5 sin(2 pi f1 t) + 0.35 sin(2 pi f2 t)."""
    t = np.arange(n_samples) / f_clk
    x = 0.5 * np.sin(2 * np.pi * f1 * t) + 0.35 * np.sin(2 * np.pi * f2 * t)
    return t, x


def amplitude_spectrum_db(x: np.ndarray, f_clk: float, n_fft: int = N_ANALYSIS):
    """One-sided amplitude spectrum in dB (Hann window, amplitude-corrected)."""
    x = x[:n_fft]
    w = np.hanning(len(x))
    X = np.fft.rfft(x * w, n_fft)
    amplitude = 2.0 * np.abs(X) / w.sum()
    f = np.fft.rfftfreq(n_fft, d=1.0 / f_clk)
    return f, 20.0 * np.log10(np.maximum(amplitude, 1e-12))


# --------------------------------------------------------------------------
# Plots (matplotlib is imported lazily so --plots none has no dependency on it)
# --------------------------------------------------------------------------
def load_pyplot(save_only: bool):
    import matplotlib

    if save_only:
        matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    return plt


def plot_filter(plt, h, codes, scale, f_clk, n_bits):
    """Magnitude/phase response (float vs. quantized) and quantized taps."""
    f, H_float = frequency_response(h, f_clk)
    _, H_quant = frequency_response(codes / scale, f_clk)
    f_mhz = f / 1e6

    fig = plt.figure(figsize=(10, 7))

    ax = fig.add_subplot(2, 1, 1)
    ax.plot(f_mhz, magnitude_db(H_float), label="Floating point")
    ax.plot(f_mhz, magnitude_db(H_quant), "--", label=f"Quantized ({n_bits} bits)")
    ax.set_title("Frequency response: magnitude")
    ax.set_xlabel("Frequency (MHz)")
    ax.set_ylabel("Magnitude (dB)")
    ax.set_ylim(-120, 5)
    ax.grid(True)
    ax.legend()

    ax = fig.add_subplot(2, 2, 3)
    low = f <= f_clk / 8
    ax.plot(f_mhz[low], np.degrees(np.angle(H_float[low])))
    ax.set_title("Frequency response: phase")
    ax.set_xlabel("Frequency (MHz)")
    ax.set_ylabel("Phase (degrees)")
    ax.grid(True)

    ax = fig.add_subplot(2, 2, 4)
    ax.stem(np.arange(len(codes)), codes, basefmt=" ")
    ax.set_title("Quantized coefficients")
    ax.set_xlabel("Tap index n")
    ax.set_ylabel("h[n] (integer code)")
    ax.grid(True)

    fig.tight_layout()
    return fig


def plot_verification(plt, t, x, y, f_clk, n_vector):
    """Time-domain and spectral view of the reference filtering."""
    f, X_db = amplitude_spectrum_db(x, f_clk)
    _, Y_db = amplitude_spectrum_db(y, f_clk)
    t_us = t[:n_vector] * 1e6
    f_mhz = f / 1e6

    fig, axes = plt.subplots(2, 2, figsize=(10, 6))

    axes[0, 0].plot(t_us, x[:n_vector])
    axes[0, 0].set_title("Input signal")
    axes[0, 1].plot(t_us, y[:n_vector])
    axes[0, 1].set_title("Filtered signal (floating-point reference)")
    for ax in axes[0]:
        ax.set_xlabel("Time (µs)")
        ax.set_ylabel("Amplitude")
        ax.grid(True)

    axes[1, 0].plot(f_mhz, X_db)
    axes[1, 0].set_title("Input spectrum")
    axes[1, 1].plot(f_mhz, Y_db)
    axes[1, 1].set_title("Filtered spectrum")
    for ax in axes[1]:
        ax.set_xlabel("Frequency (MHz)")
        ax.set_ylabel("Amplitude (dB)")
        ax.set_ylim(-100, 0)
        ax.grid(True)

    fig.tight_layout()
    return fig


# --------------------------------------------------------------------------
# Command line
# --------------------------------------------------------------------------
def parse_args(argv=None) -> argparse.Namespace:
    p = argparse.ArgumentParser(
        description="Generate quantized FIR coefficients and testbench input for ParamFIR.",
        formatter_class=argparse.ArgumentDefaultsHelpFormatter,
    )
    src = p.add_argument_group("filter")
    src.add_argument("--coeff-file", type=Path,
                     help="load floating-point coefficients from this file "
                          "instead of designing the filter")
    src.add_argument("--taps", type=int, default=14,
                     help="number of taps (design mode only)")
    src.add_argument("--f-cut", type=float, default=None,
                     help="cutoff frequency in Hz (design mode only; default: f_clk/25)")
    src.add_argument("--f-clk", type=float, default=50e6,
                     help="clock / sampling frequency in Hz")
    src.add_argument("--nbits", type=int, default=16,
                     help="coefficient word length (signed); also the data word "
                          "length unless --data-bits is given")
    src.add_argument("--data-bits", type=int, default=None,
                     help="data word length of the test signal (signed; default: --nbits)")

    tb = p.add_argument_group("test signal")
    tb.add_argument("--f1", type=float, default=2e5, help="first tone, Hz")
    tb.add_argument("--f2", type=float, default=8e6, help="second tone, Hz")
    tb.add_argument("--hold", type=int, default=1,
                    help="clock cycles each input sample is held (2 for the x2 "
                         "interpolator: tones are sampled at f_clk/2)")
    tb.add_argument("--vector-length", type=int, default=1000,
                    help="number of samples written to the testbench input file")

    out = p.add_argument_group("output")
    out.add_argument("--out-dir", type=Path, default=DEFAULT_OUT_DIR,
                     help="directory for the .dat files (flat layout)")
    out.add_argument("--project-root", type=Path, default=None,
                     help="write the .dat files under <root>/ParamFIR.srcs/... "
                          "(layout used by run_fir.tcl); overrides --out-dir")
    out.add_argument("--no-write", action="store_true",
                     help="do not write any .dat file")
    out.add_argument("--plots", choices=("show", "save", "none"), default="show",
                     help="open plot windows, save them as PNG, or skip plotting")
    out.add_argument("--fig-dir", type=Path, default=DEFAULT_OUT_DIR / "figures",
                     help="directory for PNG files when --plots save")
    return p.parse_args(argv)


def validate(args: argparse.Namespace) -> None:
    nyquist = args.f_clk / 2
    if args.hold < 1:
        raise ValueError("--hold must be at least 1")
    if args.data_bits is None:
        args.data_bits = args.nbits
    for name in ("nbits", "data_bits"):
        if not 2 <= getattr(args, name) <= 32:
            raise ValueError(f"--{name.replace('_', '-')} must be between 2 and 32")
    if args.coeff_file is None and args.taps < 3:
        raise ValueError("--taps must be at least 3")
    if args.f_cut is not None and not 0 < args.f_cut < nyquist:
        raise ValueError(f"--f-cut must be between 0 and f_clk/2 ({nyquist:g} Hz)")
    for name in ("f1", "f2"):
        if not 0 < getattr(args, name) < nyquist / args.hold:
            raise ValueError(f"--{name} must be between 0 and {nyquist / args.hold:g} Hz "
                             "(half the input sample rate)")
    if args.vector_length < 1:
        raise ValueError("--vector-length must be positive")


def main(argv=None) -> int:
    args = parse_args(argv)
    try:
        validate(args)
    except ValueError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2

    # ---- Coefficients -----------------------------------------------------
    if args.coeff_file is not None:
        if args.f_cut is not None:
            print("note: --f-cut is ignored when --coeff-file is given")
        h = load_coefficients(args.coeff_file)
        origin = f"loaded from {args.coeff_file}"
    else:
        f_cut = args.f_cut if args.f_cut is not None else args.f_clk / 25
        h = design_lowpass(args.taps, f_cut, args.f_clk)
        origin = f"Hamming-windowed sinc, cutoff {f_cut / 1e6:g} MHz"

    codes, scale, n_clipped = quantize(h, args.nbits)
    error_lsb = np.abs(codes - h * scale).max()

    print(f"Coefficients : {len(h)} taps ({origin})")
    print(f"Word length  : coefficients {args.nbits} bits (Q1.{args.nbits - 1}), "
          f"data {args.data_bits} bits, f_clk = {args.f_clk / 1e6:g} MHz")
    print(f"DC gain      : {h.sum():.6f} (float), {codes.sum() / scale:.6f} (quantized)")
    print(f"Max rounding error: {error_lsb:.3f} LSB")
    if n_clipped:
        print(f"warning: {n_clipped} coefficient(s) were clipped to the {args.nbits}-bit range")
    print("\nVerilog literals:")
    for literal in verilog_literals(codes, args.nbits):
        print(f"  {literal};")

    # ---- Test signal and floating-point reference -------------------------
    n_signal = max(N_ANALYSIS, args.vector_length)
    hold = args.hold
    _, x_in = make_test_signal(args.f_clk / hold, args.f1, args.f2, -(-n_signal // hold))
    x = np.repeat(x_in, hold)[:n_signal]  # what drives data_in, one value per clock
    t = np.arange(n_signal) / args.f_clk
    # The filter sees one sample every "hold" clocks and zeros in between
    stuffed = np.where(np.arange(n_signal) % hold == 0, x, 0.0)
    y = hold * np.convolve(stuffed, h, mode="same")  # delay-compensated reference
    x_codes, _, _ = quantize(x[: args.vector_length], args.data_bits)

    # ---- Output files -----------------------------------------------------
    if not args.no_write:
        if args.project_root is not None:
            coeff_dir = args.project_root / COEFF_DIR
            signal_dir = args.project_root / SIGNAL_DIR
        else:
            coeff_dir = signal_dir = args.out_dir
        coeff_path = coeff_dir / f"M{len(codes)}_coefficients.dat"
        signal_path = signal_dir / "input_signal.dat"
        write_hex_file(coeff_path, codes, args.nbits)
        write_hex_file(signal_path, x_codes, args.data_bits)

        # Read the files back to make sure the stored words decode to the same values.
        if not np.array_equal(read_hex_file(coeff_path, args.nbits), codes):
            raise RuntimeError(f"round-trip check failed for {coeff_path}")
        if not np.array_equal(read_hex_file(signal_path, args.data_bits), x_codes):
            raise RuntimeError(f"round-trip check failed for {signal_path}")

        print(f"\nCoefficients written to {coeff_path} ({len(codes)} words)")
        print(f"Test signal written to  {signal_path} ({len(x_codes)} samples)")

    # ---- Plots ------------------------------------------------------------
    if args.plots != "none":
        plt = load_pyplot(save_only=args.plots == "save")
        figures = {
            "filter_response": plot_filter(plt, h, codes, scale, args.f_clk, args.nbits),
            "verification": plot_verification(plt, t, x, y, args.f_clk, args.vector_length),
        }
        if args.plots == "save":
            args.fig_dir.mkdir(parents=True, exist_ok=True)
            for name, fig in figures.items():
                target = args.fig_dir / f"{name}.png"
                fig.savefig(target, dpi=150)
                print(f"Figure saved to {target}")
        else:
            plt.show()

    return 0


if __name__ == "__main__":
    sys.exit(main())