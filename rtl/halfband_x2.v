//! @title Halfband x2 interpolator
//! @author Juan Ignacio Morales (morales.juan.ignacio@gmail.com)
//! @version 1.1
//! @date 2026-12-27
//! @brief Polyphase x2 halfband interpolator with clock enables, symmetric systolic FIR, rounded and saturated output
//!
//! x2 interpolator for a halfband FIR of NCoeff = 4k+3 taps, with signed
//! two's-complement data and coefficients of independent word lengths.
//! It uses a single clock; the sample rates are set by ce_in and ce_out.
//!
//! - Coefficients are all NCoeff taps as Q1.(CoeffBits-1) words read from
//!   Coeff_File with $readmemh (one hex word per line). They must be symmetric,
//!   with a centre tap of 0.5 and zeros at the other odd indices, which is
//!   checked in simulation. They must also have unity DC gain (not checked).
//! - Phase 0 is a symmetric systolic FIR with a pre-adder and one multiplier per
//!   unique coefficient, M = (NCoeff+1)/4.
//! - Phase 1 is a pure delay: the centre tap times the x2 gain equals one.
//! - The phase 0 output is shifted right by (CoeffBits-2) bits, which includes
//!   the x2 gain, rounded half-up and saturated to the DataBits range.
//! - ce_out pulses once per output sample. ce_in pulses once per input sample
//!   and must coincide with every other ce_out pulse.
//! - Latency: 2*M+9 ce_out periods. A sample captured at ce_out edge n gives the
//!   first output of its impulse response after ce_out edge n+2*M+8. The group
//!   delay of the filter, (NCoeff-1)/2 output samples, adds to this.
//! - Add Coeff_File to the Vivado project as a memory initialization file so
//!   that it is found during both simulation and synthesis.

