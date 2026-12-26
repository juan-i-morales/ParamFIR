`timescale 1ns / 1ps
//! @title Symmetric systolic FIR filter
//! @author Juan Ignacio Morales (morales.juan.ignacio@gmail.com)
//! @version 1.0
//! @date 2026-12-26
//! @brief Single-rate symmetric systolic FIR with clock enable, signed data and coefficients, rounded and saturated output
//!
//! Linear-phase FIR filter with an odd number of taps, y[n] = sum_k h[k] * x[n-k],
//! with signed two's-complement data and coefficients of independent word lengths.
//!
//! - Coefficients are Q1.(CoeffBits-1) words read from Coeff_File with $readmemh
//!   (one hex word per line). They must be symmetric.
//! - Systolic structure with a pre-adder and one multiplier per unique
//!   coefficient, (NCoeff+1)/2.
//! - The output is shifted right by (CoeffBits-1) bits, rounded half-up and
//!   saturated to the DataBits range.
//! - ce pulses once per sample; every register advances only when ce is high.
//! - Latency: (NCoeff-1)/2+4 ce periods. The group delay of the filter,
//!   (NCoeff-1)/2 samples, adds to this.
//! - Add Coeff_File to the Vivado project as a memory initialization file so
//!   that it is found during both simulation and synthesis.
module fir_sym #(
    parameter DataBits   = 16,
    parameter CoeffBits  = 16,
    parameter NCoeff     = 41,
    parameter Coeff_File = "coeff.dat"
) (
    input  wire                       clk,
    input  wire                       rst,     // synchronous, active high
    input  wire                       ce,
    input  wire signed [DataBits-1:0] data_in,
    output reg  signed [DataBits-1:0] data_out
);
    localparam H     = (NCoeff - 1) / 2;       // index of the centre tap
    localparam AccW  = DataBits + CoeffBits + $clog2(NCoeff);
    localparam Shift = CoeffBits - 1;

    localparam signed [AccW-1:0] Half = 1 <<< (Shift - 1);
    localparam signed [AccW-1:0] Max  = (1 <<< (DataBits - 1)) - 1;
    localparam signed [AccW-1:0] Min  = -(1 <<< (DataBits - 1));

    reg signed [CoeffBits-1:0] coeff [0:NCoeff-1];
    initial begin
        $readmemh(Coeff_File, coeff);
        if (NCoeff % 2 != 1 || coeff[0] !== coeff[NCoeff-1]) begin
            $display("ERROR: fir_sym needs an odd NCoeff and symmetric coefficients");
            $finish;
        end
    end

    reg signed [DataBits-1:0] dl [0:2*H];
    integer k;
    always @(posedge clk) begin
        if (rst)
            for (k = 0; k <= 2*H; k = k + 1) dl[k] <= 0;
        else if (ce) begin
            dl[0] <= data_in;
            for (k = 1; k <= 2*H; k = k + 1) dl[k] <= dl[k-1];
        end
    end

    wire signed [AccW-1:0] acc [0:H+1];
    assign acc[0] = 0;
    genvar i;
    generate
        for (i = 0; i <= H; i = i + 1) begin : tap
            (* use_dsp = "yes" *) reg signed [AccW-1:0] p;
            reg signed [DataBits:0]             ad;
            reg signed [DataBits+CoeffBits:0]   m;
            wire signed [DataBits-1:0] mirror = (i < H) ? dl[2*H] : {DataBits{1'b0}};
            always @(posedge clk) begin
                if (rst) begin
                    ad <= 0; m <= 0; p <= 0;
                end else if (ce) begin
                    ad <= dl[2*i] + mirror;
                    m  <= ad * coeff[i];
                    p  <= acc[i] + m;
                end
            end
            assign acc[i+1] = p;
        end
    endgenerate

    wire signed [AccW-1:0] rounded = (acc[H+1] + Half) >>> Shift;
    always @(posedge clk) begin
        if (rst)
            data_out <= 0;
        else if (ce)
            data_out <= (rounded > Max) ? Max[DataBits-1:0] :
                        (rounded < Min) ? Min[DataBits-1:0] : rounded[DataBits-1:0];
    end
endmodule
