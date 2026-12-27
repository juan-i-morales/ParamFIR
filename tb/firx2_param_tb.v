//! @title Testbench firx2_param
//! @author Juan Ignacio Morales (morales.juan.ignacio@gmail.com)
//! @version 3.0
//! @date 2026-12-19
//! @brief Testbench for the interpolation FIR filter: reads input_signal.dat and writes the filter output to out.txt
//!
//! The configuration (DataBits, CoeffBits, NCoeff, Coeff_File, NData) comes from
//! sim_cfg.vh when the macro SIM_CFG is defined (sim.tcl does this and
//! generates the file), otherwise from the defaults below.
//!
//! out.txt holds one signed decimal per clock cycle, sampled half a period
//! after each rising edge. Line 0 is the idle output before the first sample.
//! check_sim.py compares it with a bit-exact fixed-point model.

`timescale 1ns / 1ps

module firx2_param_tb;

    // --------------------------------------------------------------- //
    //******************* Parameter Declarations **********************//
    // --------------------------------------------------------------- //
`ifdef SIM_CFG
    `include "sim_cfg.vh"
`else
    parameter   DataBits        = 16;                       //! Data word length in bits
    parameter   CoeffBits       = 16;                       //! Coefficient word length in bits (must match --nbits of fir_coeff.py)
    parameter   NCoeff          = 81;                       //! Number of coefficients
    parameter   Coeff_File      = "M81_coefficients.dat";   //! Coefficients filename
    parameter   NData           = 1000;                     //! Number of data samples
`endif
    parameter   CLK_PERIOD      = 20;                       //! Clock period in ns (f=50MHz)
    localparam  NFlush          = 2*NCoeff + 8;             //! Zero samples fed after the vector to flush the filter

    // --------------------------------------------------------------- //
    //******************** Register Declarations **********************//
    // --------------------------------------------------------------- //
    reg                     rst;                    //! Reset
    reg                     clk;                    //! Clock
    reg [DataBits-1:0]      data_mem [0:NData-1];   //! Input data
    integer                 idx;                    //! Index into the input vector (NData = idle, input forced to zero)
    integer                 fout;                   //! Output file handle
    integer                 j;                      //! Flush counter

    // --------------------------------------------------------------- //
    //*********************** Wire Declarations ***********************//
    // --------------------------------------------------------------- //
    wire [DataBits-1:0]     data_out;               //! Output data
    wire [DataBits-1:0]     data_in;                //! Input data
    wire [DataBits-1:0]     data_dut;               //! DUT input: random when it must be ignored
    wire                    sample_ce;              //! DUT captures data_dut when high
    reg  [DataBits-1:0]     junk = 0;               //! Random data for the ignored cycles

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
        .data_in    (data_dut),
        // Control Signals
        .sample_ce  (sample_ce),
        .rst        (rst),
        .clk        (clk)
    );

    initial begin

        $display("CFG: DataBits=%0d CoeffBits=%0d NCoeff=%0d NData=%0d Coeff_File=%0s",
                 DataBits, CoeffBits, NCoeff, NData, Coeff_File);

        // Read the data from the file
        $readmemh("input_signal.dat", data_mem, 0, NData-1);
        fout = $fopen("out.txt", "w");

        // Initialize Inputs
        rst         = 1'b0;
        idx         = NData;                        // Idle: data_in = 0

        // All stimulus is applied half a period after a rising clock edge, so
        // that it never changes at the same time as the DUT samples it.
        #(CLK_PERIOD/2);

        // Apply reset
        #(10*CLK_PERIOD);
        rst         = 1'b1;
        #(10*CLK_PERIOD);
        rst         = 1'b0;
        #(20*CLK_PERIOD);

        // Walk through the input vector and feed the filter. The output seen
        // here is the one produced by the previous rising edge.
        for (idx = 0; idx < NData; idx = idx + 1)
            begin
            $fdisplay(fout, "%0d", $signed(data_out));
            #CLK_PERIOD;
            end

        // Flush the pipeline and the delay line with zeros
        for (j = 0; j < NFlush; j = j + 1)
            begin
            $fdisplay(fout, "%0d", $signed(data_out));
            #CLK_PERIOD;
            end

        $fclose(fout);
        $finish;
    end

    assign data_in = (idx >= 0 && idx < NData) ? data_mem[idx] : {DataBits{1'b0}};

    // The DUT must use data_in only when sample_ce is high. Feeding it random data
    // otherwise makes the bit-exact check fail if sample_ce marks the wrong edge.
    // data_in itself stays clean for the VCD analysis.
    always @(negedge clk) junk <= $random;
    assign data_dut = (sample_ce === 1'b0) ? junk : data_in;

    //-------------------------- Generate Clock ------------------------------
    initial
        clk = 1'b1;

    always
        #(CLK_PERIOD/2) clk = !clk;

endmodule
