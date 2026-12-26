`timescale 1ns / 1ps
//! @title Halfband x2 interpolator
//! @author Juan Ignacio Morales (morales.juan.ignacio@gmail.com)
//! @version 1.0
//! @date 2026-12-26
//! @brief Polyphase x2 halfband interpolator with clock enables, symmetric systolic FIR, rounded and saturated output
//!
//! x2 interpolator for a halfband FIR of NCoeff = 4k+3 taps, with signed
//! two's-complement data and coefficients of independent word lengths.
//! It uses a single clock; the sample rates are set by ce_in and ce_out.
//!
//! - Coefficients are all NCoeff taps as Q1.(CoeffBits-1) words read from
//!   Coeff_File with $readmemh (one hex word per line). They must be symmetric,
//!   with unity DC gain and a centre tap of 0.5.
//! - Phase 0 is a symmetric systolic FIR with a pre-adder and one multiplier per
//!   unique coefficient, M = (NCoeff+1)/4.
//! - Phase 1 is a pure delay: the centre tap times the x2 gain equals one.
//! - The phase 0 output is shifted right by (CoeffBits-2) bits, which includes
//!   the x2 gain, rounded half-up and saturated to the DataBits range.
//! - ce_out pulses once per output sample. ce_in pulses once per input sample
//!   and must coincide with every other ce_out pulse.
//! - Latency: 2*M+8 ce_out periods. The group delay of the filter,
//!   (NCoeff-1)/2 output samples, adds to this.
//! - Add Coeff_File to the Vivado project as a memory initialization file so
//!   that it is found during both simulation and synthesis.
module halfband_x2 #(
    parameter DataBits   = 16,
    parameter CoeffBits  = 16,
    parameter NCoeff     = 19,
    parameter Coeff_File = "coeff.dat"
) (
    input  wire                       clk,
    input  wire                       rst,     // synchronous, active high
    input  wire                       ce_in,
    input  wire                       ce_out,
    input  wire signed [DataBits-1:0] data_in,
    output reg  signed [DataBits-1:0] data_out
);
    localparam M     = (NCoeff + 1) / 4;
    localparam Depth = 2*M + 3;
    localparam AccW  = DataBits + CoeffBits + $clog2(NCoeff);
    localparam Shift = CoeffBits - 2;          // x2 gain restores the zero insertion

    localparam signed [AccW-1:0] Half = 1 <<< (Shift - 1);
    localparam signed [AccW-1:0] Max  = (1 <<< (DataBits - 1)) - 1;
    localparam signed [AccW-1:0] Min  = -(1 <<< (DataBits - 1));

    reg signed [CoeffBits-1:0] coeff [0:NCoeff-1];
    initial begin
        $readmemh(Coeff_File, coeff);
        if (NCoeff % 4 != 3 || coeff[(NCoeff-1)/2] !== (1 <<< (CoeffBits-2))) begin
            $display("ERROR: halfband_x2 needs NCoeff=4k+3 and centre tap 0.5");
            $finish;
        end
    end

    // Input delay line, shared by both phases
    reg signed [DataBits-1:0] dl [0:Depth-1];
    integer k;
    always @(posedge clk) begin
        if (rst)
            for (k = 0; k < Depth; k = k + 1) dl[k] <= 0;
        else if (ce_in) begin
            dl[0] <= data_in;
            for (k = 1; k < Depth; k = k + 1) dl[k] <= dl[k-1];
        end
    end

    // Phase 0: symmetric systolic FIR (pre-adder, multiplier, adder cascade)
    wire signed [AccW-1:0] acc [0:M];
    assign acc[0] = 0;
    genvar i;
    generate
        for (i = 0; i < M; i = i + 1) begin : tap
            (* use_dsp = "yes" *) reg signed [AccW-1:0] p;
            reg signed [DataBits:0]             ad;
            reg signed [DataBits+CoeffBits:0]   m;
            always @(posedge clk) begin
                if (rst) begin
                    ad <= 0; m <= 0; p <= 0;
                end else if (ce_in) begin
                    ad <= dl[2*i] + dl[2*M-1];
                    m  <= ad * coeff[2*i];
                    p  <= acc[i] + m;
                end
            end
            assign acc[i+1] = p;
        end
    endgenerate

    // Rounding and saturation (phase 0) and pure delay (phase 1, centre tap)
    wire signed [AccW-1:0] rounded = (acc[M] + Half) >>> Shift;
    reg signed [DataBits-1:0] y_fir, y_dly;
    always @(posedge clk) begin
        if (rst) begin
            y_fir <= 0; y_dly <= 0;
        end else if (ce_in) begin
            y_fir <= (rounded > Max) ? Max[DataBits-1:0] :
                     (rounded < Min) ? Min[DataBits-1:0] : rounded[DataBits-1:0];
            y_dly <= dl[2*M+2];
        end
    end

    // Output multiplexer at twice the input rate
    always @(posedge clk) begin
        if (rst)         data_out <= 0;
        else if (ce_out) data_out <= ce_in ? y_fir : y_dly;
    end
endmodule