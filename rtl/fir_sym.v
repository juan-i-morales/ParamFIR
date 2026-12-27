//! @title Symmetric systolic FIR filter
//! @author Juan Ignacio Morales (morales.juan.ignacio@gmail.com)
//! @version 1.1
//! @date 2026-12-27
//! @brief Single-rate symmetric systolic FIR with clock enable, signed data and coefficients, rounded and saturated output
//!
//! Linear-phase FIR filter with an odd number of taps, y[n] = sum_k h[k] * x[n-k],
//! with signed two's-complement data and coefficients of independent word lengths.
//!
//! - Coefficients are Q1.(CoeffBits-1) words read from Coeff_File with $readmemh
//!   (one hex word per line). They must be symmetric, which is checked in simulation.
//! - Systolic structure with a pre-adder and one multiplier per unique
//!   coefficient, (NCoeff+1)/2.
//! - The output is shifted right by (CoeffBits-1) bits, rounded half-up and
//!   saturated to the DataBits range.
//! - ce pulses once per sample; every register advances only when ce is high.
//! - Latency: (NCoeff-1)/2+5 ce periods. x[n] is captured at ce edge n and y[n]
//!   is available at data_out after ce edge n+(NCoeff-1)/2+4. The group delay of
//!   the filter, (NCoeff-1)/2 samples, adds to this.
//! - Add Coeff_File to the Vivado project as a memory initialization file so
//!   that it is found during both simulation and synthesis.

`timescale 1ns / 1ps

module fir_sym #(
    parameter integer DataBits   = 16,                     //! Data word length in bits (signed, >= 2)
    parameter integer CoeffBits  = 16,                     //! Coefficient word length in bits (signed, Q1.(CoeffBits-1), >= 2)
    parameter integer NCoeff     = 41,                     //! Number of coefficients (taps, odd)
    parameter         Coeff_File = "coeff.dat"             //! Coefficients filename
) (
    output reg  signed [DataBits-1:0] data_out,            //! Output data (signed)
    input  wire signed [DataBits-1:0] data_in,             //! Input data (signed)
    input  wire                       ce,                  //! Clock enable, one pulse per sample
    input  wire                       rst,                 //! Synchronous reset (active high)
    input  wire                       clk                  //! Clock
);

    // --------------------------------------------------------------- //
    //************************ Local Parameters ***********************//
    // --------------------------------------------------------------- //
    localparam integer HalfTaps = (NCoeff - 1) / 2;        // Index of the centre tap
    localparam integer AccBits  = DataBits + CoeffBits + $clog2(NCoeff);
    localparam integer Shift    = CoeffBits - 1;           // Coefficient binary point

    localparam signed [AccBits-1:0]  RoundOff = {{(AccBits-1){1'b0}}, 1'b1} << (Shift - 1);  // +0.5 LSB of the output
    localparam signed [DataBits-1:0] MaxOut   = {1'b0, {(DataBits-1){1'b1}}};                // Largest output code
    localparam signed [DataBits-1:0] MinOut   = {1'b1, {(DataBits-1){1'b0}}};                // Smallest output code

    // --------------------------------------------------------------- //
    //******************** Register Declarations **********************//
    // --------------------------------------------------------------- //
    reg signed [DataBits-1:0]  register [0:2*HalfTaps];    //! Delay line (signed)
    reg signed [CoeffBits-1:0] coeff    [0:NCoeff-1];      //! Coefficients (signed)

    integer j;                                             //! Loop index (symmetry check)
    integer k;                                             //! Loop index (delay line)

    // --------------------------------------------------------------- //
    //*********************** Wire Declarations ***********************//
    // --------------------------------------------------------------- //
    wire signed [AccBits-1:0] acc [0:HalfTaps+1];                              //! Systolic adder chain
    wire signed [AccBits-1:0] sum_rounded = acc[HalfTaps+1] + RoundOff;        //! Add half an output LSB
    wire signed [AccBits-1:0] sum_scaled  = sum_rounded >>> Shift;             //! Back to the data scale

    // --------------------------------------------------------------- //
    // ************************ Main Code  *************************** //
    // --------------------------------------------------------------- //

    //! Coefficients init from file and symmetry check
    initial begin
        $readmemh(Coeff_File, coeff, 0, NCoeff-1);
        if (NCoeff % 2 != 1) begin
            $display("ERROR: fir_sym needs an odd NCoeff");
            $finish;
        end
        for (j = 0; j <= HalfTaps; j = j + 1) begin
            if (^coeff[j] === 1'bx || coeff[j] !== coeff[NCoeff-1-j]) begin
                $display("ERROR: fir_sym coefficient %0d is undefined or not symmetric", j);
                $finish;
            end
        end
    end

    //! Delay line
    always @(posedge clk) begin : delay_line
        if (rst) begin
            for (k = 0; k <= 2*HalfTaps; k = k + 1)
                register[k] <= {DataBits{1'b0}};
        end else if (ce) begin
            for (k = 2*HalfTaps; k > 0; k = k - 1)
                register[k] <= register[k-1];
            register[0] <= data_in;
        end
    end

    assign acc[0] = {AccBits{1'b0}};

    genvar i;
    generate
        for (i = 0; i <= HalfTaps; i = i + 1) begin : tap
            (* use_dsp = "yes" *) reg signed [AccBits-1:0] p;                  //! Post-adder register
            reg signed [DataBits:0]                        ad;                 //! Pre-adder register
            reg signed [DataBits+CoeffBits:0]              m;                  //! Product register

            // The centre tap has no mirrored sample
            wire signed [DataBits-1:0] mirror = (i < HalfTaps) ? register[2*HalfTaps] : {DataBits{1'b0}};

            //! Systolic tap: pre-adder, multiplier and post-adder
            always @(posedge clk) begin : systolic_tap
                if (rst) begin
                    ad <= {(DataBits+1){1'b0}};
                    m  <= {(DataBits+CoeffBits+1){1'b0}};
                    p  <= {AccBits{1'b0}};
                end else if (ce) begin
                    ad <= register[2*i] + mirror;
                    m  <= ad * coeff[i];
                    p  <= acc[i] + m;
                end
            end

            assign acc[i+1] = p;
        end
    endgenerate

    //! Output register: rounding (half-up) and saturation
    always @(posedge clk) begin : output_register
        if (rst)
            data_out <= {DataBits{1'b0}};
        else if (ce)
            data_out <= (sum_scaled > MaxOut) ? MaxOut :
                        (sum_scaled < MinOut) ? MinOut :
                                                sum_scaled[DataBits-1:0];
    end

endmodule
