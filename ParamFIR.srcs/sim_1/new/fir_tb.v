//! @title Testbench FIR filter
//! @author Juan Ignacio Morales (morales.juan.ignacio@gmail.com)
//! @version 2.0
//! @date 2026-12-19
//! @brief Testbench for the FIR filter with preloaded coefficients

`timescale 1ns / 1ps

module fir_tb;

    // --------------------------------------------------------------- //
    //******************* Parameter Declarations **********************//
    // --------------------------------------------------------------- //
    parameter   NBits           = 16;   //! Number of Bits
    parameter   CLK_PERIOD      = 10;   //! Clock period in ns

    // --------------------------------------------------------------- //
    //******************** Register Declarations **********************//
    // --------------------------------------------------------------- //
    reg                 rst;            //! Reset
    reg                 clk;            //! Clock
    reg [NBits-1:0]     data_in;        //! Input data

    // --------------------------------------------------------------- //
    //*********************** Wire Declarations ***********************//
    // --------------------------------------------------------------- //
    wire [NBits-1:0]    data_out;       //! Output data

    // --------------------------------------------------------------- //
    //*********************** DUT Instantiation ***********************//
    // --------------------------------------------------------------- //

    //! DUT Instantiation
    fir #(
        // Parameters
        .NBits      (NBits)
    ) fir_i (
        // Data Signals
        .data_out   (data_out),
        .data_in    (data_in),
        // Control Signals
        .rst        (rst),
        .clk        (clk)
    );

    initial begin

        // Initialize Inputs
        rst         = 1'b0;
        data_in     = {NBits{1'b0}};

        // All stimulus is applied half a period after a rising clock edge, so
        // that it never changes at the same time as the DUT samples it.
        #(CLK_PERIOD/2);

        // Apply reset
        #1000;
        rst         = 1'b1;
        #(10*CLK_PERIOD);
        rst         = 1'b0;

        // Introduce a sequence of unit pulses (one impulse followed by zeros)
        #CLK_PERIOD data_in = {{NBits-1{1'b0}}, 1'b1};  // Impulse
        #CLK_PERIOD data_in = {NBits{1'b0}};            // 0
        #CLK_PERIOD data_in = {NBits{1'b0}};            // 0
        #CLK_PERIOD data_in = {NBits{1'b0}};            // 0

        #(10*CLK_PERIOD);

        // Full-scale impulse: the output must equal the (rounded) coefficients
        #CLK_PERIOD data_in = {NBits{1'b1}};            // Impulse
        #CLK_PERIOD data_in = {NBits{1'b0}};            // 0
        #CLK_PERIOD data_in = {NBits{1'b0}};            // 0
        #CLK_PERIOD data_in = {NBits{1'b0}};            // 0

        #(10*CLK_PERIOD);
        $finish;
    end

    //-------------------------- Generate Clock ------------------------------
    initial
        clk = 1'b1;

    always
        #(CLK_PERIOD/2) clk = !clk;

    //-------------------------- Signal Monitor ------------------------------
    initial begin
        $monitor("Time = %0t | data_in = %h | data_out = %h | rst = %b", $time, data_in, data_out, rst);
    end

endmodule
