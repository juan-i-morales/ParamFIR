# Examples

[Back to the README](../README.md)

## Coefficient design with Python

Default configuration (14 taps, 16 bits, `f_clk` = 50 MHz, cutoff `f_clk/25` = 2 MHz).

Frequency response of the floating-point and quantized filters, phase, and quantized coefficients:

![Filter response](figures/filter_response.png)

Two-tone test (0.2 MHz and 8 MHz) before and after the floating-point reference filter. The 8 MHz tone is attenuated by about 35 dB:

![Verification](figures/verification.png)

## Analysis of the simulated signal (MATLAB)

The scripts in `matlab/` read the VCD dump of the RTL simulation, compare `data_out` with a bit-exact model and analyze the signal in time and frequency. The test signal has two tones: 0.2 MHz (wanted) and 8 MHz (to be removed).

1. Run the simulations with the waveform dump (xsim):

   ```
   vivado -mode batch -nojournal -log vivado.log -source scripts\sim.tcl -tclargs "sweep=1" "vcd=1"
   ```

2. Analyze the runs with MATLAB (R2019a or later, `matlab` in the `PATH`):

   ```
   vivado -mode batch -nojournal -log vivado.log -source scripts\matlab.tcl -tclargs "sweep=1" "docs=1"
   ```

   The figures are saved in each run folder; `docs=1` also updates the ones shown below. To analyze a single run interactively, set `run_name` in `matlab/run_fir_analysis.m` and run it.

The figures below were generated with MATLAB from the xsim VCD dump.

### `fir_param`: low-pass filtering (14 taps, 16 bits)

![Time domain](figures/matlab_fir_param_time.png)

![Frequency domain](figures/matlab_fir_param_frequency.png)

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
