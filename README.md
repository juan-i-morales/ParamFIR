# Parameterized FIR Filter using Python and Verilog

Parameterized low-pass FIR filter: a Python tool designs and quantizes the coefficients, and the Verilog modules read them at elaboration time. Tcl scripts run each step from the console (simulation and bit-exact check, synthesis, implementation, MATLAB analysis), with no Vivado project.

## Features

- **Coefficient generation**: windowed-sinc low-pass design (Hamming window), normalized to unity DC gain, or coefficients loaded from a file (e.g. exported from MATLAB).
- **Fixed-point quantization**: signed two's complement, Q1.(n-1), with configurable word length and clipping warnings.
- **Verilog modules**: `fir_param` (direct form, N taps) and `firx2_param` (x2 interpolator), with independent data and coefficient widths.
- **Safe arithmetic**: full-precision accumulator (no overflow), rounding and saturation at the output.
- **Automated verification**: the RTL output is compared bit by bit with a fixed-point Python model (PASS/FAIL).

## Repository structure

| Path | Content |
| --- | --- |
| `rtl/` | `fir_param.v`, `firx2_param.v`, `fir.v` |
| `tb/` | Testbenches |
| `scripts/` | `sim.tcl`, `synth.tcl`, `impl.tcl`, `matlab.tcl` (flow), `common.tcl` (configurations), `fir_coeff.py` (coefficients and test vector), `check_sim.py` (bit-exact check) |
| `docs/` | Module documentation and example figures |
| `matlab/` | Time and frequency analysis of the simulated signal (VCD) |
| `data/` | `Matlab_coeff.txt`, example of external coefficients |
| `out/`, `sim_runs/`, `build/` | Generated files (ignored by git) |

## Requirements

- Vivado (tested with 2021.2) with `xvlog`, `xelab` and `xsim` in the `PATH`. Icarus Verilog is also supported (`simulator=iverilog`).
- Python 3 with the packages in `scripts/requirements.txt` (`numpy`; `matplotlib` for plots).

```bash
pip install -r scripts/requirements.txt
```

## Quick start: simulate and verify

From the repository root:

```
vivado -mode batch -nojournal -nolog -source scripts\sim.tcl
```

Without arguments it runs the configurations listed in `SWEEP` (in `scripts/common.tcl`) and prints a PASS/FAIL summary. Each run is created in `sim_runs/<config>/` with its coefficients, `run.log`, `out.txt` and the result of the check.

A single configuration is selected with `key=value` arguments. In `cmd`, quote each argument, since `=` is treated as a separator:

```
vivado -mode batch -nojournal -nolog -source scripts\sim.tcl -tclargs "dut=fir_param" "taps=31" "nbits=12"
```

| Key | Default | Description |
| --- | --- | --- |
| `dut` | `fir_param` | `fir_param` or `firx2_param` |
| `taps` | 14 | Number of taps |
| `nbits` | 16 | Coefficient word length |
| `data_bits` | `nbits` | Data word length |
| `f_clk` | 50e6 | Clock frequency (Hz) |
| `f_cut` | `f_clk/25` (`firx2_param`: `f_clk/4`) | Cutoff frequency (Hz) |
| `f1`, `f2` | 2e5, 8e6 | Test tones (Hz) |
| `ndata` | 1000 | Number of test samples |
| `coeff_file` | none | Coefficients from a file, e.g. `data/Matlab_coeff.txt` |
| `simulator` | `xsim` | `xsim` or `iverilog` |
| `vcd`, `vcd_skip_us` | 0, 0 | Waveform dump (`waves.vcd`, xsim only) |
| `plots` | `none` | Python plots (`none`, `save`, `show`) |
| `part` | `xc7z045ffg900-2` | FPGA part (`synth.tcl`, `impl.tcl`) |
| `docs` | 0 | `matlab.tcl`: copy the figures to `docs/figures` |
| `python` | `python` | Python executable |
| `sweep` | 0 | Run the `SWEEP` list, applying the other keys to each entry |

The flow does not open or modify any Vivado project: it calls `xvlog`, `xelab` and `xsim` directly and copies the sources it simulates into the run directory.

## Synthesis and implementation

Out-of-context flow for the ZC706 board (`xc7z045ffg900-2`): resources and timing of the filter alone, with a clock constraint taken from `f_clk`. No pins and no bitstream. Results go to `build/<config>/`.

```
vivado -mode batch -nojournal -nolog -source scripts\synth.tcl
vivado -mode batch -nojournal -nolog -source scripts\impl.tcl
```

## Python tool

`fir_coeff.py` can also be used on its own. By default it writes to `out/`:

