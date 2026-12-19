//! @title Parameterized FIR filter
//! @author Juan Ignacio Morales (morales.juan.ignacio@gmail.com)
//! @version 2.0
//! @date 2026-12-19
//! @brief Direct-form FIR filter with parameterized taps, signed data and coefficients, rounded and saturated output
//!
//! Direct-form FIR filter, y[n] = sum_k h[k] * x[n-k], with signed two's-complement
//! data and coefficients of independent word lengths.
//!
//! - Coefficients are Q1.(CoeffBits-1) words read from Coeff_File with $readmemh
//!   (one hex word per line, as written by fir_coeff.py with --nbits = CoeffBits).
//! - The accumulator is wide enough for the worst-case bit growth, so it cannot overflow.
//! - The output is the accumulator shifted right by (CoeffBits-1) bits, rounded
//!   half-up and saturated to the DataBits range.
//! - Latency: 2 clock cycles. x[n] is captured by the input register at edge n
//!   and y[n] is available at data_out after edge n+1. The group delay of a
//!   linear-phase filter, (NCoeff-1)/2 samples, adds to this.
//! - Add Coeff_File to the Vivado project as a memory initialization file so
//!   that it is found during both simulation and synthesis.

`timescale 1ns / 1ps

module fir_param #(
    parameter integer DataBits   = 16,                     //! Data word length in bits (signed, >= 2)
    parameter integer CoeffBits  = 16,                     //! Coefficient word length in bits (signed, Q1.(CoeffBits-1), >= 2)
    parameter integer NCoeff     = 14,                     //! Number of coefficients (taps)
    parameter         Coeff_File = "M14_coefficients.dat"  //! Coefficients filename
) (
    output signed [DataBits-1:0] data_out,                 //! Output data (signed)
    input  signed [DataBits-1:0] data_in,                  //! Input data (signed)
    input                        rst,                      //! Synchronous reset (active high)
    input                        clk                       //! Clock
);

    // --------------------------------------------------------------- //
    //************************ Local Parameters ***********************//
    // --------------------------------------------------------------- //
    // Worst-case growth: each product needs DataBits+CoeffBits bits and
    // adding NCoeff of them needs ceil(log2(NCoeff)) extra bits.
    localparam integer AccBits = DataBits + CoeffBits + $clog2(NCoeff);
    localparam integer Shift   = CoeffBits - 1;            // Coefficient binary point

    localparam signed [AccBits-1:0]  RoundOff = {{(AccBits-1){1'b0}}, 1'b1} << (Shift - 1);  // +0.5 LSB of the output
    localparam signed [DataBits-1:0] MaxOut   = {1'b0, {(DataBits-1){1'b1}}};                // Largest output code
    localparam signed [DataBits-1:0] MinOut   = {1'b1, {(DataBits-1){1'b0}}};                // Smallest output code

    // --------------------------------------------------------------- //
    //******************** Register Declarations **********************//
    // --------------------------------------------------------------- //
    reg signed [DataBits-1:0]  register [0:NCoeff-1];      //! Delay line (signed)
    reg signed [CoeffBits-1:0] coeff    [0:NCoeff-1];      //! Coefficients (signed)
    reg signed [AccBits-1:0]   acc;                        //! Combinational sum of products
    reg signed [AccBits-1:0]   sum;                        //! Registered sum of products

    integer i;                                             //! Loop index (delay line)
    integer k;                                             //! Loop index (sum of products)

    // --------------------------------------------------------------- //
    //*********************** Wire Declarations ***********************//
    // --------------------------------------------------------------- //
    wire signed [AccBits-1:0] sum_rounded = sum + RoundOff;        //! Add half an output LSB
    wire signed [AccBits-1:0] sum_scaled  = sum_rounded >>> Shift; //! Back to the data scale

    // --------------------------------------------------------------- //
    // ************************ Main Code  *************************** //
    // --------------------------------------------------------------- //

    //! Coefficients init from file
    initial begin
        $readmemh(Coeff_File, coeff, 0, NCoeff-1);
    end

    //! Delay line
    always @(posedge clk) begin : delay_line
        if (rst) begin
            for (i = 0; i < NCoeff; i = i + 1)
                register[i] <= {DataBits{1'b0}};
        end else begin
            for (i = NCoeff-1; i > 0; i = i - 1)
                register[i] <= register[i-1];
            register[0] <= data_in;
        end
    end

    //! Sum of products (combinational, full precision)
    always @* begin : sum_of_products
        acc = {AccBits{1'b0}};
        for (k = 0; k < NCoeff; k = k + 1)
            acc = acc + coeff[k] * register[k];
    end

    //! Accumulator register
    always @(posedge clk) begin : accumulator_register
        if (rst)
            sum <= {AccBits{1'b0}};
        else
            sum <= acc;
    end

    //! Output: rounding (half-up) and saturation
    assign data_out = (sum_scaled > MaxOut) ? MaxOut :
                      (sum_scaled < MinOut) ? MinOut :
                                              sum_scaled[DataBits-1:0];

endmodule
