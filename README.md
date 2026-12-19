# Parameterized FIR Filter using Python and Verilog

Parameterized low-pass FIR filter: a Python tool designs and quantizes the coefficients, and a Verilog implementation reads them at elaboration time. Verified by HDL simulation.

## Features

- **Coefficient generation**: windowed-sinc low-pass design (Hamming window), normalized to unity DC gain, or coefficients loaded from a file (e.g. exported from MATLAB).
- **Fixed-point quantization**: signed two's complement, Q1.(n-1), with configurable word length and clipping warnings.
- **Verilog modules**: `fir_param` (direct form, N taps) and `firx2_param` (x2 interpolator), with independent data and coefficient widths.
- **Safe arithmetic**: full-precision accumulator (no overflow), rounding and saturation at the output.
- **Verification**: frequency response of the floating-point vs. quantized filter, two-tone test vector for the testbenches.

## Repository structure

| Path | Content |
| --- | --- |
| `ParamFIR.py/fir_coeff.py` | Coefficient generator, quantizer and test-vector tool |
| `ParamFIR.srcs/` | Verilog sources, testbenches, coefficient and test-signal `.dat` files |
| `ParamFIR.xpr` | Vivado project |

## Python tool

```bash
cd ParamFIR.py
pip install -r requirements.txt

# 14-tap, 16-bit filter, cutoff f_clk/25 (defaults)
python fir_coeff.py

# 31 taps, 12 bits, 1 MHz cutoff, no plots
python fir_coeff.py --taps 31 --nbits 12 --f-cut 1e6 --plots none

# Quantize coefficients exported from MATLAB and save figures as PNG
python fir_coeff.py --coeff-file Matlab_coeff.txt --f2 10e6 --plots save --fig-dir figures

# Dry run: do not overwrite any .dat file
python fir_coeff.py --no-write
```

Run `python fir_coeff.py --help` for all options. The script writes `M<taps>_coefficients.dat` and `input_signal.dat` (one two's-complement hex word per line) and reads them back to check them.

## Verilog modules

### `fir_param`

| Parameter | Default | Description |
| --- | --- | --- |
| `DataBits` | 16 | Data word length (signed) |
| `CoeffBits` | 16 | Coefficient word length (signed, Q1.(CoeffBits-1)); must match `--nbits` |
| `NCoeff` | 14 | Number of taps |
| `Coeff_File` | `"M14_coefficients.dat"` | Coefficients file |

Ports: `data_in`, `data_out` (signed), `rst` (synchronous, active high), `clk`.

- The accumulator has `DataBits + CoeffBits + ceil(log2(NCoeff))` bits, so it cannot overflow.
- The output is shifted by `CoeffBits-1`, rounded half-up and saturated to `DataBits`.
- **Latency**: 2 clock cycles, plus the group delay `(NCoeff-1)/2` of the linear-phase filter.

### `firx2_param`

Same interface plus zero insertion: the output is a x2 interpolation of the input. The scaling is compensated (shift by `CoeffBits-2`), so the coefficients must have unity DC gain. Input samples must be held for two clock cycles. **Latency**: 3 clock cycles plus the group delay.

### `fir`

Minimal 4-tap example with fixed coefficients and unsigned data.

## Simulation

1. Generate the `.dat` files with `fir_coeff.py`.
2. Add the `.dat` files to the Vivado project as simulation/memory sources.
3. Run `fir_param_tb` or `firx2_param_tb`. The testbenches read `input_signal.dat` and print input and output samples.

When comparing against the Python reference (`numpy.convolve(..., mode="same")`), align the latency described above.

## License

MIT. See [LICENSE](LICENSE).

## Contact

Author: Juan Ignacio Morales
Email: morales.juan.ignacio@gmail.com