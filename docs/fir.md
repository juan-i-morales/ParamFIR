
# Entity: fir
- **File**: fir.v
- **Title:**  FIR filter
- **Author:**  Juan Ignacio Morales (morales.juan.ignacio@gmail.com)
- **Version:**  2.0
- **Date:**  2026-12-19
- **Brief:**  Simple 4-tap FIR filter with fixed coefficients (unsigned data)

## Diagram
![Diagram](fir.svg "Diagram")
## Description

Minimal 4-tap example with hard-coded Q1.15 coefficients that sum to exactly 2^15 (unity DC gain), so the output can never overflow the input range. The sum of products is shifted right by 15 bits and rounded half-up. For the parameterized, signed version use `fir_param`.

- **Latency:** 1 clock cycle. `x[n]` is captured at edge `n` and `y[n]` is available at `data_out` right after it (the output is combinational from the delay line).

## Generics

| Generic | Default | Description                       |
| ------- | ------- | --------------------------------- |
| NBits   | 16      | Data word length in bits (unsigned) |

## Ports

| Port name | Direction | Type        | Description                     |
| --------- | --------- | ----------- | ------------------------------- |
| data_out  | output    | [NBits-1:0] | Output data (unsigned)          |
| data_in   | input     | [NBits-1:0] | Input data (unsigned)           |
| rst       | input     |             | Synchronous reset (active high) |
| clk       | input     |             | Clock                           |

## Signals

| Name           | Type                   | Description                                |
| -------------- | ---------------------- | ------------------------------------------ |
| register [0:3] | reg  [NBits-1:0]       | Delay line                                 |
| sum            | wire [SumBits-1:0]     | Sum of products (full precision)           |
| sum_rounded    | wire [SumBits-1:0]     | `sum` plus half an output LSB              |

## Processes
- delay_line: ( @(posedge clk) )
  - **Type:** always
  - **Description**
  Shift register (delay line)
