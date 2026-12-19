
# Entity: fir_param
- **File**: fir_param.v
- **Title:**  Parameterized FIR filter
- **Author:**  Juan Ignacio Morales (morales.juan.ignacio@gmail.com)
- **Version:**  2.0
- **Date:**  2026-12-19
- **Brief:**  Direct-form FIR filter with parameterized taps, signed data and coefficients, rounded and saturated output

## Diagram
![Diagram](fir_param.svg "Diagram")
## Description

Direct-form FIR filter, `y[n] = sum_k h[k] * x[n-k]`, with signed two's-complement data and coefficients of independent word lengths.

- Coefficients are Q1.(CoeffBits-1) words read from `Coeff_File` with `$readmemh` (one hex word per line, as written by `fir_coeff.py` with `--nbits = CoeffBits`).
- The accumulator is wide enough for the worst-case bit growth (`DataBits + CoeffBits + ceil(log2(NCoeff))`), so it cannot overflow.
- The output is the accumulator shifted right by `CoeffBits-1` bits, rounded half-up and saturated to the `DataBits` range.
- **Latency:** 2 clock cycles. `x[n]` is captured by the input register at edge `n` and `y[n]` is available at `data_out` after edge `n+1`. The group delay of a linear-phase filter, `(NCoeff-1)/2` samples, adds to this.
- Add `Coeff_File` to the Vivado project as a memory initialization file so that it is found in simulation and synthesis.

## Generics

| Generic    | Default                 | Description                                         |
| ---------- | ----------------------- | --------------------------------------------------- |
| DataBits   | 16                      | Data word length (signed)                           |
| CoeffBits  | 16                      | Coefficient word length (signed, Q1.(CoeffBits-1))  |
| NCoeff     | 14                      | Number of coefficients (taps)                       |
| Coeff_File | "M14_coefficients.dat"  | Coefficients filename                               |

## Ports

| Port name | Direction | Type             | Description                    |
| --------- | --------- | ---------------- | ------------------------------ |
| data_out  | output    | signed [DataBits-1:0] | Output data (signed)      |
| data_in   | input     | signed [DataBits-1:0] | Input data (signed)       |
| rst       | input     |                  | Synchronous reset (active high) |
| clk       | input     |                  | Clock                          |

## Signals

| Name                   | Type                       | Description                                 |
| ---------------------- | -------------------------- | ------------------------------------------- |
| register [0:NCoeff-1]  | reg signed [DataBits-1:0]  | Delay line                                  |
| coeff    [0:NCoeff-1]  | reg signed [CoeffBits-1:0] | Coefficients                                |
| acc                    | reg signed [AccBits-1:0]   | Combinational sum of products               |
| sum                    | reg signed [AccBits-1:0]   | Registered sum of products                  |
| sum_rounded            | wire signed [AccBits-1:0]  | `sum` plus half an output LSB               |
| sum_scaled             | wire signed [AccBits-1:0]  | `sum_rounded` shifted back to the data scale |
| i, k                   | integer                    | Loop indices                                |

## Processes
- delay_line: ( @(posedge clk) )
  - **Type:** always
  - **Description**
  Input register and shift register (delay line)
- sum_of_products: ( @* )
  - **Type:** always
  - **Description**
  Full-precision sum of products (combinational)
- accumulator_register: ( @(posedge clk) )
  - **Type:** always
  - **Description**
  Registers the sum of products
