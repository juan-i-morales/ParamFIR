//! @title x16 interpolation chain
//! @author Juan Ignacio Morales (morales.juan.ignacio@gmail.com)
//! @version 1.2
//! @date 2026-12-27
//! @brief LTE 5 MHz channel filter followed by four halfbands, 7.68 to 122.88 MS/s, single clock
//!
//! One real channel: fir_sym (41 taps) and four halfband_x2 stages (19, 11, 7, 7 taps).
//!
//! - clk runs at the output sample rate. A free-running 4-bit counter gives the
//!   clock enables of all stages, so no derived clocks are used.
//! - sample_ce pulses every 16 clocks: data_in is captured on that edge.
//! - sample_ce stays high while rst is active: the data source must ignore it
//!   (advance only when sample_ce && !rst).
//! - data_out has a new sample every clock.
//! - Latency: 651 clocks. The group delay of the filters, 421 clocks, adds to this.
//! - Coefficient files as described in fir_sym and halfband_x2.

`timescale 1ns / 1ps

module chain_x16 #(
    parameter integer DataBits  = 16,               //! Data word length in bits (signed)
    parameter integer CoeffBits = 16,               //! Coefficient word length in bits (signed)
    parameter         Coeff_Ch  = "coeff_ch.dat",   //! Channel filter coefficients
    parameter         Coeff_HB1 = "coeff_hb1.dat",  //! HB1 coefficients
    parameter         Coeff_HB2 = "coeff_hb2.dat",  //! HB2 coefficients
    parameter         Coeff_HB3 = "coeff_hb3.dat",  //! HB3 coefficients
    parameter         Coeff_HB4 = "coeff_hb4.dat"   //! HB4 coefficients
) (
    output wire signed [DataBits-1:0] data_out,     //! Output data (signed)
    output wire                       sample_ce,    //! data_in is captured when high
    input  wire signed [DataBits-1:0] data_in,      //! Input data (signed)
    input  wire                       rst,          //! Synchronous reset (active high)
    input  wire                       clk           //! Clock, output sample rate
);

    // --------------------------------------------------------------- //
    //******************** Register Declarations **********************//
    // --------------------------------------------------------------- //
    reg [3:0] cnt;                                  //! Free-running phase counter

    // max_fanout lets Vivado replicate the clock enables close to their loads
    (* max_fanout = 64 *) reg ce16;                 //! Clock enable, 1 of every 16 clocks
    (* max_fanout = 64 *) reg ce8;                  //! Clock enable, 1 of every 8 clocks
    (* max_fanout = 64 *) reg ce4;                  //! Clock enable, 1 of every 4 clocks
    (* max_fanout = 64 *) reg ce2;                  //! Clock enable, 1 of every 2 clocks

    // --------------------------------------------------------------- //
    //*********************** Wire Declarations ***********************//
    // --------------------------------------------------------------- //
    wire signed [DataBits-1:0] y_ch;                //! Channel filter output, 7.68 MS/s
    wire signed [DataBits-1:0] y1;                  //! HB1 output, 15.36 MS/s
    wire signed [DataBits-1:0] y2;                  //! HB2 output, 30.72 MS/s
    wire signed [DataBits-1:0] y3;                  //! HB3 output, 61.44 MS/s

    // --------------------------------------------------------------- //
    // ************************ Main Code  *************************** //
    // --------------------------------------------------------------- //

    //! Phase counter
    always @(posedge clk) begin : phase_counter
        if (rst)
            cnt <= 4'd0;
        else
            cnt <= cnt + 1'b1;
    end

    //! Registered clock enables, decoded one cycle early so that they match cnt
    always @(posedge clk) begin : clock_enables
        if (rst) begin
            ce16 <= 1'b1;
            ce8  <= 1'b1;
            ce4  <= 1'b1;
            ce2  <= 1'b1;
        end else begin
            ce16 <= &cnt;
            ce8  <= &cnt[2:0];
            ce4  <= &cnt[1:0];
            ce2  <= cnt[0];
        end
    end

    assign sample_ce = ce16;

    // Channel filter and x16 interpolation
    fir_sym #(.DataBits(DataBits), .CoeffBits(CoeffBits), .NCoeff(41), .Coeff_File(Coeff_Ch))
        u_ch (.clk(clk), .rst(rst), .ce(ce16), .data_in(data_in), .data_out(y_ch));

    halfband_x2 #(.DataBits(DataBits), .CoeffBits(CoeffBits), .NCoeff(19), .Coeff_File(Coeff_HB1))
        u_hb1 (.clk(clk), .rst(rst), .ce_in(ce16), .ce_out(ce8), .data_in(y_ch), .data_out(y1));

    halfband_x2 #(.DataBits(DataBits), .CoeffBits(CoeffBits), .NCoeff(11), .Coeff_File(Coeff_HB2))
        u_hb2 (.clk(clk), .rst(rst), .ce_in(ce8), .ce_out(ce4), .data_in(y1), .data_out(y2));

    halfband_x2 #(.DataBits(DataBits), .CoeffBits(CoeffBits), .NCoeff(7), .Coeff_File(Coeff_HB3))
        u_hb3 (.clk(clk), .rst(rst), .ce_in(ce4), .ce_out(ce2), .data_in(y2), .data_out(y3));

    halfband_x2 #(.DataBits(DataBits), .CoeffBits(CoeffBits), .NCoeff(7), .Coeff_File(Coeff_HB4))
        u_hb4 (.clk(clk), .rst(rst), .ce_in(ce2), .ce_out(1'b1), .data_in(y3), .data_out(data_out));
endmodule
