
# Entity: fir_sym 
- **File**: fir_sym.v
- **Title:**  Symmetric systolic FIR filter
- **Author:**  Juan Ignacio Morales (morales.juan.ignacio@gmail.com)
- **Version:**  1.1
- **Date:**  2026-12-27
- **Brief:**  Single-rate symmetric systolic FIR with clock enable, signed data and coefficients, rounded and saturated output

## Diagram
![Diagram](fir_sym.svg "Diagram")
## Description


Linear-phase FIR filter with an odd number of taps, y[n] = sum_k h[k] * x[n-k],
with signed two's-complement data and coefficients of independent word lengths.

- Coefficients are Q1.(CoeffBits-1) words read from Coeff_File with $readmemh
(one hex word per line). They must be symmetric, which is checked in simulation.
- Systolic structure with a pre-adder and one multiplier per unique
coefficient, (NCoeff+1)/2.
- The output is shifted right by (CoeffBits-1) bits, rounded half-up and
saturated to the DataBits range.
- ce pulses once per sample; every register advances only when ce is high.
- Latency: (NCoeff-1)/2+5 ce periods. x[n] is captured at ce edge n and y[n]
is available at data_out after ce edge n+(NCoeff-1)/2+4. The group delay of
the filter, (NCoeff-1)/2 samples, adds to this.
- Add Coeff_File to the Vivado project as a memory initialization file so
that it is found during both simulation and synthesis.

## Generics

| Generic name | Type    | Value       | Description                                                      |
| ------------ | ------- | ----------- | ---------------------------------------------------------------- |
| DataBits     | integer | 16          | Data word length in bits (signed, >= 2)                          |
| CoeffBits    | integer | 16          | Coefficient word length in bits (signed, Q1.(CoeffBits-1), >= 2) |
| NCoeff       | integer | 41          | Number of coefficients (taps, odd)                               |
| Coeff_File   |         | "coeff.dat" | Coefficients filename                                            |

## Ports

| Port name | Direction | Type                       | Description                        |
| --------- | --------- | -------------------------- | ---------------------------------- |
| data_out  | output    | [DataBits-1:0]             | Output data (signed)               |
| data_in   | input     | wire signed [DataBits-1:0] | Input data (signed)                |
| ce        | input     | wire                       | Clock enable, one pulse per sample |
| rst       | input     | wire                       | Synchronous reset (active high)    |
| clk       | input     | wire                       | Clock                              |

## Signals

| Name                                     | Type                       | Description                 |
| ---------------------------------------- | -------------------------- | --------------------------- |
| register [0:2*HalfTaps]                  | reg signed [DataBits-1:0]  | Delay line (signed)         |
| coeff    [0:NCoeff-1]                    | reg signed [CoeffBits-1:0] | Coefficients (signed)       |
| j                                        | integer                    | Loop index (symmetry check) |
| k                                        | integer                    | Loop index (delay line)     |
| acc [0:HalfTaps+1]                       | wire [AccBits-1:0]         | Systolic adder chain        |
| sum_rounded = acc[HalfTaps+1] + RoundOff | wire [AccBits-1:0]         | Add half an output LSB      |
| sum_scaled  = sum_rounded >>> Shift      | wire [AccBits-1:0]         | Back to the data scale      |

## Constants

| Name     | Type | Value                                                                                                                                                                                      | Description |
| -------- | ---- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ----------- |
| HalfTaps |      | (NCoeff - 1) / 2                                                                                                                                                                           |             |
| AccBits  |      | DataBits + CoeffBits + clog2(NCoeff)                                                                                                                                                       |             |
| Shift    |      | CoeffBits - 1                                                                                                                                                                              |             |
| RoundOff |      | {<br><span style="padding-left:20px">{<br><span style="padding-left:20px">(AccBits-1){<br><span style="padding-left:20px">1'b0}},<br><span style="padding-left:20px"> 1'b1} << (Shift - 1) |             |
| MaxOut   |      | {<br><span style="padding-left:20px">1'b0,<br><span style="padding-left:20px"> {<br><span style="padding-left:20px">(DataBits-1){<br><span style="padding-left:20px">1'b1}}}               |             |
| MinOut   |      | {<br><span style="padding-left:20px">1'b1,<br><span style="padding-left:20px"> {<br><span style="padding-left:20px">(DataBits-1){<br><span style="padding-left:20px">1'b0}}}               |             |

## Processes
- delay_line: ( @(posedge clk) )
  - **Type:** always
  - **Description**
  Coefficients init from file and symmetry check  Delay line 
- output_register: ( @(posedge clk) )
  - **Type:** always
  - **Description**
  Output register: rounding (half-up) and saturation 
