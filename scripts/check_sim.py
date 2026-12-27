#!/usr/bin/env python3
"""
Compare a simulation output with a bit-exact fixed-point model of the filter.

Author: Juan Ignacio Morales
Year:   2026

Reads the coefficient file, the testbench input vector and the out.txt written
by fir_param_tb / firx2_param_tb, rebuilds the expected output with the same
arithmetic as the RTL (full-precision sum of products, half-up rounding,
saturation) and reports PASS or FAIL.

Example
-------
    python check_sim.py --dut fir_param --coeff-file M14_coefficients.dat \\
        --signal-file input_signal.dat --out out.txt --data-bits 16 --coeff-bits 16

Latency model (clock cycles between a sample entering data_in and its first
contribution to data_out, counting the capture edge): 2 for fir_param, 3 for
firx2_param. Line j of out.txt is the output after rising edge j-1, so line 0
is skipped and the offsets used below are 1 and 2.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

import numpy as np

from fir_coeff import read_hex_file


def reference_output(x, c, data_bits, coeff_bits, interpolate):
    """Expected output after each rising edge, for input x and coefficients c."""
    n = len(x)
    if interpolate:
        up = np.where(np.arange(n) % 2 == 0, x, 0)  # zero insertion
        latency, shift = 2, coeff_bits - 2
    else:
        up, latency, shift = x, 1, coeff_bits - 1
    conv = np.convolve(up.astype(np.int64), c.astype(np.int64))[:n]
    acc = np.zeros(n, dtype=np.int64)
    acc[latency:] = conv[: n - latency]
    y = (acc + (1 << (shift - 1))) >> shift  # half-up rounding, arithmetic shift
    return np.clip(y, -(1 << (data_bits - 1)), (1 << (data_bits - 1)) - 1)


def main(argv=None) -> int:
    p = argparse.ArgumentParser(description=__doc__.split("\n\n")[1])
    p.add_argument("--dut", choices=("fir_param", "firx2_param"), required=True)
    p.add_argument("--coeff-file", type=Path, required=True)
    p.add_argument("--signal-file", type=Path, required=True)
    p.add_argument("--out", type=Path, default=Path("out.txt"))
    p.add_argument("--data-bits", type=int, default=16)
    p.add_argument("--coeff-bits", type=int, default=16)
    args = p.parse_args(argv)

    c = read_hex_file(args.coeff_file, args.coeff_bits)
    x = read_hex_file(args.signal_file, args.data_bits)
    lines = [int(t) for t in args.out.read_text().split()]
    if len(lines) < len(x) + 1:
        print(f"FAIL: {args.out} has {len(lines)} lines, expected at least {len(x) + 1}")
        return 1

    x_pad = np.concatenate([x, np.zeros(len(lines) - 1 - len(x), dtype=np.int64)])
    expected = reference_output(x_pad, c, args.data_bits, args.coeff_bits,
                                args.dut == "firx2_param")
    got = np.array(lines[1:], dtype=np.int64)

    bad = np.nonzero(got != expected)[0]
    rails = int(np.count_nonzero((expected == (1 << (args.data_bits - 1)) - 1)
                                 | (expected == -(1 << (args.data_bits - 1)))))
    if bad.size:
        print(f"FAIL: {bad.size} of {len(got)} samples differ (max |error| = "
              f"{np.abs(got - expected).max()} LSB)")
        for i in bad[:5]:
            print(f"  sample {i}: simulation {got[i]}, model {expected[i]}")
        return 1
    print(f"PASS: {len(got)} samples bit-exact ({rails} at the saturation rails)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