`timescale 1ns / 1ps

module halfband_x2 #(
    parameter integer DataBits   = 16,                     //! Data word length in bits (signed, >= 2)
    parameter integer CoeffBits  = 16,                     //! Coefficient word length in bits (signed, Q1.(CoeffBits-1), >= 3)
    parameter integer NCoeff     = 19,                     //! Number of coefficients (taps, 4k+3)
    parameter         Coeff_File = "coeff.dat"             //! Coefficients filename
) (
    output reg  signed [DataBits-1:0] data_out,            //! Output data (signed)
    input  wire signed [DataBits-1:0] data_in,             //! Input data (signed)
    input  wire                       ce_in,               //! Clock enable, one pulse per input sample
    input  wire                       ce_out,              //! Clock enable, one pulse per output sample
    input  wire                       rst,                 //! Synchronous reset (active high)
    input  wire                       clk                  //! Clock
);

    // --------------------------------------------------------------- //
    //************************ Local Parameters ***********************//
    // --------------------------------------------------------------- //
    localparam integer M       = (NCoeff + 1) / 4;         // Unique coefficients of phase 0
    localparam integer Centre  = (NCoeff - 1) / 2;         // Index of the centre tap
    localparam integer Depth   = 2*M + 3;                  // Delay line length
    localparam integer AccBits = DataBits + CoeffBits + $clog2(NCoeff);
    localparam integer Shift   = CoeffBits - 2;            // x2 gain restores the zero insertion

    localparam signed [CoeffBits-1:0] Half     = {2'b01, {(CoeffBits-2){1'b0}}};             // 0.5 in Q1.(CoeffBits-1)
    localparam signed [AccBits-1:0]   RoundOff = {{(AccBits-1){1'b0}}, 1'b1} << (Shift - 1); // +0.5 LSB of the output
    localparam signed [DataBits-1:0]  MaxOut   = {1'b0, {(DataBits-1){1'b1}}};               // Largest output code
    localparam signed [DataBits-1:0]  MinOut   = {1'b1, {(DataBits-1){1'b0}}};               // Smallest output code

    // --------------------------------------------------------------- //
    //******************** Register Declarations **********************//
    // --------------------------------------------------------------- //
    reg signed [DataBits-1:0]  register [0:Depth-1];       //! Delay line, shared by both phases
    reg signed [CoeffBits-1:0] coeff    [0:NCoeff-1];      //! Coefficients (signed)
    reg signed [DataBits-1:0]  y_fir;                      //! Phase 0 output (filter)
    reg signed [DataBits-1:0]  y_dly;                      //! Phase 1 output (pure delay)

    integer j;                                             //! Loop index (coefficient check)
    integer k;                                             //! Loop index (delay line)

    // --------------------------------------------------------------- //
    //*********************** Wire Declarations ***********************//
    // --------------------------------------------------------------- //
    wire signed [AccBits-1:0] acc [0:M];                              //! Systolic adder chain
    wire signed [AccBits-1:0] sum_rounded = acc[M] + RoundOff;        //! Add half an output LSB
    wire signed [AccBits-1:0] sum_scaled  = sum_rounded >>> Shift;    //! Back to the data scale (x2 gain included)

    // --------------------------------------------------------------- //
    // ************************ Main Code  *************************** //
    // --------------------------------------------------------------- //

    //! Coefficients init from file and halfband check
    initial begin
        $readmemh(Coeff_File, coeff, 0, NCoeff-1);
        if (NCoeff % 4 != 3) begin
            $display("ERROR: halfband_x2 needs NCoeff=4k+3");
            $finish;
        end
        for (j = 0; j <= Centre; j = j + 1) begin
            if (^coeff[j] === 1'bx || coeff[j] !== coeff[NCoeff-1-j]) begin
                $display("ERROR: halfband_x2 coefficient %0d is undefined or not symmetric", j);
                $finish;
            end
            if (j % 2 == 1 && coeff[j] !== (j == Centre ? Half : {CoeffBits{1'b0}})) begin
                $display("ERROR: halfband_x2 coefficient %0d does not match a halfband filter", j);
                $finish;
            end
        end
    end

    //! Delay line
    always @(posedge clk) begin : delay_line
        if (rst) begin
            for (k = 0; k < Depth; k = k + 1)
                register[k] <= {DataBits{1'b0}};
        end else if (ce_in) begin
            for (k = Depth-1; k > 0; k = k - 1)
                register[k] <= register[k-1];
            register[0] <= data_in;
        end
    end

    assign acc[0] = {AccBits{1'b0}};

    // Phase 0: symmetric systolic FIR
    genvar i;
    generate
        for (i = 0; i < M; i = i + 1) begin : tap
            (* use_dsp = "yes" *) reg signed [AccBits-1:0] p;                  //! Post-adder register
            reg signed [DataBits:0]                        ad;                 //! Pre-adder register
            reg signed [DataBits+CoeffBits:0]              m;                  //! Product register

            //! Systolic tap: pre-adder, multiplier and post-adder
            always @(posedge clk) begin : systolic_tap
                if (rst) begin
                    ad <= {(DataBits+1){1'b0}};
                    m  <= {(DataBits+CoeffBits+1){1'b0}};
                    p  <= {AccBits{1'b0}};
                end else if (ce_in) begin
                    ad <= register[2*i] + register[2*M-1];
                    m  <= ad * coeff[2*i];
                    p  <= acc[i] + m;
                end
            end

            assign acc[i+1] = p;
        end
    endgenerate

    //! Phase registers: rounding and saturation (phase 0), pure delay (phase 1)
    always @(posedge clk) begin : phase_registers
        if (rst) begin
            y_fir <= {DataBits{1'b0}};
            y_dly <= {DataBits{1'b0}};
        end else if (ce_in) begin
            y_fir <= (sum_scaled > MaxOut) ? MaxOut :
                     (sum_scaled < MinOut) ? MinOut :
                                             sum_scaled[DataBits-1:0];
            y_dly <= register[2*M+2];
        end
    end

    //! Output multiplexer at twice the input rate
    always @(posedge clk) begin : output_register
        if (rst)
            data_out <= {DataBits{1'b0}};
        else if (ce_out)
            data_out <= ce_in ? y_fir : y_dly;
    end

endmodule
