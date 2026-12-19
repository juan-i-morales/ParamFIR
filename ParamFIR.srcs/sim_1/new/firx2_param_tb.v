//! @title Testbench firx2_param
//! @author Juan Ignacio Morales (morales.juan.ignacio@gmail.com)
//! @version 2.0
//! @date 2026-12-19
//! @brief Testbench for the interpolation FIR filter with parameterized number of coefficients, noisy input data

`timescale 1ns / 1ps

module firx2_param_tb;

    // --------------------------------------------------------------- //
    //******************* Parameter Declarations **********************//
    // --------------------------------------------------------------- //
    parameter   DataBits        = 16;                       //! Data word length in bits
    parameter   CoeffBits       = 16;                       //! Coefficient word length in bits (must match --nbits of fir_coeff.py)
    parameter   NCoeff          = 81;                       //! Number of coefficients
    parameter   Coeff_File      = "M81_coefficients.dat";   //! Coefficients filename
    parameter   NData           = 1000;                     //! Number of data samples
    parameter   CLK_PERIOD      = 20;                       //! Clock period in ns (f=50MHz)

    // --------------------------------------------------------------- //
    //******************** Register Declarations **********************//
    // --------------------------------------------------------------- //
    reg                     rst;                    //! Reset
    reg                     clk;                    //! Clock
    reg [DataBits-1:0]      data_mem [0:NData-1];   //! Input data
    reg [9:0]               idx;                    //! Index to read the data

    // --------------------------------------------------------------- //
    //*********************** Wire Declarations ***********************//
    // --------------------------------------------------------------- //
    wire [DataBits-1:0]     data_out;               //! Output data
    wire [DataBits-1:0]     data_in;                //! Input data

    // --------------------------------------------------------------- //
    //*********************** DUT Instantiation ***********************//
    // --------------------------------------------------------------- //

    //! DUT Instantiation
    firx2_param #(
        // Parameters
        .DataBits   (DataBits),
        .CoeffBits  (CoeffBits),
        .NCoeff     (NCoeff),
        .Coeff_File (Coeff_File)
    ) firx2_param_i (
        // Data Signals
        .data_out   (data_out),
        .data_in    (data_in),
        // Control Signals
        .rst        (rst),
        .clk        (clk)
    );

    initial begin

        // Read the data from the file
        $readmemh("input_signal.dat", data_mem, 0, NData-1);

        // Initialize Inputs
        rst         = 1'b0;
        idx         = 10'd0;

        // All stimulus is applied half a period after a rising clock edge, so
        // that it never changes at the same time as the DUT samples it.
        #(CLK_PERIOD/2);

        // Apply reset
        #(10*CLK_PERIOD);
        rst         = 1'b1;
        #(10*CLK_PERIOD);
        rst         = 1'b0;
        #(20*CLK_PERIOD);

        // Walk through the input vector and feed the filter
        for (idx = 0; idx < NData; idx = idx + 1)
            begin
            #CLK_PERIOD;
            end

        // Flush the pipeline and the delay line with zeros
        #(2*NCoeff*CLK_PERIOD);

        $finish;
    end

    assign data_in = (idx < NData) ? data_mem[idx] : {DataBits{1'b0}};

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
