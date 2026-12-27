//! @title Testbench FIR filter
//! @author Juan Ignacio Morales (morales.juan.ignacio@gmail.com)
//! @version 2.1
//! @date 2026-12-27
//! @brief Self-checking testbench for the 4-tap FIR filter with fixed coefficients

`timescale 1ns / 1ps

module fir_tb;

    // --------------------------------------------------------------- //
    //******************* Parameter Declarations **********************//
    // --------------------------------------------------------------- //
    localparam integer NBits      = 16;                    //! Data word length in bits (the model assumes 16)
    localparam integer CLK_PERIOD = 10;                    //! Clock period in ns
    localparam integer NRandom    = 1000;                  //! Number of random samples

    // --------------------------------------------------------------- //
    //******************** Register Declarations **********************//
    // --------------------------------------------------------------- //
    reg                 rst;                               //! Reset
    reg                 clk;                               //! Clock
    reg [NBits-1:0]     data_in;                           //! Input data

    reg [63:0]          coeff [0:3];                       //! Expected coefficients
    reg [63:0]          hist  [0:3];                       //! Reference delay line

    integer i;                                             //! Loop index (stimulus)
    integer k;                                             //! Loop index (reference model)
    integer checks;                                        //! Number of compared samples
    integer errors;                                        //! Number of mismatches
    integer seed;                                          //! Random seed

    // --------------------------------------------------------------- //
    //*********************** Wire Declarations ***********************//
    // --------------------------------------------------------------- //
    wire [NBits-1:0]    data_out;                          //! Output data

    // --------------------------------------------------------------- //
    //*********************** DUT Instantiation ***********************//
    // --------------------------------------------------------------- //
    fir #(
        .NBits      (NBits)
    ) fir_i (
        .data_out   (data_out),
        .data_in    (data_in),
        .rst        (rst),
        .clk        (clk)
    );

    //-------------------------- Generate Clock ------------------------------
    initial clk = 1'b0;
    always #(CLK_PERIOD/2) clk = !clk;

    //-------------------------- Stimulus and check --------------------------

    //! Apply one sample at the falling edge and compare after the rising edge
    task step(input [NBits-1:0] sample, input reset);
        reg [63:0] acc;
        begin
            @(negedge clk);
            data_in = sample;
            rst     = reset;
            @(posedge clk);
            #1;
            for (k = 3; k > 0; k = k - 1)
                hist[k] = reset ? 64'd0 : hist[k-1];
            hist[0] = reset ? 64'd0 : sample;

            acc = 64'd16384;                               // Round half-up
            for (k = 0; k < 4; k = k + 1)
                acc = acc + coeff[k] * hist[k];

            checks = checks + 1;
            if (data_out !== acc[15+NBits-1:15]) begin
                errors = errors + 1;
                if (errors <= 10)
                    $display("ERROR: t=%0t data_in=%h data_out=%h expected=%h",
                             $time, sample, data_out, acc[15+NBits-1:15]);
            end
        end
    endtask

    initial begin
        coeff[0] = 1264;  coeff[1] = 15120;  coeff[2] = 15120;  coeff[3] = 1264;
        checks = 0;
        errors = 0;
        seed   = 1;

        // Reset
        repeat (4) step(16'h0000, 1'b1);

        // Impulse of value 2**15: the output must be the coefficients
        step(16'h8000, 1'b0);
        for (i = 0; i < 4; i = i + 1) begin
            if (data_out !== coeff[i][NBits-1:0]) begin
                errors = errors + 1;
                $display("ERROR: impulse response %0d is %0d, expected %0d", i, data_out, coeff[i]);
            end
            step(16'h0000, 1'b0);
        end

        // Full-scale step: the output must settle at full scale (unity DC gain)
        repeat (8) step(16'hFFFF, 1'b0);
        if (data_out !== 16'hFFFF) begin
            errors = errors + 1;
            $display("ERROR: full-scale step gives %h", data_out);
        end

        // Reset while data is in the delay line
        step(16'hFFFF, 1'b1);
        repeat (6) step(16'hFFFF, 1'b0);

        // Random data
        for (i = 0; i < NRandom; i = i + 1)
            step($random(seed), 1'b0);

        if (errors == 0)
            $display("PASS: %0d samples checked", checks);
        else
            $display("FAIL: %0d errors in %0d samples", errors, checks);
        $finish;
    end

endmodule
