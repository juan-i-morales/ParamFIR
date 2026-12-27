
# Entity: chain_x16 
- **File**: chain_x16.v
- **Title:**  x16 interpolation chain
- **Author:**  Juan Ignacio Morales (morales.juan.ignacio@gmail.com)
- **Version:**  1.2
- **Date:**  2026-12-27
- **Brief:**  LTE 5 MHz channel filter followed by four halfbands, 7.68 to 122.88 MS/s, single clock

## Diagram
![Diagram](chain_x16.svg "Diagram")
## Description


One real channel: fir_sym (41 taps) and four halfband_x2 stages (19, 11, 7, 7 taps).

- clk runs at the output sample rate. A free-running 4-bit counter gives the
clock enables of all stages, so no derived clocks are used.
- sample_ce pulses every 16 clocks: data_in is captured on that edge.
- sample_ce stays high while rst is active: the data source must ignore it
(advance only when sample_ce && !rst).
- data_out has a new sample every clock.
- Latency: 651 clocks. The group delay of the filters, 421 clocks, adds to this.
- Coefficient files as described in fir_sym and halfband_x2.

## Generics

| Generic name | Type    | Value           | Description                              |
| ------------ | ------- | --------------- | ---------------------------------------- |
| DataBits     | integer | 16              | Data word length in bits (signed)        |
| CoeffBits    | integer | 16              | Coefficient word length in bits (signed) |
| Coeff_Ch     |         | "coeff_ch.dat"  | Channel filter coefficients              |
| Coeff_HB1    |         | "coeff_hb1.dat" | HB1 coefficients                         |
| Coeff_HB2    |         | "coeff_hb2.dat" | HB2 coefficients                         |
| Coeff_HB3    |         | "coeff_hb3.dat" | HB3 coefficients                         |
| Coeff_HB4    |         | "coeff_hb4.dat" | HB4 coefficients                         |

## Ports

| Port name | Direction | Type                       | Description                     |
| --------- | --------- | -------------------------- | ------------------------------- |
| data_out  | output    | wire signed [DataBits-1:0] | Output data (signed)            |
| sample_ce | output    | wire                       | data_in is captured when high   |
| data_in   | input     | wire signed [DataBits-1:0] | Input data (signed)             |
| rst       | input     | wire                       | Synchronous reset (active high) |
| clk       | input     | wire                       | Clock, output sample rate       |

## Signals

| Name | Type                | Description                        |
| ---- | ------------------- | ---------------------------------- |
| cnt  | reg [3:0]           | Free-running phase counter         |
| ce16 | reg                 | Clock enable, 1 of every 16 clocks |
| ce8  | reg                 | Clock enable, 1 of every 8 clocks  |
| ce4  | reg                 | Clock enable, 1 of every 4 clocks  |
| ce2  | reg                 | Clock enable, 1 of every 2 clocks  |
| y_ch | wire [DataBits-1:0] | Channel filter output, 7.68 MS/s   |
| y1   | wire [DataBits-1:0] | HB1 output, 15.36 MS/s             |
| y2   | wire [DataBits-1:0] | HB2 output, 30.72 MS/s             |
| y3   | wire [DataBits-1:0] | HB3 output, 61.44 MS/s             |

## Processes
- phase_counter: ( @(posedge clk) )
  - **Type:** always
  - **Description**
  Phase counter 
- clock_enables: ( @(posedge clk) )
  - **Type:** always
  - **Description**
  Registered clock enables, decoded one cycle early so that they match cnt 

## Instantiations

- u_ch: fir_sym
- u_hb1: halfband_x2
- u_hb2: halfband_x2
- u_hb3: halfband_x2
- u_hb4: halfband_x2
