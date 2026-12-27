# Parameterized FIR Filter using Python and Verilog

This is a didactic project about FIR filters on an FPGA: how to design the coefficients, quantize them to fixed point, describe the filter in Verilog, check the RTL bit by bit against a Python model and measure what it costs in resources and timing. The target is the ZC706 board (`xc7z045ffg900-2`), and everything runs from the console, with no Vivado project.

The examples go from the simplest to the most complex:

| Level | Modules | What it adds |
|---|---|---|
| [1. Basic filter](#1-basic-filter) | `fir` | 4 taps with fixed coefficients and unsigned data |
| [2. Parameterized filters](#2-parameterized-filters) | `fir_param`, `firx2_param` | Any number of taps and word length, signed data, coefficients designed in Python, x2 interpolation |
| [3. LTE 5 MHz chain](#3-lte-5-mhz-interpolation-chain) | `fir_sym`, `halfband_x2`, `chain_x16` | A worked specification: channel filter and x16 interpolation with halfbands, 7.68 to 122.88 MS/s |

## Scope and interface

This repository contains the digital signal processing chain only: channel filtering and x16 interpolation. It ends at the output of `chain_x16`. Digital modulation (PWM) is outside its scope and belongs to a separate repository.

`chain_x16` processes one real channel, so I/Q needs two instances.

| Item | Value |
|---|---|
| Clock | `clk`, 122.88 MHz; `rst` is synchronous and active high |
| Input | `data_in`, 16-bit signed, 7.68 MS/s, captured when `sample_ce` is high (every 16 clocks) |
| Output | `data_out`, 16-bit signed, 122.88 MS/s, a new sample every clock; there is no valid flag |
| Gain | Unity in the passband |
| Latency | 651 clocks plus 421 clocks of group delay (1072 clocks, 8.72 µs) |

While `rst` is high, `data_out` is zero and `sample_ce` stays high, so the data source must advance only when `sample_ce && !rst`.

## Requirements

- Vivado (tested with 2021.2) with `xvlog`, `xelab` and `xsim` in the `PATH`. Icarus Verilog is also supported (`simulator=iverilog`).
- Python 3 with the packages in `scripts/requirements.txt` (`numpy`; `matplotlib` for plots; `scipy` for the filter design and chain model; `scipy` and `matplotlib` for `stim=noise`).

```bash
pip install -r scripts/requirements.txt
```

## 1. Basic filter

`fir` is the starting point: a delay line, four multiplications by constant coefficients, a sum and a rounded output, all visible in one short file (`rtl/fir.v`).

- Unsigned data (16 bits by default) and Q1.15 coefficients that add up to exactly 1, so the output cannot overflow.
- **Latency**: 1 clock cycle.
- Self-checking testbench: `tb/fir_tb.v`. Diagram and ports: [docs/fir.md](docs/fir.md).

## 2. Parameterized filters

`fir_param` generalizes the basic filter: the number of taps, the word lengths and the coefficients file are parameters, and the data is signed. `firx2_param` adds x2 interpolation.

- Coefficients come from a windowed-sinc low-pass design (Hamming window, unity DC gain) or from a file, e.g. exported from MATLAB.
- They are quantized to Q1.(n-1), with clipping warnings.
- Full-precision accumulator, rounding and saturation at the output.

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

Same interface plus zero insertion: the output is a x2 interpolation of the input. The scaling is compensated (shift by `CoeffBits-2`), so the coefficients must have unity DC gain. `sample_ce` is high when `data_in` is captured (every other clock); a source can also just hold each sample for two clock cycles. **Latency**: 3 clock cycles plus the group delay.

### Coefficients with Python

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

### Simulate and verify

From the repository root:

```
vivado -mode batch -nojournal -log vivado.log -source scripts\sim.tcl
```

Without arguments it runs the configurations listed in `SWEEP` (in `scripts/common.tcl`) and prints a PASS/FAIL summary. Each run is created in `sim_runs/<config>/` with its coefficients, `run.log`, `out.txt` and the result of the check.

A single configuration is selected with `key=value` arguments. In `cmd`, quote each argument, since `=` is treated as a separator:

```
vivado -mode batch -nojournal -log vivado.log -source scripts\sim.tcl -tclargs "dut=fir_param" "taps=31" "nbits=12"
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
| `ndata` | 1000 | Number of test samples (ignored with `stim=noise`) |
| `stim` | `tones` | `tones`, or `noise` (65536 random samples, `fir_param` only; the reported ripple and rejection use the channel filter band edges) |
| `coeff_file` | none | Coefficients from a file, e.g. `data/Matlab_coeff.txt` |
| `simulator` | `xsim` | `xsim` or `iverilog` |
| `vcd`, `vcd_skip_us` | 0, 0 | Waveform dump (`waves.vcd`, xsim only) |
| `plots` | `none` | Python plots (`none`, `save`) |
| `part` | `xc7z045ffg900-2` | FPGA part (`synth.tcl`, `impl.tcl`) |
| `docs` | 0 | `matlab.tcl`: copy the figures to `docs/figures` |
| `python` | `python` | Python executable |
| `sweep` | 0 | Run the `SWEEP` list, applying the other keys to each entry |

The flow does not open or modify any Vivado project: it calls `xvlog`, `xelab` and `xsim` directly and copies the sources it simulates into the run directory.

### Synthesis and implementation

Out-of-context flow for the ZC706 board (`xc7z045ffg900-2`): resources and timing of the filter alone, with a clock constraint taken from `f_clk`. No pins and no bitstream. Results go to `build/<config>/`.

```
vivado -mode batch -nojournal -log vivado.log -source scripts\synth.tcl
vivado -mode batch -nojournal -log vivado.log -source scripts\impl.tcl
```

Example figures, the MATLAB analysis of the simulated signal and the `firx2_param` results are in [docs/examples.md](docs/examples.md).

Diagrams and ports: [docs/fir_param.md](docs/fir_param.md) and [docs/firx2_param.md](docs/firx2_param.md).

## 3. LTE 5 MHz interpolation chain

The last level applies the above to a concrete case: LTE 5 MHz baseband I/Q samples at 7.68 MS/s, 16 bits, that must be filtered (passband ripple within ±0.2 dB up to 2.25 MHz, at least 60 dB of rejection from 2.75 MHz) and interpolated by 16 to 122.88 MS/s. It is built in two steps: first the channel filter, then the halfband stages.

These limits are a specification chosen for this project, inspired by the LTE 5 MHz numerology. They are not 3GPP requirements, and EVM and ACLR are not evaluated.

### Channel filter

A 41-tap low-pass channel filter for I/Q baseband samples at 7.68 MS/s with 16-bit data, shown here on `fir_param` (the chain uses `fir_sym`, with the same arithmetic). Coefficients: `data/channel_M41.txt`.

| | Specification | Q1.15 coefficients | Random-noise test |
|---|---|---|---|
| Passband ripple (0 to 2.25 MHz) | ±0.2 dB | 0.150 dB | 0.158 dB |
| Stopband rejection (from 2.75 MHz) | >= 60 dB | 60.76 dB | 60.79 dB |

![Channel filter response](docs/figures/channel_response.png)

The noise test drives the filter with 65536 uniform random samples (seed 1). The RTL output is bit-exact against the model in xsim (65625 samples, none saturated), and the response is estimated from the model output (H1 estimator, Welch).

#### Implementation results

Out-of-context, `xc7z045ffg900-2`, Vivado 2021.2, 7.68 MHz clock (one sample per cycle).

| LUT | FF | DSP48E1 | WNS | WHS | Critical path |
|---|---|---|---|---|---|
| 166 | 624 | 37 | +73.46 ns | +0.105 ns | 55.56 ns |

- The critical path is the unpipelined DSP cascade, which limits the clock to about 17.6 MHz (estimated from the slack).
- Four taps are powers of two in Q1.15, so they are added in fabric and only 37 DSPs are used.
- Input and output paths have no delay constraints, so they are not analyzed.

#### Reproduce

In Windows `cmd`, from the repository root:

```
vivado -mode batch -nojournal -log vivado.log -source scripts\sim.tcl -tclargs "coeff_file=data/channel_M41.txt" "stim=noise" "f_clk=7.68e6" "f1=2e5" "f2=3.2e6"
vivado -mode batch -nojournal -log vivado.log -source scripts\synth.tcl -tclargs "coeff_file=data/channel_M41.txt" "f_clk=7.68e6" "f1=2e5" "f2=3.2e6"
vivado -mode batch -nojournal -log vivado.log -source scripts\impl.tcl -tclargs "coeff_file=data/channel_M41.txt" "f_clk=7.68e6" "f1=2e5" "f2=3.2e6"
```

### Modules for the chain

#### `fir_sym`

Linear-phase FIR with an odd number of symmetric taps and a clock enable `ce`. It uses `(NCoeff+1)/2` DSPs. Output scaling as in `fir_param`. **Latency**: `(NCoeff-1)/2 + 5` `ce` periods, plus the group delay.

#### `halfband_x2`

Polyphase x2 interpolator for halfband filters of `4k+3` taps, with clock enables `ce_in` and `ce_out`. It uses `(NCoeff+1)/4` DSPs. **Latency**: `(NCoeff+1)/2 + 9` `ce_out` periods, plus the group delay.

#### `chain_x16`

Ports: `clk`, `rst`, `data_in`, `sample_ce` (high when `data_in` is captured, every 16 clocks) and `data_out` (a new sample every clock).

### x16 chain with halfbands

Diagrams and ports: [docs/fir_sym.md](docs/fir_sym.md), [docs/halfband_x2.md](docs/halfband_x2.md) and [docs/chain_x16.md](docs/chain_x16.md).

`chain_x16` takes one real channel (I or Q) from 7.68 to 122.88 MS/s with 16-bit data. The clock runs at the output rate, and a 4-bit counter gives the clock enables of the five stages.

| Stage | Module | Taps | Output rate (MS/s) | DSP48E1 |
|---|---|---|---|---|
| Channel filter | `fir_sym` | 41 | 7.68 | 21 |
| HB1 | `halfband_x2` | 19 | 15.36 | 5 |
| HB2 | `halfband_x2` | 11 | 30.72 | 3 |
| HB3 | `halfband_x2` | 7 | 61.44 | 2 |
| HB4 | `halfband_x2` | 7 | 122.88 | 2 |

HB1 has its passband edge at 2.45 MHz, so that it also rejects the image of the channel filter transition band.

| Whole chain | Specification | Floating point | Q1.15 coefficients | Fixed-point model, random noise |
|---|---|---|---|---|
| Passband ripple (0 to 2.25 MHz) | ±0.2 dB | 0.152 dB | 0.149 dB | 0.155 dB |
| Rejection (from 2.75 MHz) | >= 60 dB | 61.38 dB | 61.28 dB | 61.26 dB |

- Data is rounded and saturated to 16 bits after every stage. With an OFDM-like signal of peak 0.48, the rounding error against floating point is -96.9 dBFS rms.
- No signal with a peak up to 0.487 of full scale (-6.2 dBFS) can saturate.
- **Latency**: 651 clocks, plus 421 clocks of filter group delay.

![x16 chain response](docs/figures/chain_response.png)

`model_chain.py` generates this figure.

#### Implementation results

Out-of-context, `xc7z045ffg900-2`, Vivado 2021.2, 122.88 MHz clock.

| LUT | FF | DSP48E1 | WNS | WHS |
|---|---|---|---|---|
| 482 | 506 | 33 | +1.514 ns | +0.063 ns |

The critical path is the far sample register of `fir_sym`, which fans out to its 21 DSPs (mostly routing delay). That stage captures only every 16 clocks, but no multicycle exception is used, so it is analyzed as a single-cycle path. Input and output paths are not analyzed.

#### Reproduce

In Windows `cmd`, from the repository root:

```
python scripts\design_halfbands.py
python scripts\model_chain.py
python scripts\sim_chain.py
vivado -mode batch -nojournal -log vivado.log -source scripts\synth_chain.tcl
```

`sim_chain.py` compares 48000 output samples of the RTL with the model, bit by bit, using full-scale noise so that saturation is exercised. It must run before `synth_chain.tcl`, which takes the coefficient files it writes. `sim_fir_sym.py` and `sim_halfband.py` test the stages alone. These three scripts use xsim by default (`--sim iverilog` for Icarus Verilog).

## Repository structure

| Path | Content |
| --- | --- |
| `rtl/` | `chain_x16.v`, `fir_sym.v`, `halfband_x2.v`, `fir_param.v`, `firx2_param.v`, `fir.v` |
| `tb/` | Testbenches |
| `scripts/` | `sim.tcl`, `synth.tcl`, `impl.tcl`, `matlab.tcl` (flow), `common.tcl` (configurations), `fir_coeff.py` (coefficients and test vector), `check_sim.py` (bit-exact check), `design_channel.py` (channel filter design), `gen_random.py` (random-noise input and response estimate), `design_halfbands.py` (halfband design), `model_chain.py` (fixed-point chain model), `sim_*.py` (bit-exact tests of the chain and its stages), `synth_chain.tcl`, `synth_fir_sym.tcl`, `synth_halfband.tcl` (implementation) |
| `docs/` | Module documentation, figures and [examples](docs/examples.md) |
| `matlab/` | Time and frequency analysis of the simulated signal (VCD) |
| `data/` | `channel_M41.txt` (channel filter), `halfband*.txt` (halfbands), `Matlab_coeff.txt` (example of external coefficients) |
| `out/`, `sim_runs/`, `build/` | Generated files (ignored by git) |

## Verification status

- Bit-exact against the fixed-point model in xsim (Vivado 2021.2) for the four configurations in `SWEEP`, including different data and coefficient widths and an 81-tap `firx2_param`.
- The default test vector (amplitude 0.85) does not reach saturation. Saturation was checked separately with full-scale signals in Icarus Verilog.
- For `firx2_param`, the test vector holds each sample for two clock cycles (`fir_coeff.py --hold 2`), as a 25 MS/s source would.
- The channel filter is also verified with random noise (`stim=noise`).
- `fir_sym`, `halfband_x2` and `chain_x16` are bit-exact against the model in xsim.
- GitHub Actions runs the testbenches with Icarus Verilog on every push to `main` and on pull requests. It does not run Vivado, so synthesis and timing are not checked there.
- Implementation results exist for the channel filter on `fir_param` at 7.68 MHz and for the chain at 122.88 MHz. The 81-tap `firx2_param` does not meet timing at 50 MHz; it is a functional example only.

## Troubleshooting

- `vivado` is not recognized: add the `bin` folder of your Vivado installation to the `PATH`.
- Python fails with `SRE module mismatch`: Vivado's own Python is being picked up. Pass the full path of your interpreter with `"python=C:/path/to/python.exe"`.
- `ModuleNotFoundError`: install the packages with `pip install -r scripts/requirements.txt`.

## License

MIT. See [LICENSE](LICENSE).

## Contact

- Author: Juan Ignacio Morales
- Email: morales.juan.ignacio@gmail.com