```bash
# 14-tap, 16-bit filter, cutoff f_clk/25 (defaults)
python scripts/fir_coeff.py

# 31 taps, 12-bit coefficients, 10-bit data, 1 MHz cutoff, no plots
python scripts/fir_coeff.py --taps 31 --nbits 12 --data-bits 10 --f-cut 1e6 --plots none

# Quantize coefficients exported from MATLAB
python scripts/fir_coeff.py --coeff-file data/Matlab_coeff.txt --f2 10e6

# Save the figures as PNG files (out/figures)
python scripts/fir_coeff.py --plots save

# Dry run: do not write any .dat file
python scripts/fir_coeff.py --no-write
```

Run `python scripts/fir_coeff.py --help` for all options. The script writes `M<taps>_coefficients.dat` and `input_signal.dat` (one two's-complement hex word per line) and reads them back to check them.

### Example output

Default configuration (14 taps, 16 bits, `f_clk` = 50 MHz, cutoff `f_clk/25` = 2 MHz).

Frequency response of the floating-point and quantized filters, phase, and quantized coefficients:

![Filter response](docs/figures/filter_response.png)

Two-tone test (0.2 MHz and 8 MHz) before and after the floating-point reference filter. The 8 MHz tone is attenuated by about 35 dB:

![Verification](docs/figures/verification.png)

## Analysis of the simulated signal (MATLAB)

The scripts in `matlab/` read the VCD dump of the RTL simulation, compare `data_out` with a bit-exact model and analyze the signal in time and frequency. The test signal has two tones: 0.2 MHz (wanted) and 8 MHz (to be removed).

1. Run the simulations with the waveform dump (xsim):

   ```
   vivado -mode batch -nojournal -nolog -source scripts\sim.tcl -tclargs "sweep=1" "vcd=1"
   ```

2. Analyze the runs with MATLAB (R2019a or later, `matlab` in the `PATH`):

   ```
   vivado -mode batch -nojournal -nolog -source scripts\matlab.tcl -tclargs "sweep=1" "docs=1"
   ```

   The figures are saved in each run folder; `docs=1` also updates the ones shown below. To analyze a single run interactively, set `run_name` in `matlab/run_fir_analysis.m` and run it.

The figures below were generated with MATLAB from the xsim VCD dump.

### `fir_param`: low-pass filtering (14 taps, 16 bits)

![Time domain](docs/figures/matlab_fir_param_time.png)

![Frequency domain](docs/figures/matlab_fir_param_frequency.png)

| Tone (MHz) | Input (dBFS) | Output (dBFS) | Gain (dB) | Quantized filter (dB) |
|---|---|---|---|---|
| 0.2 | -6.02 | -6.04 | -0.02 | -0.02 |
| 8 | -9.12 | -43.34 | -34.22 | -34.22 |

0 of 1054 samples differ from the model. The measured latency is 2 cycles.

### `firx2_param`: x2 interpolation (81 taps, 16 bits, 25 to 50 MS/s)

The input tones are sampled at 25 MS/s and each sample is held for two clock cycles. The cutoff is 4 MHz, so the filter removes both the 8 MHz spurious tone and the images created by the x2 interpolation.

| Component | Frequency (MHz) | Level vs. input tone (dB) |
|---|---|---|
| wanted tone | 0.2 | 0.0 |
| spurious tone | 8 | -88.3 |
| image of 0.2 MHz | 24.8 | -66.4 |
| image of 8 MHz | 17 | -62.6 |

0 of 1187 samples differ from the model. The measured latency is 3 cycles.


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

Minimal 4-tap example with fixed coefficients and unsigned data. **Latency**: 1 clock cycle.

Detailed descriptions and diagrams are in `docs/`.

## Verification status

- Bit-exact against the fixed-point model in xsim (Vivado 2021.2) for the four configurations in `SWEEP`, including different data and coefficient widths and an 81-tap `firx2_param`.
- The default test vector (amplitude 0.85) does not reach saturation. Saturation was checked separately with full-scale signals in Icarus Verilog.
- For `firx2_param`, the test vector holds each sample for two clock cycles (`fir_coeff.py --hold 2`), as a 25 MS/s source would.
- No synthesis or timing results yet (e.g. 81 taps at 50 MHz).

## Troubleshooting

- `vivado` is not recognized: add the `bin` folder of your Vivado installation to the `PATH`.
- Python fails with `SRE module mismatch`: Vivado's own Python is being picked up. Pass the full path of your interpreter with `"python=C:/path/to/python.exe"`.
- `ModuleNotFoundError`: install the packages with `pip install -r scripts/requirements.txt`.

## License

MIT. See [LICENSE](LICENSE).

## Contact

Author: Juan Ignacio Morales
Email: morales.juan.ignacio@gmail.com