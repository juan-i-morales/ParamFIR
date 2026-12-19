//! @title FIR filter
//! @author Juan Ignacio Morales (morales.juan.ignacio@gmail.com)
//! @version 2.0
//! @date 2026-12-19
//! @brief Simple 4-tap FIR filter with fixed coefficients (unsigned data)
//!
//! Minimal 4-tap example with hard-coded Q1.15 coefficients that sum to exactly
//! 2**15 (unity DC gain), so the output can never overflow the input range.
//! The sum of products is shifted right by 15 bits and rounded half-up.
//! For the parameterized, signed version use fir_param.
//!
//! - Latency: 1 clock cycle. x[n] is captured at edge n and y[n] is available
//!   at data_out right after it (the output is combinational from the delay line).

`timescale 1ns / 1ps

module fir #(
    parameter integer NBits = 16                           //! Data word length in bits (unsigned)
) (
    output [NBits-1:0] data_out,                           //! Output data (unsigned)
    input  [NBits-1:0] data_in,                            //! Input data (unsigned)
    input              rst,                                //! Synchronous reset (active high)
    input              clk                                 //! Clock
);

    // --------------------------------------------------------------- //
    //************************ Local Parameters ***********************//
    // --------------------------------------------------------------- //
    localparam integer CoeffBits = 16;                     // Coefficient word length (Q1.15)
    localparam integer Shift     = CoeffBits - 1;          // Coefficient binary point
    localparam integer SumBits   = NBits + CoeffBits + 2;  // 4 products of NBits x CoeffBits bits

    localparam [CoeffBits-1:0] C0 = 16'h04F0;              //  1264
    localparam [CoeffBits-1:0] C1 = 16'h3B10;              // 15120
    localparam [CoeffBits-1:0] C2 = 16'h3B10;              // 15120
    localparam [CoeffBits-1:0] C3 = 16'h04F0;              //  1264

    // --------------------------------------------------------------- //
    //******************** Register Declarations **********************//
    // --------------------------------------------------------------- //
    reg [NBits-1:0] register [0:3];                        //! Delay line

    // --------------------------------------------------------------- //
    //*********************** Wire Declarations ***********************//
    // --------------------------------------------------------------- //
    wire [SumBits-1:0] sum = C0 * register[0] + C1 * register[1]
                           + C2 * register[2] + C3 * register[3];  //! Sum of products (full precision)
    wire [SumBits-1:0] sum_rounded = sum + ({{(SumBits-1){1'b0}}, 1'b1} << (Shift - 1));  //! Add half an output LSB

    // --------------------------------------------------------------- //
    // ************************ Main Code  *************************** //
    // --------------------------------------------------------------- //

    //! Delay line
    always @(posedge clk) begin : delay_line
        if (rst) begin
            register[0] <= {NBits{1'b0}};
            register[1] <= {NBits{1'b0}};
            register[2] <= {NBits{1'b0}};
            register[3] <= {NBits{1'b0}};
        end else begin
            register[0] <= data_in;
            register[1] <= register[0];
            register[2] <= register[1];
            register[3] <= register[2];
        end
    end

    //! Output: scaling and rounding (the coefficients sum to 2**Shift, no saturation needed)
    assign data_out = sum_rounded >> Shift;

endmodule
