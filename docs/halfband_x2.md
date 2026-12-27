
# Entity: halfband_x2 
- **File**: halfband_x2.v
- **Title:**  Halfband x2 interpolator
- **Author:**  Juan Ignacio Morales (morales.juan.ignacio@gmail.com)
- **Version:**  1.1
- **Date:**  2026-12-27
- **Brief:**  Polyphase x2 halfband interpolator with clock enables, symmetric systolic FIR, rounded and saturated output

## Diagram
![Diagram](halfband_x2.svg "Diagram")
## Description


x2 interpolator for a halfband FIR of NCoeff = 4k+3 taps, with signed
two's-complement data and coefficients of independent word lengths.
It uses a single clock; the sample rates are set by ce_in and ce_out.

- Coefficients are all NCoeff taps as Q1.(CoeffBits-1) words read from
Coeff_File with $readmemh (one hex word per line). They must be symmetric,
with a centre tap of 0.5 and zeros at the other odd indices, which is
checked in simulation. They must also have unity DC gain (not checked).
- Phase 0 is a symmetric systolic FIR with a pre-adder and one multiplier per
unique coefficient, M = (NCoeff+1)/4.
- Phase 1 is a pure delay: the centre tap times the x2 gain equals one.
- The phase 0 output is shifted right by (CoeffBits-2) bits, which includes
the x2 gain, rounded half-up and saturated to the DataBits range.
- ce_out pulses once per output sample. ce_in pulses once per input sample
and must coincide with every other ce_out pulse.
- Latency: 2*M+9 ce_out periods. A sample captured at ce_out edge n gives the
first output of its impulse response after ce_out edge n+2*M+8. The group
delay of the filter, (NCoeff-1)/2 output samples, adds to this.
- Add Coeff_File to the Vivado project as a memory initialization file so
that it is found during both simulation and synthesis.

## Generics

| Generic name | Type    | Value       | Description                                                      |
| ------------ | ------- | ----------- | ---------------------------------------------------------------- |
| DataBits     | integer | 16          | Data word length in bits (signed, >= 2)                          |
| CoeffBits    | integer | 16          | Coefficient word length in bits (signed, Q1.(CoeffBits-1), >= 3) |
| NCoeff       | integer | 19          | Number of coefficients (taps, 4k+3)                              |
| Coeff_File   |         | "coeff.dat" | Coefficients filename                                            |

## Ports

| Port name | Direction | Type                       | Description                               |
| --------- | --------- | -------------------------- | ----------------------------------------- |
| data_out  | output    | [DataBits-1:0]             | Output data (signed)                      |
| data_in   | input     | wire signed [DataBits-1:0] | Input data (signed)                       |
| ce_in     | input     | wire                       | Clock enable, one pulse per input sample  |
| ce_out    | input     | wire                       | Clock enable, one pulse per output sample |
| rst       | input     | wire                       | Synchronous reset (active high)           |
| clk       | input     | wire                       | Clock                                     |

## Signals

| Name                                | Type                       | Description                               |
| ----------------------------------- | -------------------------- | ----------------------------------------- |
| register [0:Depth-1]                | reg signed [DataBits-1:0]  | Delay line, shared by both phases         |
| coeff    [0:NCoeff-1]               | reg signed [CoeffBits-1:0] | Coefficients (signed)                     |
| y_fir                               | reg signed [DataBits-1:0]  | Phase 0 output (filter)                   |
| y_dly                               | reg signed [DataBits-1:0]  | Phase 1 output (pure delay)               |
| j                                   | integer                    | Loop index (coefficient check)            |
| k                                   | integer                    | Loop index (delay line)                   |
| acc [0:M]                           | wire [AccBits-1:0]         | Systolic adder chain                      |
| sum_rounded = acc[M] + RoundOff     | wire [AccBits-1:0]         | Add half an output LSB                    |
| sum_scaled  = sum_rounded >>> Shift | wire [AccBits-1:0]         | Back to the data scale (x2 gain included) |

## Constants

| Name     | Type | Value                                                                                                                                                                                      | Description |
| -------- | ---- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ----------- |
| M        |      | (NCoeff + 1) / 4                                                                                                                                                                           |             |
| Centre   |      | (NCoeff - 1) / 2                                                                                                                                                                           |             |
| Depth    |      | 2*M + 3                                                                                                                                                                                    |             |
| AccBits  |      | DataBits + CoeffBits + clog2(NCoeff)                                                                                                                                                       |             |
| Shift    |      | CoeffBits - 2                                                                                                                                                                              |             |
| Half     |      | {<br><span style="padding-left:20px">2'b01,<br><span style="padding-left:20px"> {<br><span style="padding-left:20px">(CoeffBits-2){<br><span style="padding-left:20px">1'b0}}}             |             |
| RoundOff |      | {<br><span style="padding-left:20px">{<br><span style="padding-left:20px">(AccBits-1){<br><span style="padding-left:20px">1'b0}},<br><span style="padding-left:20px"> 1'b1} << (Shift - 1) |             |
| MaxOut   |      | {<br><span style="padding-left:20px">1'b0,<br><span style="padding-left:20px"> {<br><span style="padding-left:20px">(DataBits-1){<br><span style="padding-left:20px">1'b1}}}               |             |
| MinOut   |      | {<br><span style="padding-left:20px">1'b1,<br><span style="padding-left:20px"> {<br><span style="padding-left:20px">(DataBits-1){<br><span style="padding-left:20px">1'b0}}}               |             |

## Processes
- delay_line: ( @(posedge clk) )
  - **Type:** always
  - **Description**
  Coefficients init from file and halfband check  Delay line 
- phase_registers: ( @(posedge clk) )
  - **Type:** always
  - **Description**
  Phase registers: rounding and saturation (phase 0), pure delay (phase 1) 
- output_register: ( @(posedge clk) )
  - **Type:** always
  - **Description**
  Output multiplexer at twice the input rate 
